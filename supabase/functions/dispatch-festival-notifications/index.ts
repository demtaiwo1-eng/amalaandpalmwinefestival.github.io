import { createClient } from "npm:@supabase/supabase-js@2";

// Hard development lock: do not remove until the owner explicitly authorizes activation.
const ACTIVATION_HOLD = true;
const cors={"Access-Control-Allow-Origin":Deno.env.get("APP_ORIGIN")??"*","Access-Control-Allow-Headers":"authorization, apikey, content-type","Access-Control-Allow-Methods":"POST, OPTIONS"};
Deno.serve(async(req:Request)=>{
 if(req.method==="OPTIONS")return new Response("ok",{headers:cors});if(req.method!=="POST")return Response.json({error:"method_not_allowed"},{status:405,headers:cors});
 if(ACTIVATION_HOLD || Deno.env.get("FESTIVAL_EMAIL_DELIVERY_ENABLED")!=="true")return Response.json({error:"email_delivery_on_hold",sent:0,queued:true},{status:423,headers:cors});
 try{
  const auth=req.headers.get("Authorization");if(!auth?.startsWith("Bearer "))return Response.json({error:"sign_in_required"},{status:401,headers:cors});
  const url=Deno.env.get("SUPABASE_URL")!,anon=Deno.env.get("SUPABASE_ANON_KEY")!,service=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,brevo=Deno.env.get("BREVO_API_KEY"),sender=Deno.env.get("BREVO_SENDER_EMAIL");
  const internal=auth==="Bearer "+service;let userId:string|null=null;
  if(!internal){
   const uc=createClient(url,anon,{global:{headers:{Authorization:auth}}});const {data:{user},error}=await uc.auth.getUser();if(error||!user)return Response.json({error:"invalid_session"},{status:401,headers:cors});
   const {data:profile}=await uc.from("profiles").select("role").eq("id",user.id).maybeSingle();const {data:member}=await uc.from("festival_team_members").select("team_role,permissions,status").eq("user_id",user.id).eq("status","active").maybeSingle();
   const adminAccess=profile?.role==="organizer"||!!(member&&(["owner","administrator"].includes(member.team_role)||(member.permissions||[]).includes("notifications.manage")));
   if(!adminAccess)userId=user.id;
  }
  const admin=createClient(url,service,{auth:{persistSession:false,autoRefreshToken:false}});
  let queue=admin.from("festival_notifications").select("id,user_id,title,body,email_status").eq("email_status","queued").order("created_at",{ascending:true}).limit(25);
  if(userId)queue=queue.eq("user_id",userId);
  const {data:rows,error:qe}=await queue;
  if(qe)throw qe;let sent=0,skipped=0,failed=0;
  for(const n of rows||[]){
   if(!brevo||!sender){skipped++;continue;}
   const {data:userData}=await admin.auth.admin.getUserById(n.user_id);const email=userData.user?.email;
   if(!email){await admin.from("festival_notifications").update({email_status:"failed",email_error:"Recipient email unavailable"}).eq("id",n.id);failed++;continue;}
   const resp=await fetch("https://api.brevo.com/v3/smtp/email",{method:"POST",headers:{"api-key":brevo,"Content-Type":"application/json"},body:JSON.stringify({sender:{email:sender,name:"Amala & Palmwine Festival"},to:[{email}],subject:n.title,htmlContent:"<div style='font-family:Arial,sans-serif;line-height:1.6'><h2>"+n.title.replace(/[&<>]/g,c=>({"&":"&amp;","<":"&lt;",">":"&gt;"}[c]!))+"</h2><p>"+n.body.replace(/[&<>]/g,c=>({"&":"&amp;","<":"&lt;",">":"&gt;"}[c]!))+"</p><p>Amala & Palmwine Festival</p></div>"})});
   const result=await resp.json();if(resp.ok){await admin.from("festival_notifications").update({email_status:"sent",email_error:null}).eq("id",n.id);sent++;}else{await admin.from("festival_notifications").update({email_status:"failed",email_error:String(result.message||"Brevo delivery failed").slice(0,500)}).eq("id",n.id);failed++;}
  }
  return Response.json({processed:(rows||[]).length,sent,skipped,failed,remaining:(rows||[]).length>=25},{headers:cors});
 }catch{return Response.json({error:"notification_dispatch_failed"},{status:500,headers:cors});}
});