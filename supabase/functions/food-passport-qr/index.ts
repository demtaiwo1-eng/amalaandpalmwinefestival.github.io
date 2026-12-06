import { createClient } from "npm:@supabase/supabase-js@2";
const cors={"Access-Control-Allow-Origin":Deno.env.get("APP_ORIGIN")??"*","Access-Control-Allow-Headers":"authorization, apikey, content-type","Access-Control-Allow-Methods":"POST, OPTIONS"};
const b64=(v:Uint8Array)=>btoa(String.fromCharCode(...v)).replaceAll("+","-").replaceAll("/","_").replaceAll("=","");
Deno.serve(async(req:Request)=>{
 if(req.method==="OPTIONS")return new Response("ok",{headers:cors});
 if(req.method!=="POST")return Response.json({error:"method_not_allowed"},{status:405,headers:cors});
 try{
  const auth=req.headers.get("Authorization");if(!auth?.startsWith("Bearer "))return Response.json({error:"sign_in_required"},{status:401,headers:cors});
  const url=Deno.env.get("SUPABASE_URL")!,anon=Deno.env.get("SUPABASE_ANON_KEY")!,secret=Deno.env.get("QR_SIGNING_SECRET");
  if(!secret)return Response.json({error:"passport_qr_not_configured"},{status:503,headers:cors});
  const userClient=createClient(url,anon,{global:{headers:{Authorization:auth}}});
  const {data:{user},error}=await userClient.auth.getUser();if(error||!user)return Response.json({error:"invalid_session"},{status:401,headers:cors});
  const {event_id}=await req.json();if(typeof event_id!=="string")return Response.json({error:"event_required"},{status:400,headers:cors});
  const {data:ticket}=await userClient.from("tickets").select("id").eq("user_id",user.id).eq("event_id",event_id).in("status",["issued","used"]).limit(1).maybeSingle();
  if(!ticket)return Response.json({error:"valid_event_ticket_required"},{status:403,headers:cors});
  const payload={u:user.id,e:event_id,x:Date.now()+5*60*1000,n:crypto.randomUUID()};
  const raw=new TextEncoder().encode(JSON.stringify(payload));const key=await crypto.subtle.importKey("raw",new TextEncoder().encode(secret),{name:"HMAC",hash:"SHA-256"},false,["sign"]);
  const sig=new Uint8Array(await crypto.subtle.sign("HMAC",key,raw));return Response.json({passport_token:b64(raw)+"."+b64(sig),expires_at:new Date(payload.x).toISOString()},{headers:cors});
 }catch{return Response.json({error:"passport_qr_failed"},{status:400,headers:cors});}
});