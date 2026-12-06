import { createClient } from "npm:@supabase/supabase-js@2";

// Hard development lock: do not remove until the owner explicitly authorizes activation.
const ACTIVATION_HOLD = true;
const cors={"Access-Control-Allow-Origin":Deno.env.get("APP_ORIGIN")??"*","Access-Control-Allow-Headers":"authorization, apikey, content-type","Access-Control-Allow-Methods":"POST, OPTIONS"};
const json=(v:unknown,s=200)=>Response.json(v,{status:s,headers:cors});
Deno.serve(async(req:Request)=>{
 if(req.method==="OPTIONS")return new Response("ok",{headers:cors});if(req.method!=="POST")return json({error:"method_not_allowed"},405);
 if(ACTIVATION_HOLD || Deno.env.get("FESTIVAL_REFUNDS_ENABLED")!=="true")return json({error:"refund_processing_on_hold"},423);
 try{
  const auth=req.headers.get("Authorization");if(!auth?.startsWith("Bearer "))return json({error:"finance_sign_in_required"},401);
  const url=Deno.env.get("SUPABASE_URL")!,anon=Deno.env.get("SUPABASE_ANON_KEY")!,service=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,secret=Deno.env.get("PAYSTACK_SECRET_KEY");
  if(!secret)return json({error:"PAYSTACK_SECRET_KEY_not_configured"},503);
  const userClient=createClient(url,anon,{global:{headers:{Authorization:auth}}});const {data:{user},error}=await userClient.auth.getUser();if(error||!user)return json({error:"invalid_session"},401);
  const {data:profile}=await userClient.from("profiles").select("role").eq("id",user.id).maybeSingle();
  const {data:member}=await userClient.from("festival_team_members").select("team_role,permissions,status").eq("user_id",user.id).eq("status","active").maybeSingle();
  const allowed=profile?.role==="organizer"||!!(member&&(["owner","administrator"].includes(member.team_role)||(member.permissions||[]).includes("finance.refund")));
  if(!allowed)return json({error:"finance_permission_required"},403);
  const {refund_request_id}=await req.json();if(typeof refund_request_id!=="string")return json({error:"refund_request_id_required"},400);
  const admin=createClient(url,service,{auth:{persistSession:false,autoRefreshToken:false}});
  const {data:r,error:re}=await admin.from("refund_requests").select("id,payment_id,user_id,amount_kobo,reason,status,provider_refund_reference").eq("id",refund_request_id).maybeSingle();
  if(re||!r)return json({error:"refund_request_not_found"},404);
  if(r.status==="processing"&&r.provider_refund_reference)return json({error:"refund_already_submitted",reference:r.provider_refund_reference},409);
  if(r.status!=="pending")return json({error:"refund_request_not_pending"},409);
  const {data:payment}=await admin.from("payments").select("provider,provider_reference,amount_kobo,currency,status").eq("id",r.payment_id).maybeSingle();
  if(!payment||payment.provider!=="paystack"||payment.status!=="succeeded"||!payment.provider_reference)return json({error:"verified_paystack_payment_required"},409);
  const ref="APF-REF-"+r.id.replaceAll("-","").toUpperCase();
  const {error:claimError}=await admin.from("refund_requests").update({status:"processing",provider_refund_reference:ref,reviewed_by:user.id,updated_at:new Date().toISOString()}).eq("id",r.id).eq("status","pending");
  if(claimError)return json({error:"refund_request_claim_failed"},500);
  const response=await fetch("https://api.paystack.co/refund",{method:"POST",headers:{Authorization:"Bearer "+secret,"Content-Type":"application/json"},body:JSON.stringify({transaction:payment.provider_reference,amount:Number(r.amount_kobo),currency:payment.currency,reference:ref,customer_note:r.reason,merchant_note:"Amala & Palmwine Festival refund request "+r.id})});
  const body=await response.json();
  if(!response.ok||!body.status){
    await admin.from("refund_requests").update({status:"failed",provider_payload:body,updated_at:new Date().toISOString()}).eq("id",r.id).eq("status","processing");
    return json({error:"paystack_refund_submission_failed",detail:body.message||"Provider rejected refund"},502);
  }
  const providerRef=body.data?.reference||ref;
  const {error:updateError}=await admin.from("refund_requests").update({provider_refund_reference:providerRef,provider_payload:body,updated_at:new Date().toISOString()}).eq("id",r.id).eq("status","processing");
  if(updateError)return json({error:"refund_submitted_but_record_update_failed",provider_reference:providerRef},500);
  return json({success:true,status:"processing",provider_reference:providerRef,message:"Paystack accepted the refund request. Final completion will be confirmed by the Paystack refund webhook."});
 }catch{return json({error:"refund_processing_failed"},500);}
});