import { createClient } from "npm:@supabase/supabase-js@2";
const cors={"Access-Control-Allow-Origin":Deno.env.get("APP_ORIGIN")??"*","Access-Control-Allow-Headers":"authorization, apikey, content-type","Access-Control-Allow-Methods":"POST, OPTIONS"};
function unb64(s:string){return Uint8Array.from(atob(s),c=>c.charCodeAt(0));}
async function decryptToken(value:string){
 const raw=Deno.env.get("SOCIAL_TOKEN_ENCRYPTION_KEY");if(!raw)throw new Error("token_encryption_not_configured");
 const keyBytes=unb64(raw);if(keyBytes.length!==32)throw new Error("invalid_encryption_key");
 const [ivPart,cipherPart]=value.split(".");if(!ivPart||!cipherPart)throw new Error("invalid_encrypted_token");
 const key=await crypto.subtle.importKey("raw",keyBytes,{name:"AES-GCM"},false,["decrypt"]);
 const plain=await crypto.subtle.decrypt({name:"AES-GCM",iv:unb64(ivPart)},key,unb64(cipherPart));
 return new TextDecoder().decode(plain);
}
Deno.serve(async(req:Request)=>{
 if(req.method==="OPTIONS")return new Response("ok",{headers:cors});
 if(req.method!=="POST")return Response.json({error:"method_not_allowed"},{status:405,headers:cors});
 try{
  const auth=req.headers.get("Authorization");if(!auth?.startsWith("Bearer "))return Response.json({error:"sign_in_required"},{status:401,headers:cors});
  const url=Deno.env.get("SUPABASE_URL")!,anon=Deno.env.get("SUPABASE_ANON_KEY")!,service=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,version=Deno.env.get("META_GRAPH_VERSION");
  const userClient=createClient(url,anon,{global:{headers:{Authorization:auth}}}),admin=createClient(url,service,{auth:{persistSession:false,autoRefreshToken:false}});
  const {data:{user},error:authError}=await userClient.auth.getUser();if(authError||!user)return Response.json({error:"invalid_session"},{status:401,headers:cors});
  const {vendor_id}=await req.json();
  const {data:vendor}=await userClient.from("vendors").select("id").eq("id",vendor_id).eq("owner_user_id",user.id).eq("status","approved").maybeSingle();
  if(!vendor)return Response.json({error:"approved_vendor_required"},{status:403,headers:cors});
  const {data:connection,error}=await userClient.from("social_connections").select("id,external_account_id,handle").eq("vendor_id",vendor.id).eq("provider","instagram").eq("status","connected").maybeSingle();
  if(error||!connection)return Response.json({error:"instagram_not_connected"},{status:404,headers:cors});
  const {data:secretRows,error:secretError}=await admin.rpc("read_social_token",{p_connection_id:connection.id});
  const saved=Array.isArray(secretRows)?secretRows[0]:secretRows;
  if(secretError||!saved?.access_token_ciphertext)return Response.json({error:"social_token_unavailable"},{status:500,headers:cors});
  const token=await decryptToken(saved.access_token_ciphertext);
  const fields="id,caption,media_type,media_url,permalink,thumbnail_url,timestamp";
  const api=`https://graph.facebook.com/${version}/${connection.external_account_id}/media?fields=${fields}&limit=30&access_token=${encodeURIComponent(token)}`;
  const response=await fetch(api),payload=await response.json();
  if(!response.ok)return Response.json({error:payload.error?.message??"instagram_media_fetch_failed"},{status:502,headers:cors});
  return Response.json({items:(payload.data??[]).map((m:any)=>({id:m.id,caption:m.caption??"",media_type:m.media_type,media_url:m.media_url??m.thumbnail_url??null,permalink:m.permalink,timestamp:m.timestamp}))},{headers:cors});
 }catch(error){return Response.json({error:error instanceof Error?error.message:"social_media_library_failed"},{status:500,headers:cors});}
});