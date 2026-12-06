import { createClient } from "npm:@supabase/supabase-js@2";
const cors = { "Access-Control-Allow-Origin": Deno.env.get("APP_ORIGIN") ?? "*", "Access-Control-Allow-Headers": "authorization, apikey, content-type", "Access-Control-Allow-Methods": "POST, OPTIONS" };
function fromB64url(s:string) { return Uint8Array.from(atob(s.replaceAll("-","+").replaceAll("_","/")+"=".repeat((4-s.length%4)%4)),c=>c.charCodeAt(0)); }
function safeEqual(a:Uint8Array,b:Uint8Array){if(a.length!==b.length)return false;let d=0;for(let i=0;i<a.length;i++)d|=a[i]^b[i];return d===0;}
Deno.serve(async(req:Request)=>{
  if(req.method==="OPTIONS")return new Response("ok",{headers:cors});
  if(req.method!=="POST")return Response.json({error:"method_not_allowed"},{status:405,headers:cors});
  try{
    const auth=req.headers.get("Authorization");
    if(!auth?.startsWith("Bearer "))return Response.json({error:"organizer_sign_in_required"},{status:401,headers:cors});
    const url=Deno.env.get("SUPABASE_URL")!,anon=Deno.env.get("SUPABASE_ANON_KEY")!,service=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,secret=Deno.env.get("QR_SIGNING_SECRET");
    if(!secret)return Response.json({error:"scanner_not_configured"},{status:503,headers:cors});
    const userClient=createClient(url,anon,{global:{headers:{Authorization:auth}}});
    const {data:{user},error:authError}=await userClient.auth.getUser();
    if(authError||!user)return Response.json({error:"invalid_session"},{status:401,headers:cors});
    const {data:profile}=await userClient.from("profiles").select("role").eq("id",user.id).single();
    const {data:member}=await userClient.from("festival_team_members").select("team_role,permissions,status").eq("user_id",user.id).maybeSingle();
    const canScan=profile?.role==="organizer"||(member?.status==="active"&&(["owner","administrator"].includes(member.team_role)||(member.permissions||[]).includes("tickets.checkin")));
    if(!canScan)return Response.json({error:"ticket_checkin_permission_required"},{status:403,headers:cors});
    const {ticket_token}=await req.json();
    if(typeof ticket_token!=="string")return Response.json({error:"invalid_qr"},{status:400,headers:cors});
    const [idPart,sigPart,...extra]=ticket_token.split(".");
    if(!idPart||!sigPart||extra.length)return Response.json({error:"invalid_qr"},{status:400,headers:cors});
    const idBytes=fromB64url(idPart),signature=fromB64url(sigPart),ticketId=new TextDecoder().decode(idBytes);
    const key=await crypto.subtle.importKey("raw",new TextEncoder().encode(secret),{name:"HMAC",hash:"SHA-256"},false,["sign"]);
    const expected=new Uint8Array(await crypto.subtle.sign("HMAC",key,new TextEncoder().encode(ticketId)));
    if(!safeEqual(signature,expected))return Response.json({error:"invalid_qr_signature"},{status:400,headers:cors});
    const admin=createClient(url,service,{auth:{persistSession:false,autoRefreshToken:false}});
    const {data:used,error:updateError}=await admin.from("tickets").update({status:"used",scanned_at:new Date().toISOString(),scanned_by:user.id}).eq("id",ticketId).eq("status","issued").select("ticket_number,event_id").maybeSingle();
    if(updateError)return Response.json({error:"scan_failed"},{status:500,headers:cors});
    if(!used){
      const {data:existing}=await admin.from("tickets").select("status,ticket_number").eq("id",ticketId).maybeSingle();
      if(existing?.status==="used")return Response.json({valid:false,reason:"already_used",ticket_number:existing.ticket_number},{status:409,headers:cors});
      return Response.json({valid:false,reason:"ticket_not_valid"},{status:404,headers:cors});
    }
    const {data:ticketOwner}=await admin.from("tickets").select("user_id").eq("id",ticketId).single();
    if(ticketOwner?.user_id) await admin.from("food_passport_stamps").upsert({user_id:ticketOwner.user_id,event_id:used.event_id,stamp_key:"festival-entry",stamp_name:"Festival entry",source:"ticket_checkin",issued_by:user.id},{onConflict:"user_id,event_id,stamp_key",ignoreDuplicates:true});
    await fetch(`${url}/functions/v1/dispatch-festival-notifications`,{method:"POST",headers:{Authorization:`Bearer ${service}`,apikey:service}});
    return Response.json({valid:true,checked_in:true,ticket_number:used.ticket_number,event_id:used.event_id,passport_stamp_awarded:true},{headers:cors});
  }catch{return Response.json({error:"scanner_error"},{status:400,headers:cors});}
});