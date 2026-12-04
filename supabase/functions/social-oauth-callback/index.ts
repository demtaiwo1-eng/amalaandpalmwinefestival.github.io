import { createClient } from "npm:@supabase/supabase-js@2";
const enc=new TextEncoder();
function b64(b:Uint8Array){return btoa(String.fromCharCode(...b));}
async function sha(s:string){return [...new Uint8Array(await crypto.subtle.digest("SHA-256",enc.encode(s)))].map(x=>x.toString(16).padStart(2,"0")).join("");}
async function encryptToken(token:string){
 const raw=Deno.env.get("SOCIAL_TOKEN_ENCRYPTION_KEY");if(!raw)throw new Error("token_encryption_not_configured");
 const keyBytes=Uint8Array.from(atob(raw),c=>c.charCodeAt(0));if(keyBytes.length!==32)throw new Error("token_encryption_key_must_be_32_bytes");
 const key=await crypto.subtle.importKey("raw",keyBytes,{name:"AES-GCM"},false,["encrypt"]);
 const iv=crypto.getRandomValues(new Uint8Array(12)),cipher=new Uint8Array(await crypto.subtle.encrypt({name:"AES-GCM",iv},key,enc.encode(token)));
 return b64(iv)+"."+b64(cipher);
}
Deno.serve(async(req:Request)=>{
 const origin=(Deno.env.get("APP_URL")??Deno.env.get("APP_ORIGIN")??"https://demtaiwo1-eng.github.io/amalaandpalmwinefestival.github.io/").replace(/\\/+$/,"");
 try{
  const incoming=new URL(req.url),code=incoming.searchParams.get("code"),state=incoming.searchParams.get("state"),providerError=incoming.searchParams.get("error");
  if(providerError||!code||!state)return Response.redirect(origin+"/?social=cancelled",302);
  const url=Deno.env.get("SUPABASE_URL")!,service=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,appId=Deno.env.get("META_APP_ID")!,appSecret=Deno.env.get("META_APP_SECRET")!,redirect=Deno.env.get("META_REDIRECT_URI")!,version=Deno.env.get("META_GRAPH_VERSION")!;
  const admin=createClient(url,service,{auth:{persistSession:false,autoRefreshToken:false}});
  const {data:states,error:stateError}=await admin.rpc("consume_oauth_state",{p_hash:await sha(state)});
  const saved=Array.isArray(states)?states[0]:states;if(stateError||!saved?.owner_user_id||!saved?.vendor_id)return Response.redirect(origin+"/?social=expired",302);

  const tokenUrl=new URL(`https://graph.facebook.com/${version}/oauth/access_token`);
  tokenUrl.searchParams.set("client_id",appId);tokenUrl.searchParams.set("client_secret",appSecret);tokenUrl.searchParams.set("redirect_uri",redirect);tokenUrl.searchParams.set("code",code);
  const shortRes=await fetch(tokenUrl);const shortData=await shortRes.json();if(!shortRes.ok||!shortData.access_token)throw new Error("meta_token_exchange_failed");
  const longUrl=new URL(`https://graph.facebook.com/${version}/oauth/access_token`);
  longUrl.searchParams.set("grant_type","fb_exchange_token");longUrl.searchParams.set("client_id",appId);longUrl.searchParams.set("client_secret",appSecret);longUrl.searchParams.set("fb_exchange_token",shortData.access_token);
  const longRes=await fetch(longUrl);const longData=await longRes.json();const userToken=longData.access_token??shortData.access_token;
  const pagesRes=await fetch(`https://graph.facebook.com/${version}/me/accounts?fields=id,name,access_token,instagram_business_account{id,username}&access_token=${encodeURIComponent(userToken)}`);
  const pages=await pagesRes.json();if(!pagesRes.ok||!Array.isArray(pages.data)||pages.data.length===0)throw new Error("no_manageable_facebook_pages_found");
  const page=pages.data.find((p:any)=>p.instagram_business_account)??pages.data[0];
  const pageToken=page.access_token??userToken;
  const scopes=(Deno.env.get("META_SCOPES")??"pages_show_list,pages_read_engagement,instagram_basic,instagram_content_publish").split(",");
  const save=async(provider:"facebook"|"instagram",externalId:string,handle:string,token:string)=>{
   const {data:connection,error}=await admin.from("social_connections").insert({owner_user_id:saved.owner_user_id,vendor_id:saved.vendor_id,provider,external_account_id:externalId,handle,scopes,status:"connected",connected_at:new Date().toISOString()}).select("id").single();
   if(error||!connection)throw new Error("social_connection_record_failed");
   const ciphertext=await encryptToken(token);
   const {error:storeError}=await admin.rpc("store_social_token",{p_connection_id:connection.id,p_access:ciphertext,p_refresh:null,p_expiry:longData.expires_in?new Date(Date.now()+longData.expires_in*1000).toISOString():null});
   if(storeError)throw new Error("social_token_storage_failed");
  };
  await save("facebook",page.id,page.name,pageToken);
  if(page.instagram_business_account)await save("instagram",page.instagram_business_account.id,"@"+(page.instagram_business_account.username??""),pageToken);
  return Response.redirect(origin+"/?social=connected",302);
 }catch(_e){return Response.redirect(origin+"/?social=error",302);}
});