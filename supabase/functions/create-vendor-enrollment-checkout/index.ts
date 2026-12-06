import { createClient } from "npm:@supabase/supabase-js@2";

// Hard development lock: do not remove until the owner explicitly authorizes activation.
const ACTIVATION_HOLD = true;
const cors={"Access-Control-Allow-Origin":Deno.env.get("APP_ORIGIN")??"*","Access-Control-Allow-Headers":"authorization, x-client-info, apikey, content-type","Access-Control-Allow-Methods":"POST, OPTIONS"};
const json=(body:unknown,status=200)=>new Response(JSON.stringify(body),{status,headers:{...cors,"Content-Type":"application/json"}});
Deno.serve(async(req:Request)=>{
 if(req.method==="OPTIONS")return new Response("ok",{headers:cors});
 if(req.method!=="POST")return json({error:"method_not_allowed"},405);
 if(ACTIVATION_HOLD || Deno.env.get("FESTIVAL_CHECKOUTS_ENABLED")!=="true")return json({error:"festival_activation_on_hold"},423);
 try{
  const auth=req.headers.get("Authorization");if(!auth?.startsWith("Bearer "))return json({error:"sign_in_required"},401);
  const url=Deno.env.get("SUPABASE_URL")!,anon=Deno.env.get("SUPABASE_ANON_KEY")!,service=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,secret=Deno.env.get("PAYSTACK_SECRET_KEY");
  if(!secret)return json({error:"payments_not_configured"},503);
  const userClient=createClient(url,anon,{global:{headers:{Authorization:auth}}});
  const {data:{user},error}=await userClient.auth.getUser();if(error||!user?.email)return json({error:"valid_account_required"},401);
  const {vendor_id,package_id}=await req.json();
  if(typeof vendor_id!=="string"||typeof package_id!=="string")return json({error:"invalid_vendor_package"},400);
  const admin=createClient(url,service,{auth:{persistSession:false,autoRefreshToken:false}});
  const {data:reserved,error:reserveError}=await admin.rpc("create_vendor_enrollment",{p_user_id:user.id,p_vendor_id:vendor_id,p_package_id:package_id});
  if(reserveError)return json({error:reserveError.message},409);
  const enrollment=Array.isArray(reserved)?reserved[0]:reserved;
  if(!enrollment?.enrollment_id)return json({error:"vendor_enrollment_failed"},500);
  const reference=`APF-VENDOR-${crypto.randomUUID().replaceAll("-","").toUpperCase()}`;
  const paystackResponse=await fetch("https://api.paystack.co/transaction/initialize",{method:"POST",headers:{Authorization:`Bearer ${secret}`,"Content-Type":"application/json"},body:JSON.stringify({email:user.email,amount:Number(enrollment.total_kobo),currency:"NGN",reference,callback_url:Deno.env.get("PAYSTACK_CALLBACK_URL")??Deno.env.get("APP_URL")??Deno.env.get("APP_ORIGIN"),metadata:{vendor_enrollment_id:enrollment.enrollment_id,vendor_id,user_id:user.id,festival:"Amala & Palmwine Festival",payment_type:"vendor_package"}})});
  const payload=await paystackResponse.json();
  if(!paystackResponse.ok||!payload.status||!payload.data?.authorization_url){await admin.rpc("cancel_vendor_enrollment",{p_enrollment_id:enrollment.enrollment_id});return json({error:"payment_initialization_failed",detail:payload.message??"Paystack did not initialize payment"},502);}
  const {error:paymentError}=await admin.from("payments").insert({vendor_enrollment_id:enrollment.enrollment_id,user_id:user.id,provider:"paystack",provider_reference:reference,status:"pending",amount_kobo:Number(enrollment.total_kobo),currency:"NGN",authorization_url:payload.data.authorization_url});
  if(paymentError){await admin.rpc("cancel_vendor_enrollment",{p_enrollment_id:enrollment.enrollment_id});return json({error:"payment_record_failed"},500);}
  return json({enrollment_id:enrollment.enrollment_id,reference,authorization_url:payload.data.authorization_url,amount_kobo:Number(enrollment.total_kobo),discount_kobo:Number(enrollment.discount_kobo??0)});
 }catch(error){return json({error:error instanceof Error?error.message:"unexpected_error"},500);}
});