import { createClient } from "npm:@supabase/supabase-js@2";
const cors = { "Access-Control-Allow-Origin": Deno.env.get("APP_ORIGIN") ?? "*", "Access-Control-Allow-Headers": "authorization, apikey, content-type", "Access-Control-Allow-Methods": "POST, OPTIONS" };
function b64url(bytes: Uint8Array) { return btoa(String.fromCharCode(...bytes)).replaceAll("+","-").replaceAll("/","_").replaceAll("=",""); }
Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok",{headers:cors});
  if (req.method !== "POST") return Response.json({error:"method_not_allowed"},{status:405,headers:cors});
  try {
    const auth = req.headers.get("Authorization");
    if (!auth?.startsWith("Bearer ")) return Response.json({error:"sign_in_required"},{status:401,headers:cors});
    const url=Deno.env.get("SUPABASE_URL")!, anon=Deno.env.get("SUPABASE_ANON_KEY")!, secret=Deno.env.get("QR_SIGNING_SECRET");
    if (!secret) return Response.json({error:"ticket_qr_not_configured"},{status:503,headers:cors});
    const userClient=createClient(url,anon,{global:{headers:{Authorization:auth}}});
    const {data:{user},error}=await userClient.auth.getUser();
    if(error||!user) return Response.json({error:"invalid_session"},{status:401,headers:cors});
    const {ticket_id}=await req.json();
    const {data:ticket,error:ticketError}=await userClient.from("tickets").select("id,ticket_number,status,event_id").eq("id",ticket_id).maybeSingle();
    if(ticketError||!ticket) return Response.json({error:"ticket_not_found"},{status:404,headers:cors});
    const bytes=new TextEncoder().encode(ticket.id);
    const key=await crypto.subtle.importKey("raw",new TextEncoder().encode(secret),{name:"HMAC",hash:"SHA-256"},false,["sign"]);
    const signature=new Uint8Array(await crypto.subtle.sign("HMAC",key,bytes));
    const token=`${b64url(bytes)}.${b64url(signature)}`;
    return Response.json({ticket_number:ticket.ticket_number,status:ticket.status,qr_payload:token},{headers:cors});
  } catch { return Response.json({error:"ticket_qr_failed"},{status:400,headers:cors}); }
});