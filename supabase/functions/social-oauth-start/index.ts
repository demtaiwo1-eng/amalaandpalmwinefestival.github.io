import { createClient } from "npm:@supabase/supabase-js@2";
const cors={"Access-Control-Allow-Origin":Deno.env.get("APP_ORIGIN")??"*","Access-Control-Allow-Headers":"authorization, apikey, content-type","Access-Control-Allow-Methods":"POST, OPTIONS"};
const enc=new TextEncoder();
async function sha(s:string){return [...new Uint8Array(await crypto.subtle.digest("SHA-256",enc.encode(s)))].map(x=>x.toString(16).padStart(2,"0")).join("");}
function randomState(){const b=crypto.getRandomValues(new Uint8Array(32));return [...b].map(x=>x.toString(16).padStart(2,"0")).join("");}
Deno.serve(async(req:Request)=>{
 if(req.method==="OPTIONS")return new Response("ok",{headers:cors});
 if(req.method!=="POST")return Response.json({error:"method_not_allowed"},{status:405,headers:cors});
 try{
  const auth=req.headers.get("Authorization");if(!auth?.startsWith("Bearer "))return Response.json({error:"sign_in_required"},{status:401,headers:cors});
  const url=Deno.env.get("SUPABASE_URL")!,anon=Deno.env.get("SUPABASE_ANON_KEY")!,service=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
  const appId=Deno.env.get("META_APP_ID"),redirect=Deno.env.get("META_REDIRECT_URI"),version=Deno.env.get("META_GRAPH_VERSION");
  if(!appId||!redirect||!version)return Response.json({error:"meta_oauth_not_configured"},{status:503,headers:cors});
  const userClient=createClient(url,anon,{global:{headers:{Authorization:auth}}});
  const {data:{user},error}=await userClient.auth.getUser();if(error||!user)return Response.json({error:"invalid_session"},{status:401,headers:cors});
  const {vendor_id}=await req.json();
  const {data:vendor}=await userClient.from("vendors").select("id").eq("id",vendor_id).eq("owner_user_id",user.id).eq("status","approved").maybeSingle();
  if(!vendor)return Response.json({error:"approved_vendor_required"},{status:403,headers:cors});
  const state=randomState(),admin=createClient(url,service,{auth:{persistSession:false,autoRefreshToken:false}});
  const {error:saveError}=await admin.rpc("save_oauth_state",{p_hash:await sha(state),p_owner:user.id,p_vendor:vendor.id,p_expiry:new Date(Date.now()+10*60*1000).toISOString()});
  if(saveError)return Response.json({error:"could_not_start_social_connection"},{status:500,headers:cors});
  const scopes=Deno.env.get("META_SCOPES")??"pages_show_list,pages_read_engagement,instagram_basic,instagram_content_publish";
  const target=new URL(`https://www.facebook.com/${version}/dialog/oauth`);
  target.searchParams.set("client_id",appId);target.searchParams.set("redirect_uri",redirect);target.searchParams.set("state",state);target.searchParams.set("response_type","code");target.searchParams.set("scope",scopes);
  return Response.json({authorization_url:target.toString()},{headers:cors});
 }catch{return Response.json({error:"social_connection_start_failed"},{status:400,headers:cors});}
});