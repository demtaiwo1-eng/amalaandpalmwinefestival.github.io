import { createClient } from "npm:@supabase/supabase-js@2";
const cors={"Access-Control-Allow-Origin":Deno.env.get("APP_ORIGIN")??"*","Access-Control-Allow-Headers":"authorization, apikey, content-type","Access-Control-Allow-Methods":"POST, OPTIONS"};
const unb64=(s:string)=>Uint8Array.from(atob(s.replaceAll("-","+").replaceAll("_","/")+"=".repeat((4-s.length%4)%4)),c=>c.charCodeAt(0));
const equal=(a:Uint8Array,b:Uint8Array)=>a.length===b.length&&a.every((v,i)=>v===b[i]);
Deno.serve(async(req:Request)=>{
 if(req.method==="OPTIONS")return new Response("ok",{headers:cors});
 if(req.method!=="POST")return Response.json({error:"method_not_allowed"},{status:405,headers:cors});
 try{
  const auth=req.headers.get("Authorization");if(!auth?.startsWith("Bearer "))return Response.json({error:"vendor_sign_in_required"},{status:401,headers:cors});
  const url=Deno.env.get("SUPABASE_URL")!,anon=Deno.env.get("SUPABASE_ANON_KEY")!,service=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,secret=Deno.env.get("QR_SIGNING_SECRET");
  if(!secret)return Response.json({error:"passport_scanner_not_configured"},{status:503,headers:cors});
  const userClient=createClient(url,anon,{global:{headers:{Authorization:auth}}});
  const {data:{user},error}=await userClient.auth.getUser();if(error||!user)return Response.json({error:"invalid_session"},{status:401,headers:cors});
  const {data:vendor}=await userClient.from("vendors").select("id,business_name,status,owner_user_id").eq("owner_user_id",user.id).eq("status","approved").maybeSingle();
  const {data:profile}=await userClient.from("profiles").select("role").eq("id",user.id).maybeSingle();
  const {data:team}=await userClient.from("festival_team_members").select("team_role,permissions,status").eq("user_id",user.id).eq("status","active").maybeSingle();
  const allowed=!!vendor||profile?.role==="organizer"||!!(team&&(["owner","administrator"].includes(team.team_role)||(team.permissions||[]).includes("passport.manage")));
  if(!allowed)return Response.json({error:"approved_vendor_or_passport_staff_required"},{status:403,headers:cors});
  const {passport_token}=await req.json();if(typeof passport_token!=="string")return Response.json({error:"invalid_passport_qr"},{status:400,headers:cors});
  const [a,b,...rest]=passport_token.split(".");if(!a||!b||rest.length)return Response.json({error:"invalid_passport_qr"},{status:400,headers:cors});
  const bytes=unb64(a),sig=unb64(b),key=await crypto.subtle.importKey("raw",new TextEncoder().encode(secret),{name:"HMAC",hash:"SHA-256"},false,["sign"]);
  const expected=new Uint8Array(await crypto.subtle.sign("HMAC",key,bytes));if(!equal(sig,expected))return Response.json({error:"invalid_passport_signature"},{status:400,headers:cors});
  const payload=JSON.parse(new TextDecoder().decode(bytes));if(!payload.u||!payload.e||!payload.x||payload.x<Date.now())return Response.json({error:"passport_qr_expired"},{status:410,headers:cors});
  const admin=createClient(url,service,{auth:{persistSession:false,autoRefreshToken:false}});
  const {data:ticket}=await admin.from("tickets").select("id").eq("user_id",payload.u).eq("event_id",payload.e).eq("status","used").limit(1).maybeSingle();
  if(!ticket)return Response.json({error:"guest_must_check_in_first"},{status:403,headers:cors});
  const stampKey=vendor?"vendor:"+vendor.id:"staff:"+user.id;
  const stampName=vendor?.business_name||"Festival experience";
  const {data:stamp,error:insertError}=await admin.from("food_passport_stamps").insert({user_id:payload.u,event_id:payload.e,stamp_key:stampKey,stamp_name:stampName,vendor_id:vendor?.id||null,source:"vendor_scan",issued_by:user.id}).select("id,stamp_name,created_at").single();
  if(insertError){if(insertError.code==="23505")return Response.json({error:"stamp_already_collected",stamp_name:stampName},{status:409,headers:cors});return Response.json({error:"stamp_save_failed"},{status:500,headers:cors});}
  await fetch(`${url}/functions/v1/dispatch-festival-notifications`,{method:"POST",headers:{Authorization:`Bearer ${service}`,apikey:service}});
  return Response.json({success:true,stamp},{headers:cors});
 }catch{return Response.json({error:"passport_scan_failed"},{status:400,headers:cors});}
});