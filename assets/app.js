(() => {
  const cfg = window.APF_CONFIG || {};
  // Development hold: payment checkout, refund execution and outbound email stay disabled until explicit owner activation.
  const ACTIVATION_HOLD = true;
  const configured = /^https:\/\//.test(cfg.supabaseUrl || "") && !!cfg.supabasePublishableKey;
  const client = configured && window.supabase?.createClient
    ? window.supabase.createClient(cfg.supabaseUrl, cfg.supabasePublishableKey)
    : null;
  let currentUser = null;
  let currentProfile = null;

  const $ = (id) => document.getElementById(id);
  const esc = (value) => String(value ?? "").replace(/[&<>"']/g, (c) => ({ "&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;" }[c]));
  const money = (kobo) => new Intl.NumberFormat("en-NG",{style:"currency",currency:"NGN",maximumFractionDigits:0}).format(Number(kobo||0)/100);
  const slugify = (value) => String(value).toLowerCase().trim().replace(/[^a-z0-9]+/g,"-").replace(/^-|-$/g,"").slice(0,48);
  const message = (node, text, error=false) => { if(node){node.textContent=text;node.style.color=error?"#a12d20":"#315b3e";} };
  const needBackend = () => { if(client)return true; alert("The database is not connected yet. The Supabase project must be selected and configured before live accounts can be used."); return false; };

  const modal = document.createElement("div");
  modal.className="apf-modal";
  modal.id="apfAuthModal";
  modal.innerHTML=`<section class="apf-dialog" role="dialog" aria-modal="true" aria-labelledby="apfAuthTitle">
    <button class="apf-close" type="button" aria-label="Close">×</button>
    <span class="tag">Festival account</span><h2 id="apfAuthTitle">Welcome to the festival.</h2>
    <p class="apf-muted">Create an account to save your interest, manage tickets and access your participant portal.</p>
    <form class="apf-form" id="apfAuthForm">
      <div class="field" id="apfNameWrap"><label for="apfName">Your name</label><input id="apfName" autocomplete="name" placeholder="Full name"></div>
      <div class="field"><label for="apfEmail">Email address</label><input id="apfEmail" type="email" required autocomplete="email" placeholder="you@example.com"></div>
      <div class="field"><label for="apfPassword">Password</label><input id="apfPassword" type="password" required minlength="8" autocomplete="current-password" placeholder="At least 8 characters"></div>
      <button class="btn" id="apfAuthSubmit" type="submit">Create account</button>
      <p class="apf-message" id="apfAuthMessage" aria-live="polite"></p>
    </form>
    <button class="apf-auth-button" id="apfAuthMode" type="button">Already have an account? Sign in</button>
  </section>`;
  document.body.appendChild(modal);
  let authMode="signup";
  function openAuth(mode="signup"){authMode=mode;modal.classList.add("open");$("apfAuthTitle").textContent=mode==="signup"?"Create your festival account":"Welcome back";$("apfNameWrap").classList.toggle("apf-hidden",mode==="signin");$("apfAuthSubmit").textContent=mode==="signup"?"Create account":"Sign in";$("apfAuthMode").textContent=mode==="signup"?"Already have an account? Sign in":"New here? Create an account";message($("apfAuthMessage"),"");}
  function closeAuth(){modal.classList.remove("open");}
  modal.querySelector(".apf-close").addEventListener("click",closeAuth);
  modal.addEventListener("click",e=>{if(e.target===modal)closeAuth();});
  $("apfAuthMode").addEventListener("click",()=>openAuth(authMode==="signup"?"signin":"signup"));
  $("apfAuthForm").addEventListener("submit",async e=>{
    e.preventDefault();if(!needBackend())return;
    const email=$("apfEmail").value.trim(),password=$("apfPassword").value,name=$("apfName").value.trim();
    const submit=$("apfAuthSubmit");submit.disabled=true;
    try{
      if(authMode==="signup"){
        const {data,error}=await client.auth.signUp({email,password,options:{data:{display_name:name}}});
        if(error)throw error;
        if(data.session){message($("apfAuthMessage"),"Account created. You are signed in.");closeAuth();}
        else message($("apfAuthMessage"),"Account created. Check your email to confirm the address, then sign in.");
      }else{
        const {error}=await client.auth.signInWithPassword({email,password});if(error)throw error;
        message($("apfAuthMessage"),"Signed in successfully.");closeAuth();
      }
    }catch(err){message($("apfAuthMessage"),err.message||"Authentication failed.",true);}
    finally{submit.disabled=false;}
  });

  function addNavAuth(){
    const nav=document.querySelector(".nav");
    if(!nav||$("apfNavAuth"))return;
    const btn=document.createElement("button");btn.id="apfNavAuth";btn.className="apf-auth-button";btn.textContent="Sign in";
    btn.addEventListener("click",()=>currentUser?signOut():openAuth("signup"));
    const ticketLink=[...nav.children].find(el=>el.matches('a[href="#tickets"]'));nav.insertBefore(btn,ticketLink||nav.lastElementChild);
  }
  async function signOut(){if(client)await client.auth.signOut();}
  async function refreshSession(){
    if(!client){addNavAuth();const b=$("apfNavAuth");if(b)b.title="Connect the festival database to enable accounts";return;}
    const {data:{user}}=await client.auth.getUser();currentUser=user;
    currentProfile=null;
    if(user){const {data}=await client.from("profiles").select("id,display_name,phone,role").eq("id",user.id).maybeSingle();currentProfile=data;}
    addNavAuth();const b=$("apfNavAuth");if(b)b.textContent=user?(currentProfile?.display_name||user.email.split("@")[0])+" · Sign out":"Sign in";
    const inviteToken=new URLSearchParams(location.search).get("team_invite");
    if(user&&inviteToken&&!window.__apfInviteClaiming){
      window.__apfInviteClaiming=true;
      const {error:inviteError}=await client.rpc("accept_festival_team_invite",{p_token:inviteToken});
      if(!inviteError){const cleanUrl=new URL(location.href);cleanUrl.searchParams.delete("team_invite");history.replaceState({},document.title,cleanUrl.pathname+cleanUrl.hash);alert("Your festival team invitation has been accepted. Sign out and back in if your access menu does not update immediately.");}
      else alert("The festival invitation could not be accepted: "+inviteError.message);
      window.__apfInviteClaiming=false;
    }
  }
  if(client){
    client.auth.onAuthStateChange((_event,session)=>{currentUser=session?.user||null;setTimeout(refreshSession,0);});
  }
  addNavAuth();refreshSession();

  async function getPublishedEvent(){
    const {data,error}=await client.from("events").select("id,name,starts_at,venue_name").eq("status","published").order("starts_at",{ascending:true}).limit(1).maybeSingle();
    if(error)throw error;return data;
  }

  // Replace the local-only interest prototype with a persistent, authenticated record.
  $("interestForm")?.addEventListener("submit",async e=>{
    e.preventDefault();e.stopImmediatePropagation();
    if(!needBackend())return;
    if(!currentUser){openAuth("signup");message($("interestResult"),"Sign in or create an account first so your interest is saved to the festival database.",true);return;}
    const btn=e.submitter; if(btn)btn.disabled=true;
    try{
      const event=await getPublishedEvent();
      const displayName=$("guestName").value.trim(),phone=$("guestPhone").value.trim();
      await client.from("profiles").update({display_name:displayName,phone}).eq("id",currentUser.id);
      const {error}=await client.from("guest_interests").upsert({
        user_id:currentUser.id,event_id:event?.id??null,category:$("guestInterest").value,group_size:parseInt($("guestCount").value,10)||1
      },{onConflict:"user_id,event_id,category"});
      if(error)throw error;
      message($("interestResult"),"Your interest has been saved to the festival database. The 10% offer applies only when the organizer has activated the matching event promotion.");
      e.target.reset();
    }catch(err){message($("interestResult"),err.message||"Could not save your interest.",true);}
    finally{if(btn)btn.disabled=false;}
  },true);

  // Real ticket inventory and checkout; all prices and discounts are calculated on the server.
  const ticketStore=document.createElement("div");ticketStore.id="liveTicketStore";ticketStore.className="apf-live-grid";
  $("tickets")?.querySelector(".interest-box")?.after(ticketStore);
  async function loadTicketStore(){
    if(!client){ticketStore.innerHTML='<div class="apf-live-card"><strong>Online ticket sales</strong><p class="apf-muted">Ticket inventory and checkout will appear here once the festival database is connected.</p></div>';return;}
    try{
      const event=await getPublishedEvent();
      if(!event){ticketStore.innerHTML='<div class="apf-live-card"><strong>Tickets opening soon</strong><p class="apf-muted">The organizer has not published the event and ticket categories yet.</p></div>';return;}
      const {data:types,error}=await client.from("ticket_types").select("id,name,description,price_kobo,quantity_total,quantity_sold,quantity_reserved").eq("event_id",event.id).eq("is_active",true);
      if(error)throw error;
      ticketStore.innerHTML=(types||[]).map(t=>`<article class="apf-live-card"><span class="tag">Official ticket</span><h3>${esc(t.name)}</h3><p class="apf-muted">${esc(t.description||"Festival admission")}</p><strong>${money(t.price_kobo)}</strong><p class="apf-muted">${Math.max(0,t.quantity_total-t.quantity_sold-t.quantity_reserved)} available</p><label class="apf-muted">Quantity <select id="qty-${t.id}">${Array.from({length:Math.min(10,Math.max(1,t.quantity_total-t.quantity_sold-t.quantity_reserved))},(_,i)=>`<option value="${i+1}">${i+1}</option>`).join("")}</select></label><label class="apf-muted">Interest discount code <input id="promo-${t.id}" placeholder="Organizer code (e.g. INTEREST10)"></label><button class="btn" data-buy-ticket="${t.id}">Buy ticket</button></article>`).join("")||'<div class="apf-live-card">Ticket sales are not open yet.</div>';
      ticketStore.querySelectorAll("[data-buy-ticket]").forEach(btn=>btn.addEventListener("click",async()=>{
        if(ACTIVATION_HOLD){alert("Festival activation is on hold. Ticket checkout is not available yet.");return;}
        if(!currentUser){openAuth("signup");return;}
        btn.disabled=true;const id=btn.dataset.buyTicket;
        try{const {data,error}=await client.functions.invoke("create-ticket-checkout",{body:{ticket_type_id:id,quantity:Number($("qty-"+id).value),promo_code:$("promo-"+id).value.trim()||null}});if(error)throw error;if(!data?.authorization_url)throw new Error(data?.error||"Checkout unavailable");location.href=data.authorization_url;}
        catch(err){alert(err.message||"Could not start checkout.");btn.disabled=false;}
      }));
    }catch(err){ticketStore.innerHTML='<div class="apf-live-card">Ticket store could not load: '+esc(err.message)+'</div>';}
  }
  loadTicketStore();

  // Vendor application is persisted and media is stored in the private festival bucket.
  $("portalPanel")?.addEventListener("submit",async e=>{
    if(e.target.id==="vendorForm"){
      e.preventDefault();e.stopImmediatePropagation();
      if(!needBackend())return;if(!currentUser){openAuth("signup");return;}
      const form=e.target,fields=form.elements,name=fields.namedItem("business_name").value.trim(),category=fields.namedItem("category").value,email=fields.namedItem("contact_email").value.trim(),phone=fields.namedItem("contact_phone").value.trim(),handle=fields.namedItem("instagram_handle").value.trim(),description=fields.namedItem("description").value.trim();
      const btn=form.querySelector('button[type="submit"]');btn.disabled=true;
      try{
        const {data:vendor,error}=await client.from("vendors").insert({owner_user_id:currentUser.id,business_name:name,slug:slugify(name)+"-"+crypto.randomUUID().slice(0,6),category,contact_email:email,contact_phone:phone,instagram_handle:handle,description}).select("id").single();
        if(error)throw error;
        const files=fields.namedItem("media").files||[];
        for(const file of files){
          const path=currentUser.id+"/"+vendor.id+"/"+Date.now()+"-"+file.name.replace(/[^a-zA-Z0-9._-]/g,"_");
          const {error:uploadError}=await client.storage.from("festival-vendor-media").upload(path,file,{contentType:file.type,upsert:false});
          if(uploadError)throw uploadError;
          const {error:mediaError}=await client.from("vendor_media").insert({vendor_id:vendor.id,media_type:file.type.startsWith("video/")?"video":"image",storage_path:path,caption:description,moderation_status:"pending"});
          if(mediaError)throw mediaError;
        }
        message($("vendorResult"),"Vendor / exhibitor application submitted. The festival team will review your details before approval.");
      }catch(err){message($("vendorResult"),err.message||"Vendor application failed.",true);}
      finally{btn.disabled=false;}
    }
    if(e.target.id==="performerForm"){
      e.preventDefault();e.stopImmediatePropagation();
      if(!needBackend())return;if(!currentUser){openAuth("signup");return;}
      const f=e.target,inputs=f.querySelectorAll("input,textarea"),btn=f.querySelector("button[type=submit]");btn.disabled=true;
      try{const {error}=await client.from("performer_applications").insert({user_id:currentUser.id,act_name:inputs[0].value.trim(),contact_email:inputs[1].value.trim(),description:inputs[2].value.trim()});if(error)throw error;message($("performerResult"),"Performer application submitted to the organizer.");f.reset();}
      catch(err){message($("performerResult"),err.message||"Application failed.",true);}finally{btn.disabled=false;}
    }
  },true);

  async function performerWalletPortal(){
    if(!currentUser){openAuth("signin");return;}
    const panel=$("portalContent");
    const {data:acts,error}=await client.from("performer_applications").select("id,act_name,status").eq("user_id",currentUser.id);
    if(error)throw error;
    if(!acts?.length){panel.insertAdjacentHTML("beforeend","<section class='apf-live-card'><h3>Performer wallet</h3><p class='apf-muted'>No performer application is linked to this account yet.</p></section>");return;}
    const ids=acts.map(a=>a.id);
    const [balances,tips]=await Promise.all([
      client.from("festival_wallet_artist_balances").select("performer_application_id,balance_kobo,updated_at").in("performer_application_id",ids),
      client.from("festival_wallet_artist_tips").select("performer_application_id,amount_kobo,message,reference,created_at").in("performer_application_id",ids).order("created_at",{ascending:false}).limit(50)
    ]);
    const box=document.createElement("section");box.className="apf-live-card";
    box.innerHTML="<span class='tag'>Performer wallet</span><h3>Tips received</h3><p class='apf-muted'>Every guest tip is deducted from the guest's festival wallet and credited to your performer balance in the same transaction. These are festival settlement credits, not an automatic bank payout.</p>"+acts.map(a=>{const b=(balances.data||[]).find(x=>x.performer_application_id===a.id);const rows=(tips.data||[]).filter(t=>t.performer_application_id===a.id);return "<article class='apf-live-card'><strong>"+esc(a.act_name)+" · "+esc(a.status)+"</strong><div class='apf-wallet-balance'><span>Tips credited</span><strong>"+money(b?.balance_kobo||0)+"</strong></div>"+(rows.map(t=>"<div class='apf-actions'><strong>"+money(t.amount_kobo)+"</strong><span>"+new Date(t.created_at).toLocaleString()+"</span><small>"+esc(t.message||"No message")+" · "+esc(t.reference)+"</small></div>").join("")||"<p class='apf-muted'>No tips received yet.</p>")+"</article>";}).join("");
    panel.append(box);
  }
  async function vendorPortal(){
    if(!currentUser){openAuth("signup");return;}
    const panel=$("portalContent");
    const {data:vendor,error}=await client.from("vendors").select("id,business_name,status,category").eq("owner_user_id",currentUser.id).maybeSingle();
    if(error)throw error;
    if(!vendor){panel.innerHTML+='<div class="apf-live-card"><strong>No vendor application found.</strong><p class="apf-muted">Submit the vendor application above to create your shop.</p></div>';return;}
    const {data:stats}=await client.from("vendor_analytics").select("*").eq("vendor_id",vendor.id).maybeSingle();
    const {data:connections}=await client.from("social_connections").select("id,handle,status").eq("vendor_id",vendor.id).eq("provider","instagram");
    const {data:packages}=await client.from("vendor_packages").select("id,name,description,fee_kobo,advance_discount_percent,advance_deadline").eq("is_active",true).order("fee_kobo");
    const {data:enrollments}=await client.from("vendor_enrollments").select("id,status,total_kobo,discount_kobo,created_at").eq("vendor_id",vendor.id).order("created_at",{ascending:false});
    const {data:shopOrders}=await client.from("vendor_orders").select("id,total_kobo,status,fulfillment_status,delivery_notes,created_at").eq("vendor_id",vendor.id).order("created_at",{ascending:false}).limit(30);
    const {data:bookingEnquiries}=await client.from("vendor_booking_enquiries").select("id,customer_name,phone,event_date,event_type,guest_count,service_request,status,created_at").eq("vendor_id",vendor.id).order("created_at",{ascending:false}).limit(50);
    panel.innerHTML=`<div class="apf-live-card"><span class="tag">${esc(vendor.status)}</span><h3>${esc(vendor.business_name)}</h3><div class="apf-admin-grid"><div class="apf-kpi"><strong>${stats?.interested_customers??0}</strong><span>Interested customers</span></div><div class="apf-kpi"><strong>${stats?.enquiries??0}</strong><span>Enquiries</span></div><div class="apf-kpi"><strong>${stats?.paid_orders??0}</strong><span>Paid shop orders</span></div><div class="apf-kpi"><strong>${money(stats?.shop_gross_kobo??0)}</strong><span>Shop revenue</span></div></div><p class="apf-muted">Interest counts represent explicit customer actions. Sales are counted only after verified payment.</p>${vendor.status==="approved"?`<form id="apfProductForm" class="form-grid"><div class="field"><label>Product / menu item</label><input name="name" required></div><div class="field"><label>Regular price (NGN)</label><input name="price" type="number" min="1" required></div><div class="field"><label>Festival sale price (NGN, optional)</label><input name="sale_price" type="number" min="1" placeholder="Must be lower than regular price"></div><div class="field"><label>Offer label</label><input name="promotion_label" maxlength="60" placeholder="Festival guest offer"></div><div class="field full"><label>Description</label><textarea name="description"></textarea></div><div class="field full"><label>Product image URL (optional)</label><input name="image_url" type="url" placeholder="https://..."></div><div class="field full"><button class="btn">Add to my shop</button><p id="apfProductMessage" class="apf-message"></p></div></form><div id="apfVendorProducts"></div>`:"<p class='apf-muted'>Your vendor application is awaiting approval. Package enrollment can be paid now; shop listings unlock after approval.</p>"}<div class="apf-live-card"><h3>Advance event booking enquiries</h3><div class="apf-booking-inbox">${(bookingEnquiries||[]).map(b=>`<article class="apf-live-card"><span class="tag">${esc(b.status)}</span><strong>${esc(b.customer_name)} · ${esc(b.event_type)}</strong><p class="apf-muted">${esc(b.event_date)} · ${esc(b.guest_count)} guests · ${esc(b.phone)}</p><p>${esc(b.service_request||"No extra requirements supplied.")}</p><div class="apf-actions"><select data-booking-status="${b.id}"><option value="new" ${b.status==="new"?"selected":""}>New</option><option value="contacted" ${b.status==="contacted"?"selected":""}>Contacted</option><option value="quoted" ${b.status==="quoted"?"selected":""}>Quoted</option><option value="accepted" ${b.status==="accepted"?"selected":""}>Accepted</option><option value="declined" ${b.status==="declined"?"selected":""}>Declined</option><option value="completed" ${b.status==="completed"?"selected":""}>Completed</option></select><button type="button" data-save-booking="${b.id}">Update enquiry</button></div></article>`).join("")||"<p class=\"apf-muted\">No advance booking enquiries yet.</p>"}</div></div><div class="apf-live-card"><h3>Recent customer orders</h3><div id="apfVendorOrders"></div></div><div class="apf-live-card"><h3>Vendor participation packages</h3><p class="apf-muted">The organizer may offer an advance-payment discount before the published deadline. The final fee is calculated by the server at checkout.</p>${(packages||[]).map(p=>`<div class="apf-actions"><strong>${esc(p.name)}</strong><span>${money(p.fee_kobo)} · ${Number(p.advance_discount_percent)>0?esc(p.advance_discount_percent)+"% early payment saving": "Standard rate"}</span><button data-vendor-package="${p.id}">Pay and reserve</button></div>`).join("")||"<p class='apf-muted'>No vendor packages have been published yet.</p>"}</div><p class="apf-muted">Your enrollment payments: ${(enrollments||[]).map(x=>esc(x.status)+" · "+money(x.total_kobo)).join(" | ")||"None yet"}</p><div class="apf-actions"><button id="apfConnectInstagram" ${vendor.status!=="approved"?"disabled":""}>Connect Instagram</button></div><p class="apf-muted">${connections?.map(c=>esc(c.handle||"Instagram account")+" · "+esc(c.status)).join("<br>")||"No Instagram account connected."}</p><div class="apf-actions"><button id="apfLoadSocialMedia">Browse connected Instagram posts</button></div><div id="apfSocialMediaLibrary" class="apf-live-grid"></div></div>`;

    if(vendor.status==="approved"){
      const [settlement,settledPayments]=await Promise.all([
        client.from("festival_wallet_vendor_balances").select("balance_kobo,updated_at").eq("vendor_id",vendor.id).maybeSingle(),
        client.from("festival_wallet_payments").select("id,amount_kobo,status,redeemed_at,created_at").eq("vendor_id",vendor.id).eq("status","paid").order("redeemed_at",{ascending:false}).limit(50)
      ]);
      const walletOps=document.createElement("section");walletOps.className="apf-live-card";walletOps.id="apfVendorWalletOps";
      walletOps.innerHTML=`<span class="tag">Festival wallet settlement</span><h3>QR payments & settlement report</h3>
      <div class="apf-wallet-balance"><span>Wallet proceeds recorded for this stall</span><strong>${money(settlement.data?.balance_kobo||0)}</strong></div>
      <p class="apf-muted">This is your festival wallet settlement balance, not a bank payout. Each redeemed QR payment debits the guest and credits this vendor balance in the same database transaction. The organizer controls any later settlement or payout process.</p>
      <h4>Scan a guest payment QR</h4><p class="apf-muted">Scan the guest's QR code or paste its token below. Confirm the amount and stall name with the guest before redeeming. Each token is valid for five minutes and can be redeemed once.</p>
      <form id="apfVendorWalletRedeemForm" class="form-grid"><div class="field full"><label>Guest payment QR token</label><input name="token" required autocomplete="off" placeholder="Scan or paste one-time token"></div><div class="field full"><button class="btn">Verify & accept payment</button><p id="apfVendorWalletRedeemMessage" class="apf-message"></p></div></form>
      <div class="apf-actions"><button type="button" class="btn outline" id="apfVendorStartWalletCamera">Start camera scanner</button><button type="button" class="btn outline" id="apfVendorStopWalletCamera">Stop scanner</button></div><div id="apfVendorWalletReader" style="max-width:420px;margin-top:12px"></div>
      <h4>Recent wallet settlements</h4><div>${(settledPayments.data||[]).map(p=>`<div class="apf-actions"><strong>${money(p.amount_kobo)}</strong><span>Paid · ${new Date(p.redeemed_at||p.created_at).toLocaleString()}</span><small>Ref ${esc(String(p.id).slice(0,8).toUpperCase())}</small></div>`).join("")||"<p class='apf-muted'>No QR wallet payments have been received yet.</p>"}</div>`;
      panel.append(walletOps);
      $("apfVendorWalletRedeemForm")?.addEventListener("submit",async e=>{
        e.preventDefault();const form=e.currentTarget,fd=new FormData(form),button=form.querySelector("button"),token=String(fd.get("token")||"").trim();if(!token)return;
        button.disabled=true;const {error}=await client.rpc("redeem_festival_wallet_payment",{p_token:token});
        message($("apfVendorWalletRedeemMessage"),error?.message||"Payment accepted. The guest wallet was debited and your vendor settlement balance was credited.",!!error);
        if(!error){form.reset();await window.openPortal("vendor");}else button.disabled=false;
      });
      let walletQrScanner=null;
      $("apfVendorStartWalletCamera")?.addEventListener("click",async()=>{
        if(!window.Html5Qrcode){message($("apfVendorWalletRedeemMessage"),"Camera scanner library is unavailable. Paste the QR token instead.",true);return;}
        try{walletQrScanner=new Html5Qrcode("apfVendorWalletReader");await walletQrScanner.start({facingMode:"environment"},{fps:10,qrbox:{width:240,height:240}},async decoded=>{
          const input=$("apfVendorWalletRedeemForm")?.elements.namedItem("token");if(input)input.value=decoded;
          await walletQrScanner.stop();walletQrScanner.clear();walletQrScanner=null;$("apfVendorWalletRedeemForm")?.requestSubmit();
        },()=>{});}catch(err){message($("apfVendorWalletRedeemMessage"),err.message||"Could not start camera. Paste the token instead.",true);}
      });
      $("apfVendorStopWalletCamera")?.addEventListener("click",async()=>{if(walletQrScanner){try{await walletQrScanner.stop();walletQrScanner.clear();}catch{}walletQrScanner=null;}});
    }
    if(vendor.status==="approved"){
      const [leadResult,quoteResult]=await Promise.all([
        client.from("vendor_event_plan_leads").select("id,title,event_type,event_date,venue,guest_count,budget_min_kobo,budget_max_kobo,status,created_at").order("created_at",{ascending:false}).limit(30),
        client.from("event_vendor_quotes").select("id,plan_id,amount_kobo,inclusions,status,expires_at").eq("vendor_id",vendor.id).order("created_at",{ascending:false}).limit(50)
      ]);
      const leads=leadResult.data||[],myQuotes=quoteResult.data||[];
      const leadCards=leads.map(p=>{
        const prior=myQuotes.find(q=>q.plan_id===p.id);
        return `<article class="apf-live-card"><span class="tag">${esc(p.status)}</span><h3>${esc(p.title)}</h3><p class="apf-muted">${esc(p.event_type)} · ${esc(p.event_date||"Date flexible")} · ${esc(p.guest_count)} guests · ${esc(p.venue||"Venue to be confirmed")}</p><p class="apf-muted">Budget: ${p.budget_min_kobo==null?"Not specified":money(p.budget_min_kobo)} – ${p.budget_max_kobo==null?"Not specified":money(p.budget_max_kobo)}</p>${prior?`<p class="tag">Your quote: ${esc(prior.status)} · ${money(prior.amount_kobo)}</p>`:`<form class="form-grid" data-event-quote-form="${p.id}"><div class="field"><label>Your quotation (NGN)</label><input name="amount" type="number" min="0" required></div><div class="field"><label>Quote valid until</label><input name="expires_at" type="date"></div><div class="field full"><label>What is included?</label><textarea name="inclusions" required maxlength="2500" placeholder="Menu, staffing, delivery, setup, equipment and exclusions"></textarea></div><div class="field full"><label>Additional note (optional)</label><input name="vendor_note" maxlength="500"></div><div class="field full"><button class="btn">Send quotation</button></div></form>`}</article>`;
      }).join("");
      panel.insertAdjacentHTML("beforeend",`<section class="apf-live-card" id="apfVendorEventLeads"><span class="tag">Event Command Centre</span><h3>Event planning opportunities</h3><p class="apf-muted">Review customer event briefs and submit clear quotations. Customer contact details remain private until they choose to proceed.</p>${leadCards||"<p class='apf-muted'>No open event requests at the moment.</p>"}</section>`);
      panel.querySelectorAll("[data-event-quote-form]").forEach(form=>form.addEventListener("submit",async e=>{
        e.preventDefault();const fd=new FormData(form),amount=Number(fd.get("amount"));
        if(!Number.isFinite(amount)||amount<0){alert("Enter a valid quotation amount.");return;}
        const button=form.querySelector("button");button.disabled=true;
        const {error}=await client.from("event_vendor_quotes").upsert({plan_id:form.dataset.eventQuoteForm,vendor_id:vendor.id,amount_kobo:Math.round(amount*100),inclusions:String(fd.get("inclusions")).trim(),expires_at:fd.get("expires_at")?new Date(fd.get("expires_at")+"T23:59:59").toISOString():null,vendor_note:String(fd.get("vendor_note")||"").trim()||null,status:"quoted"},{onConflict:"plan_id,vendor_id"});
        if(error){alert(error.message);button.disabled=false;}else{button.textContent="Quotation sent";form.replaceWith(Object.assign(document.createElement("p"),{className:"apf-muted",textContent:"Your quotation has been sent to the customer."}));}
      }));
    }
    panel.querySelectorAll("[data-save-booking]").forEach(button=>button.addEventListener("click",async()=>{
      const id=button.dataset.saveBooking,status=panel.querySelector('[data-booking-status="'+id+'"]')?.value;
      button.disabled=true;
      const {error}=await client.from("vendor_booking_enquiries").update({status}).eq("id",id).eq("vendor_id",vendor.id);
      if(error)alert(error.message);else{button.textContent="Updated";button.closest("article")?.querySelector(".tag")?.replaceChildren(document.createTextNode(status));}
      button.disabled=false;
    }));
    const ordersPanel=$("apfVendorOrders");
    if(ordersPanel){
      ordersPanel.innerHTML=(shopOrders||[]).map(order=>`<div class="apf-live-card apf-order-row" data-order-id="${order.id}"><strong>${money(order.total_kobo)}</strong><span class="tag">${esc(order.status)}</span><p class="apf-muted">${new Date(order.created_at).toLocaleString()} · ${esc(order.fulfillment_status||"awaiting_fulfillment")}</p>${order.status==="paid"?`<div class="form-grid"><div class="field"><label>Fulfilment status</label><select data-order-status><option value="preparing" ${order.fulfillment_status==="preparing"?"selected":""}>Preparing</option><option value="ready_for_pickup" ${order.fulfillment_status==="ready_for_pickup"?"selected":""}>Ready for pickup</option><option value="dispatched" ${order.fulfillment_status==="dispatched"?"selected":""}>Dispatched</option><option value="completed" ${order.fulfillment_status==="completed"?"selected":""}>Completed</option></select></div><div class="field"><label>Customer update / notes</label><input data-order-notes value="${esc(order.delivery_notes||"")}" placeholder="Collection or delivery update"></div></div><button data-save-fulfillment>Save order update</button>`:"<p class='apf-muted'>Awaiting verified payment.</p>"}</div>`).join("")||"<p class='apf-muted'>No customer orders yet.</p>";
      ordersPanel.querySelectorAll("[data-save-fulfillment]").forEach(button=>button.addEventListener("click",async()=>{
        const row=button.closest("[data-order-id]");button.disabled=true;
        const {error}=await client.rpc("update_vendor_order_fulfillment",{p_order_id:row.dataset.orderId,p_status:row.querySelector("[data-order-status]").value,p_notes:row.querySelector("[data-order-notes]").value});
        if(error)alert(error.message);else button.textContent="Saved";
        button.disabled=false;
      }));
    }
    panel.querySelectorAll("[data-vendor-package]").forEach(button=>button.addEventListener("click",async()=>{if(ACTIVATION_HOLD){alert("Vendor package checkout is on hold.");return;}if(!currentUser)return;button.disabled=true;const {data,error}=await client.functions.invoke("create-vendor-enrollment-checkout",{body:{vendor_id:vendor.id,package_id:button.dataset.vendorPackage}});if(error||!data?.authorization_url){alert(error?.message||data?.error||"Could not start vendor payment");button.disabled=false;return;}location.href=data.authorization_url;}));
    $("apfLoadSocialMedia")?.addEventListener("click",async()=>{
      const target=$("apfSocialMediaLibrary");target.textContent="Loading your recent Instagram posts…";
      const {data,error}=await client.functions.invoke("social-media-library",{body:{vendor_id:vendor.id}});
      if(error||!data?.items){target.textContent=error?.message||data?.error||"Could not load social media.";return;}
      target.innerHTML=(data.items||[]).map(item=>`<article class="apf-live-card">${item.media_url?`<img src="${esc(item.media_url)}" alt="Instagram media" style="width:100%;max-height:180px;object-fit:cover;border-radius:10px">`:""}<p class="apf-muted">${esc(item.caption.slice(0,160))}</p><button class="btn outline" data-import-social="${esc(item.id)}">Add to my shop</button></article>`).join("")||"No recent media available.";
      target.querySelectorAll("[data-import-social]").forEach(button=>button.addEventListener("click",async()=>{
        const item=data.items.find(x=>x.id===button.dataset.importSocial);button.disabled=true;
        const {error:saveError}=await client.from("vendor_media").insert({vendor_id:vendor.id,media_type:item.media_type==="VIDEO"?"video":"social_post",source_url:item.media_url,permalink:item.permalink,thumbnail_url:item.media_url,caption:item.caption,provider:"instagram",moderation_status:"pending"});
        if(saveError){alert(saveError.message);button.disabled=false;}else button.textContent="Submitted for approval";
      }));
    });
    const {data:products}=await client.from("vendor_products").select("id,name,description,price_kobo,sale_price_kobo,promotion_label,is_available").eq("vendor_id",vendor.id).order("created_at",{ascending:false});
    if(vendor.status==="approved"){
      $("apfVendorProducts").innerHTML=(products||[]).map(p=>`<div class="apf-actions"><strong>${esc(p.name)}</strong><span>${p.sale_price_kobo?money(p.sale_price_kobo)+" (was "+money(p.price_kobo)+")":money(p.price_kobo)} · ${p.is_available?"Available":"Hidden"}</span></div>`).join("")||'<p class="apf-muted">Your shop has no products yet.</p>';
      $("apfProductForm").addEventListener("submit",async e=>{e.preventDefault();const f=new FormData(e.target);const {error}=await client.from("vendor_products").insert({vendor_id:vendor.id,name:f.get("name"),description:f.get("description"),price_kobo:Math.round(Number(f.get("price"))*100),sale_price_kobo:f.get("sale_price")?Math.round(Number(f.get("sale_price"))*100):null,promotion_label:f.get("promotion_label")||null,image_url:f.get("image_url")||null});message($("apfProductMessage"),error?.message||"Product added to your shop.",!!error);if(!error)vendorPortal();});
    }
    $("apfConnectInstagram")?.addEventListener("click",async()=>{
      message($("apfSocialMediaLibrary"),"External Instagram connection is not being activated during development.",true);
    });
    if(vendor.status==="approved"){
      panel.insertAdjacentHTML("beforeend","<section class='apf-live-card'><h3>Food Passport vendor scanner</h3><p class='apf-muted'>Ask the guest to show their five-minute Food Passport QR from the guest portal. Scan it with your camera or paste its token.</p><button type='button' id='apfStartPassportCamera' class='btn outline'>Scan guest QR with camera</button><div id='apfPassportReader'></div><form id='apfVendorPassportScan'><label>Guest QR token<textarea name='token' required></textarea></label><button class='btn'>Award vendor stamp</button><p id='apfVendorPassportResult' class='apf-message'></p></form></section>");
      $("apfVendorPassportScan")?.addEventListener("submit",async e=>{e.preventDefault();const form=e.currentTarget,button=form.querySelector("button");button.disabled=true;const {data,error}=await client.functions.invoke("scan-food-passport",{body:{passport_token:String(new FormData(form).get("token")).trim()}});message($("apfVendorPassportResult"),error?.message||data?.error||(data?.success?"Stamp awarded.":"Could not award stamp."),!!error||!data?.success);button.disabled=false;if(data?.success)form.reset();});
      $("apfStartPassportCamera")?.addEventListener("click",async()=>{
        if(!window.Html5Qrcode){message($("apfVendorPassportResult"),"Camera scanner library did not load.",true);return;}
        try{const scanner=new Html5Qrcode("apfPassportReader");await scanner.start({facingMode:"environment"},{fps:10,qrbox:{width:220,height:220}},async decoded=>{await scanner.stop();$("apfVendorPassportScan").elements.namedItem("token").value=decoded;$("apfVendorPassportScan").requestSubmit();},()=>{});}
        catch(err){message($("apfVendorPassportResult"),err.message||"Camera access failed.",true);}
      });
    }
  }

  async function guestPortal(){
    if(!currentUser){openAuth("signup");return;}
    const panel=$("portalContent");
    const {data:tickets,error}=await client.from("tickets").select("id,ticket_number,status,event_id,created_at").eq("user_id",currentUser.id).order("created_at",{ascending:false});
    if(error)throw error;
    const {data:shopOrders, error:shopOrderError}=await client.from("vendor_orders").select("id,status,total_kobo,currency,fulfillment_status,delivery_notes,created_at,vendor:vendors(business_name),items:vendor_order_items(quantity,unit_price_kobo,line_total_kobo,product:vendor_products(name))").eq("customer_user_id",currentUser.id).order("created_at",{ascending:false}).limit(30);
    if(shopOrderError)throw shopOrderError;
    const list=tickets||[];
    const [fw,fa,ft,fl]=await Promise.all([
      client.from("festival_wallets").select("wallet_number,balance_kobo").eq("user_id",currentUser.id).maybeSingle(),
      client.from("festival_wallet_receiving_accounts").select("id,bank_name,account_name,account_number,is_virtual_account,instructions").eq("is_active",true),
      client.from("festival_wallet_topups").select("id,requested_amount_kobo,credited_amount_kobo,bank_reference,status,review_note,created_at").eq("user_id",currentUser.id).order("created_at",{ascending:false}).limit(12),
      client.from("festival_wallet_ledger").select("amount_kobo,balance_after_kobo,description,created_at").eq("user_id",currentUser.id).order("created_at",{ascending:false}).limit(8)
    ]);
    let walletHtml="";
    if(fw.data){
      const accountOptions=(fa.data||[]).map(x=>"<option value='"+esc(x.id)+"'>"+esc(x.bank_name+" · "+x.account_name+" · "+x.account_number)+"</option>").join("");
      const bankDetails=(fa.data||[]).map(x=>"<article class='apf-live-card'><strong>"+esc(x.bank_name)+(x.is_virtual_account?" · Virtual account":" · Bank account")+"</strong><p>"+esc(x.account_name)+"</p><p class='apf-wallet-number'>"+esc(x.account_number)+"</p><p class='apf-muted'>"+esc(x.instructions||"Use your wallet ID as transfer narration where supported.")+"</p></article>").join("");
      const topupRows=(ft.data||[]).map(x=>"<div class='apf-actions'><strong>"+money(x.requested_amount_kobo)+"</strong><span class='tag'>"+esc(x.status)+"</span><span>"+new Date(x.created_at).toLocaleString()+"</span><small>"+esc(x.review_note||x.bank_reference)+"</small>"+(x.credited_amount_kobo?"<b>Credited "+money(x.credited_amount_kobo)+"</b>":"")+"</div>").join("");
      const ledgerRows=(fl.data||[]).map(x=>"<div class='apf-actions'><strong>"+money(x.amount_kobo)+"</strong><span>"+esc(x.description)+"</span><small>Balance "+money(x.balance_after_kobo)+" · "+new Date(x.created_at).toLocaleString()+"</small></div>").join("");
      walletHtml="<section class='apf-live-card apf-festival-wallet' id='apfFestivalWallet'><span class='tag'>Festival spending account</span><h3>Your Festival Wallet</h3><div class='apf-wallet-balance'><span>Available festival credits</span><strong>"+money(fw.data.balance_kobo)+"</strong></div><p class='apf-muted'>Wallet ID: <strong>"+esc(fw.data.wallet_number)+"</strong>. This is festival spending credit, not a bank deposit. How it works: 1) Transfer money to the official festival receiving account shown below. 2) Submit your transfer receipt and reference. 3) The organizer checks the receiving account and confirms the amount that actually arrived. 4) Only that verified amount is credited to your wallet. 5) Use your credits at participating vendor stalls or tip approved performers. Your guest wallet, the vendor or performer account, and the festival finance report each receive a matching in-app transaction record.</p><h4>Official receiving accounts</h4>"+(bankDetails||"<p class='apf-muted'>The organizer has not published a receiving account yet. Top-ups are not open.</p>")+"<h4>Submit a bank transfer receipt</h4><form id='apfWalletTopupForm' class='form-grid'><div class='field'><label>Payee account</label><select name='receiving_account_id' required "+(accountOptions?"":"disabled")+">"+accountOptions+"</select></div><div class='field'><label>Amount sent (NGN)</label><input name='amount' type='number' min='1' step='.01' required></div><div class='field'><label>Payer name</label><input name='payer_name' maxlength='160' required></div><div class='field'><label>Bank transaction reference</label><input name='bank_reference' maxlength='120' required></div><div class='field full'><label>Receipt (JPG, PNG, WEBP or PDF; max 10 MB)</label><input name='receipt' type='file' accept='image/jpeg,image/png,image/webp,application/pdf' required></div><div class='field full'><button class='btn' "+(accountOptions?"":"disabled")+">Submit for verification</button><p id='apfWalletTopupMessage' class='apf-message' aria-live='polite'></p></div></form><h4>Top-up history</h4>"+(topupRows||"<p class='apf-muted'>No top-ups submitted.</p>")+"<h4>Wallet activity</h4>"+(ledgerRows||"<p class='apf-muted'>No wallet activity yet.</p>")+"</section>";
    }else{
      walletHtml="<section class='apf-live-card'><h3>Festival Wallet</h3><p class='apf-muted'>The wallet database migration is awaiting installation. Your other guest account features remain available.</p></section>";
    }
    panel.insertAdjacentHTML("beforeend",walletHtml);
    if(fw.data){
      const [approvedVendors,approvedActs]=await Promise.all([
        client.from("vendors").select("id,business_name").eq("status","approved").order("business_name"),
        client.from("performer_applications").select("id,act_name").eq("status","approved").order("act_name")
      ]);
      const circulation=document.createElement("section");circulation.className="apf-live-card";circulation.id="apfWalletSpend";
      circulation.innerHTML=`<span class="tag">Spend your festival credits</span><h3>One wallet, many ways to enjoy the festival</h3>
      <p class="apf-muted">Your wallet is funded only after the finance team confirms your bank transfer. Once credited, you can pay participating food and drink stalls with a one-time QR code, or send a tip to an approved performer. Each completed payment is recorded against the guest and the recipient account.</p>
      <div class="apf-live-card"><h4>Pay a vendor at the stall</h4><p class="apf-muted">Agree the total with the vendor, choose the stall and amount, then show the QR code to the vendor to scan. The code expires after five minutes and can be used once.</p>
      <form id="apfWalletPayForm" class="form-grid"><div class="field"><label>Vendor stall</label><select name="vendor_id" required>${(approvedVendors.data||[]).map(v=>`<option value="${esc(v.id)}">${esc(v.business_name)}</option>`).join("")}</select></div><div class="field"><label>Amount (NGN)</label><input name="amount" type="number" min="1" step=".01" required></div><div class="field full"><button class="btn" ${approvedVendors.data?.length?"":"disabled"}>Create payment QR</button></div></form><div id="apfWalletPayQr" aria-live="polite"></div></div>
      <div class="apf-live-card"><h4>Tip a performer</h4><p class="apf-muted">Choose an approved act, enter your tip and confirm. The amount is deducted from your wallet and appears in the performer's festival balance and tip history.</p>
      <form id="apfArtistTipForm" class="form-grid"><div class="field"><label>Performer / act</label><select name="performer_id" required>${(approvedActs.data||[]).map(a=>`<option value="${esc(a.id)}">${esc(a.act_name)}</option>`).join("")}</select></div><div class="field"><label>Tip amount (NGN)</label><input name="amount" type="number" min="1" step=".01" required></div><div class="field full"><label>Message (optional)</label><input name="message" maxlength="300" placeholder="Thank you for the performance"></div><div class="field full"><button class="btn" ${approvedActs.data?.length?"":"disabled"}>Send performer tip</button><p id="apfArtistTipMessage" class="apf-message"></p></div></form></div>`;
      panel.append(circulation);
      $("apfWalletPayForm")?.addEventListener("submit",async e=>{
        e.preventDefault();const form=e.currentTarget,fd=new FormData(form),amount=Math.round(Number(fd.get("amount"))*100),button=form.querySelector("button"),target=$("apfWalletPayQr");
        if(!Number.isSafeInteger(amount)||amount<100){message(target,"Enter a valid payment amount.",true);return;}
        button.disabled=true;
        const {data,error}=await client.rpc("create_festival_wallet_payment",{p_vendor_id:String(fd.get("vendor_id")),p_amount_kobo:amount});
        if(error){message(target,error.message,true);button.disabled=false;return;}
        target.innerHTML='<p class="apf-message">Payment QR ready. Ask the selected vendor to scan it within five minutes.</p><div id="apfWalletPaymentQrCode" class="apf-ticket-qr"></div><p class="apf-muted">One-time payment token. Do not share it with anyone except the stall you selected.</p>';
        if(window.QRCode)new QRCode($("apfWalletPaymentQrCode"),{text:data,width:190,height:190});else $("apfWalletPaymentQrCode").textContent=data;
        button.disabled=false;
      });
      $("apfArtistTipForm")?.addEventListener("submit",async e=>{
        e.preventDefault();const form=e.currentTarget,fd=new FormData(form),amount=Math.round(Number(fd.get("amount"))*100),button=form.querySelector("button");
        if(!Number.isSafeInteger(amount)||amount<100){message($("apfArtistTipMessage"),"Enter a valid tip amount.",true);return;}
        button.disabled=true;const {data,error}=await client.rpc("tip_festival_performer",{p_performer_application_id:String(fd.get("performer_id")),p_amount_kobo:amount,p_message:String(fd.get("message")||"").trim()||null});
        message($("apfArtistTipMessage"),error?.message||("Tip sent successfully. Reference: "+data),!!error);
        if(!error){form.reset();window.openPortal("guest");}else button.disabled=false;
      });
    }
    $("apfWalletTopupForm")?.addEventListener("submit",async e=>{
      e.preventDefault();const form=e.currentTarget,fd=new FormData(form),file=fd.get("receipt"),btn=form.querySelector("button");
      if(!file||!file.size){message($("apfWalletTopupMessage"),"Choose your bank receipt.",true);return;}
      if(file.size>10485760||!["image/jpeg","image/png","image/webp","application/pdf"].includes(file.type)){message($("apfWalletTopupMessage"),"Use JPG, PNG, WEBP or PDF up to 10 MB.",true);return;}
      const amount=Math.round(Number(fd.get("amount"))*100);if(!Number.isSafeInteger(amount)||amount<100){message($("apfWalletTopupMessage"),"Enter a valid amount.",true);return;}
      btn.disabled=true;
      try{
        const ext=file.type==="application/pdf"?"pdf":file.type.split("/")[1].replace("jpeg","jpg"),path=currentUser.id+"/"+crypto.randomUUID()+"."+ext;
        const uploaded=await client.storage.from("festival-wallet-receipts").upload(path,file,{contentType:file.type,upsert:false});if(uploaded.error)throw uploaded.error;
        const saved=await client.from("festival_wallet_topups").insert({user_id:currentUser.id,wallet_number:fw.data.wallet_number,receiving_account_id:String(fd.get("receiving_account_id")),requested_amount_kobo:amount,payer_name:String(fd.get("payer_name")).trim(),bank_reference:String(fd.get("bank_reference")).trim(),receipt_path:path,status:"pending"});
        if(saved.error)throw saved.error;
        message($("apfWalletTopupMessage"),"Receipt submitted. Credits will be added after finance verification.");form.reset();window.openPortal("guest");
      }catch(err){message($("apfWalletTopupMessage"),err.message||"Receipt submission failed.",true);btn.disabled=false;}
    });
    panel.innerHTML+='<div class="apf-live-card"><h3>Your festival tickets</h3><div id="apfGuestTickets">'+(list.length?list.map(t=>`<div class="apf-live-card"><strong>${esc(t.ticket_number)}</strong> · ${esc(t.status)} <button class="apf-actions" data-qr-ticket="${t.id}">Show QR</button><div id="qr-${t.id}"></div></div>`).join(""):"<p class='apf-muted'>No paid tickets yet. Your tickets appear here after payment confirmation.</p>")+'</div></div>';
    panel.querySelectorAll("[data-qr-ticket]").forEach(btn=>btn.addEventListener("click",async()=>{
      const {data,error}=await client.functions.invoke("ticket-qr",{body:{ticket_id:btn.dataset.qrTicket}});
      if(error||!data?.qr_payload){alert(error?.message||data?.error||"Could not create ticket QR");return;}
      const target=$("qr-"+btn.dataset.qrTicket);target.innerHTML='<div class="apf-ticket-qr"></div><p class="apf-muted">'+esc(data.ticket_number)+'</p>';
      if(window.QRCode)new QRCode(target.querySelector(".apf-ticket-qr"),{text:data.qr_payload,width:160,height:160});
      else target.querySelector(".apf-ticket-qr").textContent=data.qr_payload;
    }));
    const orderRows=(shopOrders||[]).map(order=>{
      const items=(order.items||[]).map(item=>'<li>'+esc(item.quantity)+' × '+esc(item.product?.name||"Festival menu item")+' · '+money(item.line_total_kobo)+'</li>').join("");
      return '<article class="apf-live-card apf-order-row"><div class="apf-actions"><strong>'+esc(order.vendor?.business_name||"Festival vendor")+'</strong><span class="tag">'+esc(order.status)+'</span><strong>'+money(order.total_kobo)+'</strong></div><p class="apf-muted">Order #'+esc(String(order.id).slice(0,8).toUpperCase())+' · '+new Date(order.created_at).toLocaleString()+'</p>'+(items?'<ul class="apf-order-items">'+items+'</ul>':'<p class="apf-muted">Order items are being prepared.</p>')+'<p><strong>Fulfilment:</strong> '+esc((order.fulfillment_status||"awaiting_fulfillment").replaceAll("_"," "))+'</p><p class="apf-muted">'+esc(order.delivery_notes||"The vendor has not posted an update yet.")+'</p></article>';
    }).join("");
    panel.insertAdjacentHTML("beforeend",'<div class="apf-live-card"><h3>Your marketplace orders</h3>'+(orderRows||"<p class='apf-muted'>No marketplace purchases yet.</p>")+'</div>');
    const [wallet,plans,reviewable]=await Promise.all([
      client.from("loyalty_wallets").select("points_balance").eq("user_id",currentUser.id).maybeSingle(),
      client.from("event_plans").select("id,title,event_type,event_date,venue,guest_count,budget_min_kobo,budget_max_kobo,status,created_at").eq("user_id",currentUser.id).order("created_at",{ascending:false}).limit(20),
      client.from("vendor_orders").select("id,vendor_id,total_kobo,created_at").eq("customer_user_id",currentUser.id).eq("status","paid").eq("fulfillment_status","completed").order("created_at",{ascending:false}).limit(20)
    ]);
    const planRows=plans.data||[];
    const planIds=planRows.map(p=>p.id);
    const [quotes,tasks,reviews]=await Promise.all([
      planIds.length?client.from("event_vendor_quotes").select("id,plan_id,amount_kobo,inclusions,status,expires_at,vendor:vendors(business_name)").in("plan_id",planIds):Promise.resolve({data:[]}),
      planIds.length?client.from("event_plan_tasks").select("id,plan_id,title,due_date,is_complete").in("plan_id",planIds).order("created_at"):Promise.resolve({data:[]}),
      (reviewable.data||[]).length?client.from("vendor_reviews").select("vendor_order_id").in("vendor_order_id",reviewable.data.map(o=>o.id)):Promise.resolve({data:[]})
    ]);
    const reviewed=new Set((reviews.data||[]).map(x=>x.vendor_order_id));
    panel.insertAdjacentHTML("beforeend",`
      <section class="apf-live-card" id="apfLoyaltyWallet"><span class="tag">Festival rewards</span><h3>Your Food Passport & rewards</h3><div class="apf-kpi"><strong>${Number(wallet.data?.points_balance||0).toLocaleString()}</strong><span>Available points</span></div><p class="apf-muted">Earn 1 reward point for every ₦1,000 in verified ticket and marketplace purchases. Points are credited only after server-confirmed payment.</p></section>
      <section class="apf-live-card" id="apfEventPlanner"><span class="tag">Event Command Centre</span><h3>Plan your celebration</h3><p class="apf-muted">Tell us what you are planning. Approved vendors can respond with itemised quotes, and you can track the plan and tasks here.</p>
      <form id="apfEventPlanForm" class="form-grid">
        <div class="field"><label>Event name</label><input name="title" required minlength="3" maxlength="140" placeholder="My celebration"></div>
        <div class="field"><label>Event type</label><select name="event_type"><option>Wedding</option><option>Birthday</option><option>Corporate event</option><option>Family celebration</option><option>Festival / community event</option><option>Other</option></select></div>
        <div class="field"><label>Event date</label><input name="event_date" type="date" min="${new Date().toISOString().slice(0,10)}"></div>
        <div class="field"><label>Venue / location</label><input name="venue" placeholder="Area, city or venue"></div>
        <div class="field"><label>Expected guests</label><input name="guest_count" type="number" min="1" max="10000" value="50" required></div>
        <div class="field"><label>Minimum budget (NGN)</label><input name="budget_min" type="number" min="0"></div>
        <div class="field"><label>Maximum budget (NGN)</label><input name="budget_max" type="number" min="0"></div>
        <div class="field full"><label>What do you need?</label><textarea name="notes" maxlength="3000" placeholder="Food, drinks, catering, décor, music, equipment, delivery, special requirements…"></textarea></div>
        <div class="field full"><button class="btn">Create my event plan</button><p id="apfEventPlanMessage" class="apf-message" aria-live="polite"></p></div>
      </form>
      <div id="apfMyPlans">${planRows.map(p=>{
        const qs=(quotes.data||[]).filter(q=>q.plan_id===p.id);
        const ts=(tasks.data||[]).filter(t=>t.plan_id===p.id);
        return `<article class="apf-live-card" data-plan-id="${p.id}"><span class="tag">${esc(p.status)}</span><h3>${esc(p.title)}</h3><p class="apf-muted">${esc(p.event_type)} · ${esc(p.event_date||"Date to be confirmed")} · ${esc(p.guest_count)} guests · ${esc(p.venue||"Venue to be confirmed")}</p><p>${esc(p.budget_min_kobo==null?"":money(p.budget_min_kobo)+" – ")}${esc(p.budget_max_kobo==null?"Budget not set":money(p.budget_max_kobo))}</p><p>${esc(p.status==="submitted"?"Waiting for vendor responses":p.status==="planning"?"Planning in progress":p.status)}</p><h4>Vendor quotations</h4>${qs.map(q=>`<div class="apf-actions"><strong>${esc(q.vendor?.business_name||"Festival vendor")}</strong><span>${money(q.amount_kobo)}</span><span>${esc(q.status)}</span><p>${esc(q.inclusions)}</p>${q.status==="quoted"?`<button data-accept-quote="${q.id}">Accept quotation</button>`:""}</div>`).join("")||"<p class='apf-muted'>No quotations received yet.</p>"}<h4>Planning checklist</h4><div>${ts.map(t=>`<label class="apf-actions"><input type="checkbox" data-task-toggle="${t.id}" ${t.is_complete?"checked":""} style="width:auto"><span>${esc(t.title)}</span></label>`).join("")||"<p class='apf-muted'>Add tasks to keep your plan on track.</p>"}</div><form class="form-grid" data-task-form="${p.id}"><div class="field"><label>Add a task</label><input name="title" required maxlength="180" placeholder="Confirm catering menu"></div><div class="field"><label>Due date</label><input name="due_date" type="date"></div><div class="field full"><button class="btn outline">Add task</button></div></form></article>`;
      }).join("")||"<p class='apf-muted'>Your event plans will appear here after you create one.</p>"}</div></section>
      <section class="apf-live-card" id="apfReviewOrders"><h3>Review completed vendor orders</h3>${(reviewable.data||[]).filter(o=>!reviewed.has(o.id)).map(o=>`<form class="form-grid" data-review-order="${o.id}" data-review-vendor="${o.vendor_id}"><div class="field"><label>Rating</label><select name="rating"><option value="5">★★★★★ Excellent</option><option value="4">★★★★ Very good</option><option value="3">★★★ Good</option><option value="2">★★ Needs improvement</option><option value="1">★ Poor</option></select></div><div class="field"><label>Your experience</label><input name="review_text" maxlength="1200" placeholder="Share a helpful review"></div><div class="field full"><button class="btn outline">Submit review</button></div></form>`).join("")||"<p class='apf-muted'>No completed orders awaiting a review.</p>"}</section>
    `);
    const [referralCode,claimedReferral,ledger]=await Promise.all([
      client.from("referral_codes").select("code").eq("user_id",currentUser.id).maybeSingle(),
      client.from("referral_uses").select("status").eq("referred_user_id",currentUser.id).maybeSingle(),
      client.from("loyalty_transactions").select("points_delta,reason,created_at").eq("user_id",currentUser.id).order("created_at",{ascending:false}).limit(8)
    ]);
    const referralBox=document.createElement("section");
    referralBox.className="apf-live-card";
    referralBox.innerHTML="<h3>Invite friends and earn rewards</h3><p class='apf-muted'>Your referral code: <strong>"+esc(referralCode.data?.code||"Preparing…")+"</strong></p><p class='apf-muted'>When a friend registers with your code and completes a qualifying first purchase, both accounts receive 100 bonus points.</p>"+(ledger.data||[]).map(x=>"<div class='apf-actions'><strong>"+esc(x.points_delta)+" points</strong><span>"+esc(x.reason)+"</span></div>").join("")+"<form id='apfClaimReferralForm' class='form-grid'><div class='field'><label>Apply a friend's code</label><input name='code' placeholder='APF-XXXXXXXX' maxlength='12' "+(claimedReferral.data?"disabled":"")+" required></div><div class='field'><label>&nbsp;</label><button class='btn outline' "+(claimedReferral.data?"disabled":"")+">Apply code</button></div><p id='apfReferralMessage' class='apf-message'></p></form>";
    $("apfEventPlanner")?.after(referralBox);
    const [stamps,rewards,redemptions,notifications,payments]=await Promise.all([
      client.from("food_passport_stamps").select("id,event_id,stamp_name,created_at").eq("user_id",currentUser.id).order("created_at",{ascending:false}),
      client.from("loyalty_rewards").select("id,name,description,points_cost").eq("is_active",true).order("points_cost"),
      client.from("loyalty_redemptions").select("id,points_cost,status,reward:loyalty_rewards(name)").eq("user_id",currentUser.id).order("created_at",{ascending:false}),
      client.from("festival_notifications").select("id,title,body,read_at,created_at").eq("user_id",currentUser.id).order("created_at",{ascending:false}).limit(15),
      client.from("payments").select("id,amount_kobo,currency,status,provider,created_at").eq("user_id",currentUser.id).order("created_at",{ascending:false}).limit(15)
    ]);
    const passport=document.createElement("section");passport.className="apf-live-card";
    passport.innerHTML="<h3>Your Digital Food Passport</h3><p class='apf-muted'>Collect your entry stamp and one stamp from each participating vendor.</p><strong>"+(stamps.data||[]).length+" stamps collected</strong>"+(stamps.data||[]).map(x=>"<div class='apf-actions'>"+esc(x.stamp_name)+" · "+new Date(x.created_at).toLocaleDateString()+"</div>").join("")+"<div>"+[...new Set(list.map(t=>t.event_id))].map(id=>"<button type='button' data-passport-event='"+id+"'>Show vendor stamp QR</button><div id='passport-"+id+"'></div>").join("")+"</div>";
    $("apfLoyaltyWallet")?.after(passport);
    passport.querySelectorAll("[data-passport-event]").forEach(b=>b.onclick=async()=>{const {data,error}=await client.functions.invoke("food-passport-qr",{body:{event_id:b.dataset.passportEvent}});if(error||!data?.passport_token){alert(error?.message||data?.error||"Could not create QR");return;}const el=$("passport-"+b.dataset.passportEvent);el.innerHTML="<div class='apf-ticket-qr'></div><small>QR expires in five minutes.</small>";if(window.QRCode)new QRCode(el.querySelector("div"),{text:data.passport_token,width:180,height:180});});
    const rewardBox=document.createElement("section");rewardBox.className="apf-live-card";
    rewardBox.innerHTML="<h3>Redeem reward points</h3>"+(rewards.data||[]).map(r=>"<div class='apf-actions'><strong>"+esc(r.name)+" · "+Number(r.points_cost).toLocaleString()+" points</strong><span>"+esc(r.description||"")+"</span><button data-reward='"+r.id+"'>Redeem</button></div>").join("")+"<h4>My redemptions</h4>"+(redemptions.data||[]).map(r=>"<div class='apf-actions'>"+esc(r.reward?.name||"Reward")+" · "+esc(r.status)+"</div>").join("");
    passport.after(rewardBox);
    rewardBox.querySelectorAll("[data-reward]").forEach(b=>b.onclick=async()=>{if(!confirm("Redeem this reward?"))return;const {error}=await client.rpc("redeem_festival_reward",{p_reward_id:b.dataset.reward});if(error)alert(error.message);else{/* email dispatch intentionally not triggered by in-app guest actions during development hold */window.openPortal("guest");}});
    const paymentBox=document.createElement("section");paymentBox.className="apf-live-card";
    paymentBox.innerHTML="<h3>Payments and refunds</h3>"+(payments.data||[]).map(p=>"<div class='apf-live-card'><strong>"+money(p.amount_kobo)+" "+esc(p.currency)+" · "+esc(p.status)+"</strong>"+(p.status==="succeeded"?"<form data-refund='"+p.id+"'><label>Refund amount (NGN)<input name='amount' type='number' min='1' step='.01' max='"+(p.amount_kobo/100)+"' required></label><label>Reason<textarea name='reason' minlength='8' maxlength='1500' required></textarea></label><button class='btn outline'>Request refund</button></form>":"")+"</div>").join("")||"<p class='apf-muted'>No payment records yet.</p>";
    rewardBox.after(paymentBox);
    paymentBox.querySelectorAll("[data-refund]").forEach(form=>form.onsubmit=async e=>{e.preventDefault();const fd=new FormData(form);const {error}=await client.rpc("request_festival_refund",{p_payment_id:form.dataset.refund,p_amount_kobo:Math.round(Number(fd.get("amount"))*100),p_reason:String(fd.get("reason")).trim()});if(error)alert(error.message);else{/* email dispatch intentionally not triggered by in-app guest actions during development hold */alert("Refund request submitted.");window.openPortal("guest");}});
    const noticeBox=document.createElement("section");noticeBox.className="apf-live-card";
    noticeBox.innerHTML="<h3>Notifications</h3>"+(notifications.data||[]).map(n=>"<div class='apf-actions'><span><strong>"+esc(n.title)+"</strong><br>"+esc(n.body)+"</span>"+(!n.read_at?"<button data-notice='"+n.id+"'>Mark read</button>":"")+"</div>").join("")||"<p class='apf-muted'>No notifications yet.</p>";
    paymentBox.after(noticeBox);
    noticeBox.querySelectorAll("[data-notice]").forEach(b=>b.onclick=async()=>{const {error}=await client.from("festival_notifications").update({read_at:new Date().toISOString()}).eq("id",b.dataset.notice);if(error)alert(error.message);else window.openPortal("guest");});

    $("apfClaimReferralForm")?.addEventListener("submit",async e=>{
      e.preventDefault();const form=e.currentTarget,button=form.querySelector("button");button.disabled=true;
      const code=String(new FormData(form).get("code")||"").trim().toUpperCase();
      const {error}=await client.rpc("claim_festival_referral_code",{p_code:code});
      if(error){message($("apfReferralMessage"),error.message,true);button.disabled=false;}
      else{message($("apfReferralMessage"),"Referral code applied. Bonus points are credited after your first qualifying purchase.");window.openPortal("guest");}
    });
    $("apfEventPlanForm")?.addEventListener("submit",async e=>{
      e.preventDefault();const form=e.currentTarget,fd=new FormData(form);const min=fd.get("budget_min"),max=fd.get("budget_max");
      if(min&&max&&Number(max)<Number(min)){message($("apfEventPlanMessage"),"Maximum budget must be at least the minimum budget.",true);return;}
      const {data,error}=await client.from("event_plans").insert({user_id:currentUser.id,title:String(fd.get("title")).trim(),event_type:fd.get("event_type"),event_date:fd.get("event_date")||null,venue:String(fd.get("venue")||"").trim()||null,guest_count:Number(fd.get("guest_count")),budget_min_kobo:min?Math.round(Number(min)*100):null,budget_max_kobo:max?Math.round(Number(max)*100):null,notes:String(fd.get("notes")||"").trim()||null,status:"submitted"}).select("id").single();
      if(error){message($("apfEventPlanMessage"),error.message,true);return;}message($("apfEventPlanMessage"),"Event plan submitted. Approved vendors can now prepare quotations.");form.reset();window.openPortal("guest");
    });
    panel.querySelectorAll("[data-accept-quote]").forEach(btn=>btn.addEventListener("click",async()=>{btn.disabled=true;const {error}=await client.rpc("accept_event_vendor_quote",{p_quote_id:btn.dataset.acceptQuote});if(error){alert(error.message);btn.disabled=false;}else window.openPortal("guest");}));
    panel.querySelectorAll("[data-task-form]").forEach(form=>form.addEventListener("submit",async e=>{e.preventDefault();const fd=new FormData(form);const {error}=await client.from("event_plan_tasks").insert({plan_id:form.dataset.taskForm,title:String(fd.get("title")).trim(),due_date:fd.get("due_date")||null});if(error)alert(error.message);else window.openPortal("guest");}));
    panel.querySelectorAll("[data-task-toggle]").forEach(input=>input.addEventListener("change",async()=>{const {error}=await client.from("event_plan_tasks").update({is_complete:input.checked}).eq("id",input.dataset.taskToggle);if(error){alert(error.message);input.checked=!input.checked;}}));
    panel.querySelectorAll("[data-review-order]").forEach(form=>form.addEventListener("submit",async e=>{e.preventDefault();const fd=new FormData(form);const {error}=await client.from("vendor_reviews").insert({vendor_order_id:form.dataset.reviewOrder,vendor_id:form.dataset.reviewVendor,user_id:currentUser.id,rating:Number(fd.get("rating")),review_text:String(fd.get("review_text")||"").trim()||null});if(error)alert(error.message);else{form.innerHTML="<p class='apf-muted'>Review submitted for moderation. Thank you.</p>";}}));

  }

  async function organizerPortal(){
    if(!currentUser){openAuth("signin");return;}
    const {data:teamAccess}=await client.from("festival_team_members").select("team_role,permissions,status").eq("user_id",currentUser.id).eq("status","active").maybeSingle();
    const legacyOrganizer=currentProfile?.role==="organizer";
    if(!legacyOrganizer&&!teamAccess){alert("This portal is reserved for approved festival team members.");return;}
    const staffPermissions=legacyOrganizer?["*"]:(teamAccess?.permissions||[]);
    const canManageTeam=legacyOrganizer||teamAccess?.team_role==="owner"||teamAccess?.team_role==="administrator";
    const panel=$("portalContent");
    const [interest,vendors,paid,tickets,performers]=await Promise.all([
      client.from("guest_interests").select("id",{count:"exact",head:true}),
      client.from("vendors").select("id,business_name,category,status",{count:"exact"}),
      client.from("orders").select("id",{count:"exact",head:true}).eq("status","paid"),
      client.from("tickets").select("id",{count:"exact",head:true}),
      client.from("performer_applications").select("id,act_name,contact_email,status")
    ]);
    panel.innerHTML=`<div class="apf-admin-grid"><div class="apf-kpi"><strong>${interest.count??0}</strong><span>Guest interests</span></div><div class="apf-kpi"><strong>${vendors.count??0}</strong><span>Vendor applications</span></div><div class="apf-kpi"><strong>${paid.count??0}</strong><span>Paid ticket orders</span></div><div class="apf-kpi"><strong>${tickets.count??0}</strong><span>Tickets issued</span></div></div>
    <div class="apf-live-card"><h3>Publish an event</h3><form id="apfEventForm" class="form-grid"><div class="field"><label>Event name</label><input name="name" required></div><div class="field"><label>Event slug</label><input name="slug" placeholder="amala-palmwine-festival"></div><div class="field"><label>Venue</label><input name="venue_name"></div><div class="field"><label>Address</label><input name="venue_address"></div><div class="field"><label>Starts</label><input name="starts_at" type="datetime-local"></div><div class="field"><label>Ends</label><input name="ends_at" type="datetime-local"></div><div class="field"><label>Capacity</label><input name="capacity" type="number" min="0"></div><div class="field"><label>Status</label><select name="status"><option value="draft">Draft</option><option value="published">Publish online</option></select></div><div class="field full"><label>Description</label><textarea name="description"></textarea></div><div class="field full"><button class="btn">Save event</button><p id="apfEventMessage" class="apf-message"></p></div></form></div>
    <div class="apf-live-card"><h3>Create ticket category</h3><form id="apfTicketTypeForm" class="form-grid"><div class="field"><label>Event</label><select name="event_id" id="apfEventSelect" required></select></div><div class="field"><label>Ticket name</label><input name="name" required placeholder="General admission"></div><div class="field"><label>Price (NGN)</label><input name="price" type="number" min="0" required></div><div class="field"><label>Quantity</label><input name="quantity" type="number" min="1" required></div><div class="field full"><label>Description</label><input name="description"></div><div class="field full"><label><input type="checkbox" name="active" style="width:auto"> Make ticket available immediately</label><button class="btn">Create ticket type</button><p id="apfTicketMessage" class="apf-message"></p></div></form></div>
    <div class="apf-live-card"><h3>Vendor participation packages</h3><form id="apfVendorPackageForm" class="form-grid"><div class="field"><label>Package name</label><input name="name" required placeholder="Food vendor booth"></div><div class="field"><label>Fee (NGN)</label><input name="fee" type="number" min="0" required></div><div class="field"><label>Advance payment discount (%)</label><input name="discount" type="number" min="0" max="100" value="10" required></div><div class="field"><label>Early payment deadline</label><input name="deadline" type="datetime-local"></div><div class="field"><label>Available spaces (optional)</label><input name="limit" type="number" min="1"></div><div class="field full"><label>Description</label><textarea name="description"></textarea></div><div class="field full"><label><input type="checkbox" name="active" style="width:auto"> Publish package for vendor applications</label><button class="btn">Save vendor package</button><p id="apfVendorPackageMessage" class="apf-message"></p></div></form></div>
    <div class="apf-live-card"><h3>Activate 10% interest offer</h3><form id="apfPromoForm" class="form-grid"><div class="field"><label>Event</label><select name="event_id" id="apfPromoEvent" required></select></div><div class="field"><label>Promotion code</label><input name="code" value="INTEREST10" required></div><div class="field"><label>Discount (%)</label><input name="percent" type="number" min="1" max="100" value="10" required></div><div class="field"><label>Maximum redemptions</label><input name="max_redemptions" type="number" min="1"></div><div class="field full"><label><input type="checkbox" name="active" style="width:auto"> Activate offer</label><button class="btn">Save promotion</button><p id="apfPromoMessage" class="apf-message"></p></div></form></div>
    <div class="apf-live-card"><h3>Stage programme</h3><form id="apfProgrammeForm" class="form-grid"><div class="field"><label>Event</label><select name="event_id" id="apfProgrammeEvent" required></select></div><div class="field"><label>Session title</label><input name="title" required></div><div class="field"><label>Stage</label><input name="stage_name" placeholder="Main stage"></div><div class="field"><label>Category</label><select name="category"><option value="performance">Performance</option><option value="cuisine">Cuisine showcase</option><option value="talk">Culture talk</option><option value="market">Market activity</option></select></div><div class="field"><label>Start</label><input name="starts_at" type="datetime-local"></div><div class="field"><label>End</label><input name="ends_at" type="datetime-local"></div><div class="field full"><label>Description</label><textarea name="description"></textarea></div><div class="field full"><label><input type="checkbox" name="published" style="width:auto"> Publish programme item</label><button class="btn">Save programme item</button><p id="apfProgrammeMessage" class="apf-message"></p></div></form></div>
    <div class="apf-live-card"><h3>Vendor review moderation</h3><div id="apfReviewQueue">Loading…</div></div><div class="apf-live-card"><h3>Vendor approvals</h3><div id="apfVendorQueue">Loading…</div></div>
    <div class="apf-live-card"><h3>Marketing media moderation</h3><div id="apfMediaQueue">Loading…</div></div>
    <div class="apf-live-card"><h3>Performer applications</h3><div id="apfPerformerQueue">Loading…</div></div>
    <div class="apf-live-card"><h3>Entry scanner</h3><label>Scan QR token or paste ticket QR payload</label><input id="apfScanToken" placeholder="ticket-id.signature"><div class="apf-actions"><button class="btn" id="apfScanButton">Verify and check in</button><button class="btn outline" id="apfStartCamera">Start camera scanner</button></div><div id="apfQrReader" style="max-width:420px;margin-top:12px"></div><p id="apfScanResult" class="apf-message"></p></div>`;
    panel.insertAdjacentHTML("afterbegin",`
      <div class="apf-live-card" id="apfTeamManagement">
        <h3>Festival team & access</h3>
        <p class="apf-muted">Invite staff by email, assign a role and only the permissions they need. Invitation links expire after seven days. Share each link privately with its intended recipient.</p>
        ${canManageTeam?`<form id="apfTeamInviteForm" class="form-grid">
          <div class="field"><label>Team member email</label><input name="email" type="email" required placeholder="staff@example.com"></div>
          <div class="field"><label>Display name</label><input name="display_name" placeholder="Full name"></div>
          <div class="field"><label>Team role</label><select name="team_role" required><option value="vendor_manager">Vendor manager</option><option value="finance_officer">Finance officer</option><option value="marketing_officer">Marketing officer</option><option value="programme_manager">Programme manager</option><option value="checkin_staff">Check-in staff</option><option value="auditor">Read-only auditor</option><option value="administrator">Administrator — full access</option></select></div>
          <div class="field full"><label>Permissions (administrator has all permissions)</label>
            <div class="apf-permission-grid">
              <label><input type="checkbox" name="permissions" value="vendors.review"> Review / approve vendors</label>
              <label><input type="checkbox" name="permissions" value="vendors.manage"> Vendor packages</label>
              <label><input type="checkbox" name="permissions" value="promotions.manage"> Central promotions</label>
              <label><input type="checkbox" name="permissions" value="finance.read"> Read finance & orders</label><label><input type="checkbox" name="permissions" value="finance.refund"> Verify wallet receipts & finance refunds</label>
              <label><input type="checkbox" name="permissions" value="events.manage"> Event settings</label>
              <label><input type="checkbox" name="permissions" value="programme.manage"> Programme & performers</label>
              <label><input type="checkbox" name="permissions" value="content.manage"> Content & media moderation</label>
              <label><input type="checkbox" name="permissions" value="marketing.manage"> Marketing reviews</label>
              <label><input type="checkbox" name="permissions" value="tickets.checkin"> Ticket check-in</label>
              <label><input type="checkbox" name="permissions" value="audit.read"> Read audit history</label>
            </div>
          </div>
          <div class="field full"><button class="btn">Create secure invitation</button><p id="apfTeamInviteMessage" class="apf-message" aria-live="polite"></p></div>
        </form>`:"<p class='apf-muted'>Your team role does not include permission to invite or manage staff.</p>"}
        <div id="apfTeamInviteLink" class="apf-message" aria-live="polite"></div>
        <h4>Current team</h4><div id="apfTeamMembers">Loading team members…</div>
        <h4>Pending invitations</h4><div id="apfTeamInvites">Loading invitations…</div>
      </div>
      <div class="apf-live-card" id="apfCentralPromotions">
        <h3>Festival-wide discounts & promotions</h3>
        <p class="apf-muted">Create centrally managed codes for the whole festival, a vendor category, one approved vendor or a specific product. Choose dates, limits and eligible order types. Discounts are not applied until the payment flow validates them server-side.</p>
        ${(legacyOrganizer||canManageTeam||staffPermissions.includes("promotions.manage"))?`<form id="apfCentralPromoForm" class="form-grid">
          <div class="field"><label>Promotion name</label><input name="name" required placeholder="Festival guest offer"></div>
          <div class="field"><label>Promo code</label><input name="code" required maxlength="32" pattern="[A-Za-z0-9_-]+" placeholder="CULTURE10"></div>
          <div class="field"><label>Scope</label><select name="scope"><option value="festival">Festival-wide</option><option value="category">Vendor category</option><option value="vendor">One vendor</option><option value="product">One product</option></select></div>
          <div class="field"><label>Discount type</label><select name="discount_type"><option value="percent">Percentage (%)</option><option value="fixed">Fixed amount (NGN)</option></select></div>
          <div class="field"><label>Discount value</label><input name="discount_value" type="number" min="0.01" step="0.01" required></div>
          <div class="field"><label>Applies to</label><select name="applies_to"><option value="vendor_orders">Food & vendor orders</option><option value="tickets">Tickets</option><option value="both">Both tickets and vendor orders</option></select></div>
          <div class="field"><label>Vendor category (if category scope)</label><input name="category" placeholder="Food, Drinks, Fashion…"></div>
          <div class="field"><label>Approved vendor ID (if vendor scope)</label><input name="vendor_id" placeholder="Select an approved vendor ID"></div>
          <div class="field"><label>Product ID (if product scope)</label><input name="product_id" placeholder="Product UUID"></div>
          <div class="field"><label>Minimum order (NGN)</label><input name="min_order" type="number" min="0" value="0"></div>
          <div class="field"><label>Maximum discount (NGN, optional)</label><input name="max_discount" type="number" min="0"></div>
          <div class="field"><label>Maximum redemptions</label><input name="max_redemptions" type="number" min="1"></div>
          <div class="field"><label>Starts</label><input name="starts_at" type="datetime-local"></div>
          <div class="field"><label>Ends</label><input name="ends_at" type="datetime-local"></div>
          <div class="field full"><label>Description</label><textarea name="description" maxlength="500"></textarea></div>
          <div class="field full"><label><input type="checkbox" name="active" style="width:auto"> Activate this promotion</label><button class="btn">Save central promotion</button><p id="apfCentralPromoMessage" class="apf-message" aria-live="polite"></p></div>
        </form>`:"<p class='apf-muted'>Your team role does not include promotion management.</p>"}
        <h4>Current central promotions</h4><div id="apfCentralPromoList">Loading promotions…</div>
      </div>`);
    const teamInviteForm=$("apfTeamInviteForm");
    if(teamInviteForm){
      teamInviteForm.addEventListener("submit",async e=>{
        e.preventDefault();const form=new FormData(teamInviteForm);const note=$("apfTeamInviteMessage");
        const role=String(form.get("team_role"));
        const permissions=form.getAll("permissions").map(String);
        const presets={vendor_manager:["vendors.review","vendors.manage"],finance_officer:["finance.read","finance.refund"],marketing_officer:["marketing.manage","content.manage","promotions.manage"],programme_manager:["programme.manage","events.manage"],checkin_staff:["tickets.checkin"],auditor:["audit.read","finance.read"]};
        const chosen=permissions.length?permissions:(presets[role]||[]);
        if(role==="administrator"&&chosen.length){message(note,"Administrator role already includes all permissions. Leave permission boxes unticked.",true);return;}
        const {data,error}=await client.rpc("create_festival_team_invite",{p_email:String(form.get("email")).trim(),p_display_name:String(form.get("display_name")||"").trim(),p_team_role:role,p_permissions:chosen});
        if(error){message(note,error.message,true);return;}
        const invite=data?.[0];if(!invite?.invite_token){message(note,"Invitation was created, but no invitation token was returned. Check the pending invitations list.",true);return;}
        const inviteUrl=location.origin+location.pathname+"?team_invite="+encodeURIComponent(invite.invite_token);
        $("apfTeamInviteLink").innerHTML="Invitation link created. Copy it and send it privately to "+esc(form.get("email"))+". <button type='button' id='apfCopyInvite'>Copy invitation link</button>";
        $("apfCopyInvite").addEventListener("click",async()=>{try{await navigator.clipboard.writeText(inviteUrl);message($("apfTeamInviteLink"),"Invitation link copied. Send it only to the invited email address.");}catch(_){window.prompt("Copy this private invitation link:",inviteUrl);}});
        message(note,"Invitation created. It expires in seven days. The app does not send email automatically yet.");
        teamInviteForm.reset();await loadTeamManagement();
      });
    }
    async function loadTeamManagement(){
      const members=await client.from("festival_team_members").select("user_id,email,display_name,team_role,permissions,status,joined_at").order("joined_at",{ascending:false});
      $("apfTeamMembers").innerHTML=(members.data||[]).map(m=>`<div class="apf-actions"><strong>${esc(m.display_name||m.email)}</strong><span>${esc(m.email)} · ${esc(m.team_role)} · ${esc(m.status)}</span>${canManageTeam&&m.team_role!=="owner"?`<button data-team-toggle="${m.user_id}" data-next-status="${m.status==="active"?"suspended":"active"}">${m.status==="active"?"Suspend":"Reactivate"}</button>${(legacyOrganizer||teamAccess?.team_role==="owner")&&m.team_role!=="administrator"?`<select data-team-role="${m.user_id}"><option value="vendor_manager" ${m.team_role==="vendor_manager"?"selected":""}>Vendor manager</option><option value="finance_officer" ${m.team_role==="finance_officer"?"selected":""}>Finance officer</option><option value="marketing_officer" ${m.team_role==="marketing_officer"?"selected":""}>Marketing officer</option><option value="programme_manager" ${m.team_role==="programme_manager"?"selected":""}>Programme manager</option><option value="checkin_staff" ${m.team_role==="checkin_staff"?"selected":""}>Check-in staff</option><option value="auditor" ${m.team_role==="auditor"?"selected":""}>Auditor</option></select><button data-team-role-save="${m.user_id}">Change role</button>`:""}`:""}</div>`).join("")||"<p class='apf-muted'>No staff have accepted invitations yet.</p>";
      const invites=await client.from("festival_team_invites").select("id,email,team_role,status,expires_at,created_at").order("created_at",{ascending:false}).limit(30);
      $("apfTeamInvites").innerHTML=(invites.data||[]).map(i=>`<div class="apf-actions"><strong>${esc(i.email)}</strong><span>${esc(i.team_role)} · ${esc(i.status)} · expires ${new Date(i.expires_at).toLocaleDateString()}</span>${canManageTeam&&i.status==="pending"?`<button data-invite-revoke="${i.id}">Revoke</button>`:""}</div>`).join("")||"<p class='apf-muted'>No invitations yet.</p>";
      $("apfTeamMembers").querySelectorAll("[data-team-role-save]").forEach(btn=>btn.addEventListener("click",async()=>{
        const id=btn.dataset.teamRoleSave,role=$("apfTeamMembers").querySelector('[data-team-role="'+id+'"]')?.value;
        const presets={vendor_manager:["vendors.review","vendors.manage"],finance_officer:["finance.read","finance.refund"],marketing_officer:["marketing.manage","content.manage","promotions.manage"],programme_manager:["programme.manage","events.manage"],checkin_staff:["tickets.checkin"],auditor:["audit.read","finance.read"]};
        const {error}=await client.rpc("update_festival_team_member",{p_user_id:id,p_status:"active",p_team_role:role,p_permissions:presets[role]||[]});
        if(error)alert(error.message);else{alert("Team role updated.");loadTeamManagement();}
      }));
      $("apfTeamMembers").querySelectorAll("[data-team-toggle]").forEach(btn=>btn.addEventListener("click",async()=>{const {error}=await client.rpc("update_festival_team_member",{p_user_id:btn.dataset.teamToggle,p_status:btn.dataset.nextStatus,p_team_role:null,p_permissions:null});if(error)alert(error.message);else loadTeamManagement();}));
      $("apfTeamInvites").querySelectorAll("[data-invite-revoke]").forEach(btn=>btn.addEventListener("click",async()=>{const {error}=await client.rpc("revoke_festival_team_invite",{p_invite_id:btn.dataset.inviteRevoke});if(error)alert(error.message);else loadTeamManagement();}));
    }
    async function loadCentralPromotions(){
      const {data,error}=await client.from("festival_promotions").select("id,code,name,scope,discount_type,discount_value,applies_to,is_active,starts_at,ends_at,redemption_count,max_redemptions").order("created_at",{ascending:false});
      $("apfCentralPromoList").innerHTML=error?`<p class="apf-muted">${esc(error.message)}</p>`:(data||[]).map(p=>`<div class="apf-actions"><strong>${esc(p.name)} · ${esc(p.code)}</strong><span>${esc(p.scope)} · ${p.discount_type==="percent"?esc(p.discount_value)+"%":money(Number(p.discount_value)*100)} · ${esc(p.applies_to)} · ${p.redemption_count}${p.max_redemptions?"/"+p.max_redemptions:""} used · ${p.is_active?"Active":"Draft"}</span></div>`).join("")||"<p class='apf-muted'>No central promotions have been created.</p>";
    }
    const centralPromoForm=$("apfCentralPromoForm");
    if(centralPromoForm)centralPromoForm.addEventListener("submit",async e=>{
      e.preventDefault();const f=new FormData(centralPromoForm);const scope=String(f.get("scope")),type=String(f.get("discount_type")),appliesTo=String(f.get("applies_to"));
      const value=Number(f.get("discount_value"));if(appliesTo!=="vendor_orders"&&scope!=="festival"){message($("apfCentralPromoMessage"),"Ticket or combined offers must be festival-wide. Vendor/category/product offers apply to vendor orders.",true);return;}
      if(scope==="category"&&!String(f.get("category")||"").trim()){message($("apfCentralPromoMessage"),"Enter the vendor category for this promotion.",true);return;}
      if(scope==="vendor"&&!String(f.get("vendor_id")||"").trim()){message($("apfCentralPromoMessage"),"Enter the approved vendor ID for this promotion.",true);return;}
      if(scope==="product"&&!String(f.get("product_id")||"").trim()){message($("apfCentralPromoMessage"),"Enter the product ID for this promotion.",true);return;}
      const payload={name:String(f.get("name")).trim(),code:String(f.get("code")).trim().toUpperCase(),scope,discount_type:type,discount_value:value,applies_to:appliesTo,category:String(f.get("category")||"").trim()||null,vendor_id:String(f.get("vendor_id")||"").trim()||null,product_id:String(f.get("product_id")||"").trim()||null,min_order_kobo:Math.round(Number(f.get("min_order")||0)*100),max_discount_kobo:f.get("max_discount")?Math.round(Number(f.get("max_discount"))*100):null,max_redemptions:f.get("max_redemptions")?Number(f.get("max_redemptions")):null,starts_at:f.get("starts_at")?new Date(f.get("starts_at")).toISOString():null,ends_at:f.get("ends_at")?new Date(f.get("ends_at")).toISOString():null,description:String(f.get("description")||"").trim()||null,is_active:f.get("active")==="on",created_by:currentUser.id};
      if(!Number.isFinite(value)||value<=0||(type==="percent"&&value>100)){message($("apfCentralPromoMessage"),"Enter a valid discount. Percentage discounts cannot exceed 100%.",true);return;}
      const {error}=await client.from("festival_promotions").insert(payload);
      message($("apfCentralPromoMessage"),error?.message||"Central promotion saved.",!!error);
      if(!error){centralPromoForm.reset();await loadCentralPromotions();}
    });
    const canReviewWallet=legacyOrganizer||staffPermissions.includes("finance.refund");
    panel.insertAdjacentHTML("beforeend","<section class='apf-live-card' id='apfWalletFinance'><h3>Festival wallet finance</h3><p class='apf-muted'>Configure the organizer's real receiving bank / virtual account, inspect uploaded receipts and verify the amount received. Approving a top-up adds festival credits to the guest wallet; it does not trigger a bank transfer.</p>"+(canReviewWallet?"<form id='apfWalletReceivingForm' class='form-grid'><div class='field'><label>Bank / provider</label><input name='bank_name' required maxlength='100'></div><div class='field'><label>Beneficiary account name</label><input name='account_name' required maxlength='160'></div><div class='field'><label>Beneficiary account number / virtual account</label><input name='account_number' required minlength='8' maxlength='20' inputmode='numeric'></div><div class='field'><label>Account type</label><select name='is_virtual_account'><option value='false'>Bank account</option><option value='true'>Bank-issued virtual account</option></select></div><div class='field full'><label>Transfer instructions</label><textarea name='instructions' maxlength='500' placeholder='Include transfer narration or reference instructions'></textarea></div><div class='field full'><label><input type='checkbox' name='is_active' style='width:auto'> Make this receiving account available to guests</label><button class='btn'>Save receiving account</button><p id='apfWalletAccountMessage' class='apf-message'></p></div></form>":"<p class='apf-muted'>Your team role can view wallet activity but cannot verify receipts or edit receiving accounts.</p>")+"<h4>Receiving accounts</h4><div id='apfWalletReceivingList'>Loading…</div><h4>Pending bank receipt verification</h4><div id='apfWalletReviewQueue'>Loading…</div></section>");
    async function loadWalletFinance(){
      const [accounts,requests,settlements,artistSettlements]=await Promise.all([
        client.from("festival_wallet_receiving_accounts").select("id,bank_name,account_name,account_number,is_virtual_account,is_active").order("created_at",{ascending:false}),
        client.from("festival_wallet_topups").select("id,user_id,wallet_number,receiving_account_id,requested_amount_kobo,payer_name,bank_reference,receipt_path,status,created_at").eq("status","pending").order("created_at",{ascending:true}).limit(100),
        client.from("festival_wallet_vendor_balances").select("vendor_id,balance_kobo,updated_at,vendor:vendors(business_name)").order("balance_kobo",{ascending:false}),
        client.from("festival_wallet_artist_balances").select("performer_application_id,balance_kobo,updated_at,performer:performer_applications(act_name)").order("balance_kobo",{ascending:false})
      ]);
      $("apfWalletReceivingList").innerHTML=accounts.error?"<p class='apf-muted'>"+esc(accounts.error.message)+"</p>":(accounts.data||[]).map(x=>"<div class='apf-actions'><strong>"+esc(x.bank_name)+" · "+esc(x.account_name)+"</strong><span>"+esc(x.account_number)+" · "+(x.is_virtual_account?"Virtual":"Bank")+" · "+(x.is_active?"Guest-visible":"Inactive")+"</span></div>").join("")||"<p class='apf-muted'>No receiving account configured.</p>";
      if(requests.error){$("apfWalletReviewQueue").textContent=requests.error.message;return;}
      const rows=[];
      for(const x of requests.data||[]){
        const signed=await client.storage.from("festival-wallet-receipts").createSignedUrl(x.receipt_path,300);
        const receiptUrl=signed.data?.signedUrl||"";
        const acct=(accounts.data||[]).find(y=>y.id===x.receiving_account_id);
        rows.push("<article class='apf-live-card'><strong>"+esc(x.payer_name)+" · "+money(x.requested_amount_kobo)+" requested</strong><p class='apf-muted'>Wallet "+esc(x.wallet_number)+" · "+esc(x.bank_reference)+" · "+new Date(x.created_at).toLocaleString()+"</p><p>Payee: "+esc(acct?.bank_name||"Unknown")+" · "+esc(acct?.account_name||"")+" · "+esc(acct?.account_number||"")+"</p>"+(receiptUrl?"<p><a href='"+esc(receiptUrl)+"' target='_blank' rel='noopener'>Open uploaded receipt ↗</a></p>":"<p class='apf-muted'>Receipt preview unavailable</p>")+(canReviewWallet?"<form class='form-grid' data-wallet-review='"+x.id+"'><div class='field'><label>Verified receiving account</label><select name='receiving_account_id' required>"+(accounts.data||[]).filter(y=>y.is_active).map(y=>"<option value='"+esc(y.id)+"' "+(y.id===x.receiving_account_id?"selected":"")+">"+esc(y.bank_name+" · "+y.account_number)+"</option>").join("")+"</select></div><div class='field'><label>Actual amount received (NGN)</label><input name='received_amount' type='number' min='1' step='.01' value='"+(x.requested_amount_kobo/100)+"'></div><div class='field full'><label>Finance review note</label><input name='note' maxlength='1000'></div><div class='field full'><button class='btn' type='submit' data-decision='approved'>Verify & credit wallet</button> <button class='btn outline' type='button' data-decision='rejected'>Reject receipt</button><p class='apf-message' aria-live='polite'></p></div></form>":"")+"</article>");
      }
      $("apfWalletReviewQueue").innerHTML=rows.join("")||"<p class='apf-muted'>No pending receipts.</p>";
      $("apfWalletReviewQueue").insertAdjacentHTML("afterend","<h4>Vendor settlement balances</h4>"+(settlements.data||[]).map(x=>"<div class='apf-actions'><strong>"+esc(x.vendor?.business_name||"Vendor")+"</strong><span>"+money(x.balance_kobo)+"</span><small>Updated "+new Date(x.updated_at).toLocaleString()+"</small></div>").join("")||"<p class='apf-muted'>No vendor wallet proceeds recorded yet.</p>");
      $("apfWalletReviewQueue").insertAdjacentHTML("afterend","<h4>Performer tip balances</h4>"+(artistSettlements.data||[]).map(x=>"<div class='apf-actions'><strong>"+esc(x.performer?.act_name||"Performer")+"</strong><span>"+money(x.balance_kobo)+"</span><small>Updated "+new Date(x.updated_at).toLocaleString()+"</small></div>").join("")||"<p class='apf-muted'>No performer tips recorded yet.</p>");
      $("apfWalletReviewQueue").querySelectorAll("[data-wallet-review]").forEach(form=>{
        form.querySelectorAll("[data-decision]").forEach(btn=>btn.addEventListener("click",async()=>{
          if(!canReviewWallet)return;
          const fd=new FormData(form),decision=btn.dataset.decision;
          const amount=Math.round(Number(fd.get("received_amount"))*100);
          if(decision==="approved"&&(!Number.isSafeInteger(amount)||amount<100)){alert("Enter the amount actually received.");return;}
          if(decision==="rejected"&&!String(fd.get("note")||"").trim()&&!confirm("Reject this receipt without a note?"))return;
          btn.disabled=true;
          const {error}=await client.rpc("review_festival_wallet_topup",{p_topup_id:form.dataset.walletReview,p_decision:decision,p_receiving_account_id:fd.get("receiving_account_id")||null,p_received_amount_kobo:decision==="approved"?amount:null,p_note:String(fd.get("note")||"").trim()||null});
          if(error){alert(error.message);btn.disabled=false;}else{await loadWalletFinance();}
        }));
      });
    }
    const receivingForm=$("apfWalletReceivingForm");
    if(receivingForm&&canReviewWallet)receivingForm.addEventListener("submit",async e=>{
      e.preventDefault();const f=new FormData(receivingForm),accountNumber=String(f.get("account_number")).replace(/\\s+/g,"");
      if(!/^\\d{8,20}$/.test(accountNumber)){message($("apfWalletAccountMessage"),"Enter an 8–20 digit account number.",true);return;}
      const payload={bank_name:String(f.get("bank_name")).trim(),account_name:String(f.get("account_name")).trim(),account_number:accountNumber,is_virtual_account:f.get("is_virtual_account")==="true",instructions:String(f.get("instructions")||"").trim()||null,is_active:f.get("is_active")==="on",created_by:currentUser.id};
      const {error}=await client.from("festival_wallet_receiving_accounts").insert(payload);
      message($("apfWalletAccountMessage"),error?.message||"Receiving account saved.",!!error);
      if(!error){receivingForm.reset();await loadWalletFinance();}
    });
    loadWalletFinance();
    loadTeamManagement();loadCentralPromotions();
    const canManageAnnouncements=legacyOrganizer||canManageTeam||staffPermissions.includes("content.manage")||staffPermissions.includes("events.manage");
    panel.insertAdjacentHTML("afterbegin",`
      <div class="apf-live-card" id="apfAnnouncementManager">
        <h3>Festival announcements & alerts</h3>
        <p class="apf-muted">Publish event updates, important guest notices, vendor reminders and limited-time offers. Set an audience and optional display window.</p>
        ${canManageAnnouncements?`<form id="apfAnnouncementForm" class="form-grid">
          <div class="field"><label>Headline</label><input name="title" required maxlength="140" minlength="4" placeholder="Important festival update"></div>
          <div class="field"><label>Announcement type</label><select name="announcement_type"><option value="info">Information</option><option value="important">Important alert</option><option value="event">Event update</option><option value="offer">Special offer</option></select></div>
          <div class="field"><label>Audience</label><select name="audience"><option value="public">Guests & public</option><option value="vendors">Approved vendors</option><option value="team">Festival team</option><option value="all">Everyone</option></select></div>
          <div class="field"><label>Starts</label><input name="starts_at" type="datetime-local"></div>
          <div class="field"><label>Ends (optional)</label><input name="ends_at" type="datetime-local"></div>
          <div class="field full"><label>Message</label><textarea name="message" required minlength="10" maxlength="1600" placeholder="Share clear, verified information with the selected audience"></textarea></div>
          <div class="field full"><label><input type="checkbox" name="is_published" style="width:auto"> Publish now / schedule for the selected start time</label><button class="btn">Save announcement</button><p id="apfAnnouncementMessage" class="apf-message" aria-live="polite"></p></div>
        </form>`:"<p class='apf-muted'>Your role can read announcements but cannot publish them.</p>"}
        <div id="apfAnnouncementList">Loading announcements…</div>
      </div>`);
    async function loadAnnouncementAdmin(){
      const {data,error}=await client.from("festival_announcements").select("id,title,message,announcement_type,audience,starts_at,ends_at,is_published").order("created_at",{ascending:false}).limit(30);
      $("apfAnnouncementList").innerHTML=error?`<p class="apf-muted">${esc(error.message)}</p>`:(data||[]).map(n=>`<article class="apf-actions"><strong>${esc(n.title)}</strong><span>${esc(n.audience)} · ${n.is_published?"Published":"Draft"} · ${new Date(n.starts_at).toLocaleString()}</span>${canManageAnnouncements?`<button data-announcement-toggle="${n.id}" data-published="${n.is_published?"false":"true"}">${n.is_published?"Unpublish":"Publish"}</button>`:""}</article><p class="apf-muted">${esc(n.message)}</p>`).join("")||"<p class='apf-muted'>No announcements yet.</p>";
      $("apfAnnouncementList").querySelectorAll("[data-announcement-toggle]").forEach(btn=>btn.addEventListener("click",async()=>{const {error}=await client.from("festival_announcements").update({is_published:btn.dataset.published==="true"}).eq("id",btn.dataset.announcementToggle);if(error)alert(error.message);else{await loadAnnouncementAdmin();loadPublicFestivalAnnouncements();}}));
    }
    const announcementForm=$("apfAnnouncementForm");
    if(announcementForm)announcementForm.addEventListener("submit",async e=>{
      e.preventDefault();const f=new FormData(announcementForm);
      const start=f.get("starts_at")?new Date(f.get("starts_at")).toISOString():new Date().toISOString();
      const end=f.get("ends_at")?new Date(f.get("ends_at")).toISOString():null;
      if(end&&new Date(end)<=new Date(start)){message($("apfAnnouncementMessage"),"The end time must be after the start time.",true);return;}
      const payload={title:String(f.get("title")).trim(),message:String(f.get("message")).trim(),announcement_type:f.get("announcement_type"),audience:f.get("audience"),starts_at:start,ends_at:end,is_published:f.get("is_published")==="on",created_by:currentUser.id};
      const {error}=await client.from("festival_announcements").insert(payload);
      message($("apfAnnouncementMessage"),error?.message||"Announcement saved.",!!error);
      if(!error){announcementForm.reset();await loadAnnouncementAdmin();loadPublicFestivalAnnouncements();}
    });
    loadAnnouncementAdmin();
    panel.insertAdjacentHTML("beforeend",`
      <div class="apf-live-card"><h3>Instagram news & highlights studio</h3>
        <p class="apf-muted">Use Instagram posts and ads only. Record the subject and dissect the visual approach. Publish a story with a link back to Instagram. Reuse a photo only when you own it or have explicit permission.</p>
        <form id="apfFestivalStoryForm" class="form-grid">
          <div class="field"><label>Headline</label><input name="headline" required minlength="8" maxlength="140" placeholder="A story worth discovering"></div>
          <div class="field"><label>Featured subject</label><input name="subject" required maxlength="120" placeholder="Amala, palmwine, chef, performer…"></div>
          <div class="field full"><label>Short highlight</label><textarea name="summary" required minlength="20" maxlength="360" placeholder="A short introduction for the landing page"></textarea></div>
          <div class="field full"><label>Full story / more information</label><textarea name="story_body" required minlength="30" maxlength="6000" placeholder="Give interested visitors useful context and details"></textarea></div>
          <div class="field"><label>Story type</label><select name="category"><option value="news">Festival news</option><option value="food">Food story</option><option value="people">People & makers</option><option value="culture">Culture</option><option value="music">Music</option><option value="vendor">Vendor feature</option><option value="highlight" selected>Highlight</option></select></div>
          <div class="field"><label>Instagram handle</label><input name="instagram_handle" placeholder="@account"></div>
          <div class="field full"><label>Original Instagram post / Reel URL</label><input name="instagram_permalink" type="url" required placeholder="https://www.instagram.com/p/…"></div>
          <div class="field full"><label>Instagram media image URL (optional)</label><input name="cover_image_url" type="url" placeholder="Use an authorised media URL only"></div>
          <div class="field full"><label><input type="checkbox" name="image_rights_confirmed" style="width:auto"> I own this image or have permission to reuse it in festival marketing</label></div>
          <div class="field full"><label>Visual dissection — composition, colours, typography, subject, lighting, motion and hook</label><textarea name="visual_analysis" required minlength="20" maxlength="3000" placeholder="Describe the creative structure; do not copy another advertiser's artwork"></textarea></div>
          <div class="field full"><label>Festival marketing adaptation</label><textarea name="marketing_angle" required minlength="20" maxlength="2000" placeholder="How should the subject inspire original festival content?"></textarea></div>
          <div class="field"><label>More information should lead to</label><select name="related_section"><option value="experience">Festival experience</option><option value="cuisines">African cuisines</option><option value="program">Programme</option><option value="vendors">Marketplace</option><option value="tickets">Tickets</option><option value="portals">Participant portals</option></select></div>
          <div class="field"><label>Publication</label><select name="is_published"><option value="false">Save as draft</option><option value="true">Publish to landing page</option></select></div>
          <div class="field full"><button class="btn">Save Instagram story & creative review</button><p id="apfFestivalStoryMessage" class="apf-message" aria-live="polite"></p></div>
        </form>
        <details class="content-dropdown" style="margin-top:14px"><summary>Recent Instagram creative reviews</summary><div id="apfInstagramReviewList" class="apf-live-grid"><p class="apf-muted">Loading reviews…</p></div></details>
      </div>`);
    const {data:creativeReviews}=await client.from("instagram_creative_reviews").select("subject,source_permalink,visual_analysis,marketing_angle,created_at").order("created_at",{ascending:false}).limit(12);
    $("apfInstagramReviewList").innerHTML=(creativeReviews||[]).map(review=>`<article class="apf-live-card"><strong>${esc(review.subject)}</strong><p class="apf-muted">${esc(review.visual_analysis)}</p><p class="apf-muted"><strong>Marketing adaptation:</strong> ${esc(review.marketing_angle)}</p><a href="${esc(review.source_permalink)}" target="_blank" rel="noopener noreferrer">Open Instagram source ↗</a></article>`).join("")||"<p class='apf-muted'>No creative reviews saved yet.</p>";
    $("apfFestivalStoryForm").addEventListener("submit",async e=>{
      e.preventDefault();
      const form=e.currentTarget, data=new FormData(form), note=$("apfFestivalStoryMessage");
      const instagramUrl=String(data.get("instagram_permalink")||"").trim();
      let parsedUrl;try{parsedUrl=new URL(instagramUrl);}catch{message(note,"Enter a valid Instagram post or Reel URL.",true);return;}
      if(parsedUrl.protocol!=="https:"||!(parsedUrl.hostname==="instagram.com"||parsedUrl.hostname.endsWith(".instagram.com"))){message(note,"Only Instagram source URLs are accepted for festival news and creative reviews.",true);return;}
      const imageUrl=String(data.get("cover_image_url")||"").trim();
      const rights=data.get("image_rights_confirmed")==="on";
      if(imageUrl){let imageParsed;try{imageParsed=new URL(imageUrl);}catch{message(note,"Enter a valid image URL.",true);return;}if(imageParsed.protocol!=="https:"){message(note,"Only secure HTTPS image URLs are accepted.",true);return;}}
      if(imageUrl&&!rights){message(note,"Confirm image ownership or permission before using an image in the application.",true);return;}
      const payload={headline:String(data.get("headline")).trim(),subject:String(data.get("subject")).trim(),summary:String(data.get("summary")).trim(),story_body:String(data.get("story_body")).trim(),category:data.get("category"),instagram_permalink:instagramUrl,instagram_handle:String(data.get("instagram_handle")||"").trim()||null,cover_image_url:imageUrl||null,image_rights_confirmed:rights,related_section:data.get("related_section"),is_published:false,created_by:currentUser.id};
      const {data:story,error}=await client.from("festival_stories").insert(payload).select("id").single();
      if(error){message(note,error.message,true);return;}
      const review={story_id:story.id,source_permalink:instagramUrl,subject:payload.subject,visual_analysis:String(data.get("visual_analysis")).trim(),marketing_angle:String(data.get("marketing_angle")).trim(),created_by:currentUser.id};
      const {error:reviewError}=await client.from("instagram_creative_reviews").insert(review);
      if(reviewError){await client.from("festival_stories").delete().eq("id",story.id);message(note,"Story was not saved because the private creative review failed: "+reviewError.message,true);return;}
      if(data.get("is_published")==="true"){
        const {error:publishError}=await client.from("festival_stories").update({is_published:true,published_at:new Date().toISOString()}).eq("id",story.id);
        if(publishError){message(note,"Saved as a draft; publication failed: "+publishError.message,true);return;}
      }
      message(note,data.get("is_published")==="true"?"Instagram story published to the landing page.":"Instagram story saved as a draft.");
      form.reset();
      if(window.refreshFestivalNews)await window.refreshFestivalNews();
      const {data:latestReviews}=await client.from("instagram_creative_reviews").select("subject,source_permalink,visual_analysis,marketing_angle,created_at").order("created_at",{ascending:false}).limit(12);
      $("apfInstagramReviewList").innerHTML=(latestReviews||[]).map(review=>`<article class="apf-live-card"><strong>${esc(review.subject)}</strong><p class="apf-muted">${esc(review.visual_analysis)}</p><p class="apf-muted"><strong>Marketing adaptation:</strong> ${esc(review.marketing_angle)}</p><a href="${esc(review.source_permalink)}" target="_blank" rel="noopener noreferrer">Open Instagram source ↗</a></article>`).join("")||"<p class='apf-muted'>No creative reviews saved yet.</p>";
    });
    const {data:events}=await client.from("events").select("id,name").order("created_at",{ascending:false});
    ["apfEventSelect","apfPromoEvent","apfProgrammeEvent"].forEach(id=>{const el=$(id);el.innerHTML=(events||[]).map(ev=>`<option value="${ev.id}">${esc(ev.name)}</option>`).join("");});
    $("apfEventForm").addEventListener("submit",async e=>{e.preventDefault();const f=new FormData(e.target);const name=f.get("name");const payload={name,slug:f.get("slug")||slugify(name)+"-"+Date.now().toString().slice(-5),venue_name:f.get("venue_name"),venue_address:f.get("venue_address"),description:f.get("description"),starts_at:f.get("starts_at")?new Date(f.get("starts_at")).toISOString():null,ends_at:f.get("ends_at")?new Date(f.get("ends_at")).toISOString():null,capacity:f.get("capacity")?Number(f.get("capacity")):null,status:f.get("status")};const {data,error}=await client.from("events").insert(payload).select("id,name").single();message($("apfEventMessage"),error?.message||"Event saved.",!!error);if(data){const option=new Option(data.name,data.id,true,true);$("apfEventSelect").add(option.cloneNode(true));$("apfPromoEvent").add(option);}});
    $("apfTicketTypeForm").addEventListener("submit",async e=>{e.preventDefault();const f=new FormData(e.target);const {error}=await client.from("ticket_types").insert({event_id:f.get("event_id"),name:f.get("name"),description:f.get("description"),price_kobo:Math.round(Number(f.get("price"))*100),quantity_total:Number(f.get("quantity")),is_active:f.get("active")==="on"});message($("apfTicketMessage"),error?.message||"Ticket category saved.",!!error);});
    $("apfVendorPackageForm").addEventListener("submit",async e=>{e.preventDefault();const f=new FormData(e.target);const {error}=await client.from("vendor_packages").insert({name:f.get("name"),fee_kobo:Math.round(Number(f.get("fee"))*100),advance_discount_percent:Number(f.get("discount")),advance_deadline:f.get("deadline")?new Date(f.get("deadline")).toISOString():null,quantity_limit:f.get("limit")?Number(f.get("limit")):null,description:f.get("description"),is_active:f.get("active")==="on"});message($("apfVendorPackageMessage"),error?.message||"Vendor package saved.",!!error);});
    $("apfPromoForm").addEventListener("submit",async e=>{e.preventDefault();const f=new FormData(e.target);const {error}=await client.from("promotion_rules").insert({event_id:f.get("event_id"),code:f.get("code").trim().toUpperCase(),name:"10% Guest Interest Offer",discount_percent:Number(f.get("percent")),requires_interest:true,max_redemptions:f.get("max_redemptions")?Number(f.get("max_redemptions")):null,is_active:f.get("active")==="on"});message($("apfPromoMessage"),error?.message||"Promotion saved.",!!error);});
    $("apfProgrammeForm").addEventListener("submit",async e=>{e.preventDefault();const f=new FormData(e.target);const {error}=await client.from("programme_items").insert({event_id:f.get("event_id"),title:f.get("title"),stage_name:f.get("stage_name"),category:f.get("category"),description:f.get("description"),starts_at:f.get("starts_at")?new Date(f.get("starts_at")).toISOString():null,ends_at:f.get("ends_at")?new Date(f.get("ends_at")).toISOString():null,is_published:f.get("published")==="on"});message($("apfProgrammeMessage"),error?.message||"Programme item saved.",!!error);if(!error)loadPublishedProgramme();});
    const verifyScannedTicket=async()=>{const {data,error}=await client.functions.invoke("scan-ticket",{body:{ticket_token:$("apfScanToken").value.trim()}});message($("apfScanResult"),error?.message|| (data?.valid?"Valid ticket — checked in.":data?.reason||data?.error||"Invalid ticket"),!!error||!data?.valid);};
    $("apfScanButton").addEventListener("click",verifyScannedTicket);
    $("apfStartCamera").addEventListener("click",async()=>{
      if(!window.Html5Qrcode){message($("apfScanResult"),"Camera scanner library did not load.",true);return;}
      try{
        const scanner=new Html5Qrcode("apfQrReader");
        await scanner.start({facingMode:"environment"},{fps:10,qrbox:{width:240,height:240}},async decoded=>{
          $("apfScanToken").value=decoded;
          await scanner.stop();
          await verifyScannedTicket();
        },()=>{});
      }catch(err){message($("apfScanResult"),err.message||"Camera permission or scanner startup failed.",true);}
    });
    const vq=$("apfVendorQueue");vq.innerHTML=(vendors.data||[]).map(v=>`<div class="apf-actions"><strong>${esc(v.business_name)}</strong><span>${esc(v.category)} · ${esc(v.status)}</span>${v.status==="pending"?`<button data-vendor-approve="${v.id}">Approve</button><button data-vendor-reject="${v.id}">Reject</button>`:""}</div>`).join("")||"No applications yet.";
    vq.querySelectorAll("[data-vendor-approve]").forEach(b=>b.onclick=()=>updateVendor(b.dataset.vendorApprove,"approved"));
    vq.querySelectorAll("[data-vendor-reject]").forEach(b=>b.onclick=()=>updateVendor(b.dataset.vendorReject,"rejected"));
    const {data:media}=await client.from("vendor_media").select("id,caption,media_type,permalink,vendor:vendors(business_name)").eq("moderation_status","pending").order("created_at",{ascending:false});
    const mq=$("apfMediaQueue");mq.innerHTML=(media||[]).map(m=>`<div class="apf-actions"><strong>${esc(m.vendor?.business_name||"Vendor media")}</strong><span>${esc(m.media_type)} · ${esc((m.caption||"").slice(0,80))}</span><button data-media-approve="${m.id}">Approve</button><button data-media-reject="${m.id}">Reject</button>${m.permalink?`<a href="${esc(m.permalink)}" target="_blank" rel="noopener">Open source</a>`:""}</div>`).join("")||"No media awaiting moderation.";
    mq.querySelectorAll("[data-media-approve]").forEach(b=>b.onclick=()=>updateMedia(b.dataset.mediaApprove,"approved"));
    mq.querySelectorAll("[data-media-reject]").forEach(b=>b.onclick=()=>updateMedia(b.dataset.mediaReject,"rejected"));
    const pq=$("apfPerformerQueue");pq.innerHTML=(performers.data||[]).map(p=>`<div class="apf-actions"><strong>${esc(p.act_name)}</strong><span>${esc(p.contact_email)} · ${esc(p.status)}</span>${p.status==="pending"?`<button data-performer-approve="${p.id}">Approve</button><button data-performer-reject="${p.id}">Reject</button>`:""}</div>`).join("")||"No performer applications yet.";
    pq.querySelectorAll("[data-performer-approve]").forEach(b=>b.onclick=()=>updatePerformer(b.dataset.performerApprove,"approved"));
    pq.querySelectorAll("[data-performer-reject]").forEach(b=>b.onclick=()=>updatePerformer(b.dataset.performerReject,"rejected"));

    const {data:pendingReviews}=await client.from("vendor_reviews").select("id,rating,review_text,created_at,vendor:vendors(business_name)").eq("status","pending").order("created_at",{ascending:false}).limit(100);
    const rq=$("apfReviewQueue");
    rq.innerHTML=(pendingReviews||[]).map(r=>`<article class="apf-live-card"><strong>${esc(r.vendor?.business_name||"Vendor")} · ${"★".repeat(r.rating)}${"☆".repeat(5-r.rating)}</strong><p>${esc(r.review_text||"No written comment.")}</p><div class="apf-actions"><button data-review-approve="${r.id}">Approve</button><button data-review-reject="${r.id}">Reject</button></div></article>`).join("")||"<p class='apf-muted'>No reviews awaiting moderation.</p>";
    rq.querySelectorAll("[data-review-approve]").forEach(b=>b.onclick=async()=>{const {error}=await client.from("vendor_reviews").update({status:"approved"}).eq("id",b.dataset.reviewApprove);if(error)alert(error.message);else openPortal("organizer");});
    rq.querySelectorAll("[data-review-reject]").forEach(b=>b.onclick=async()=>{const {error}=await client.from("vendor_reviews").update({status:"rejected"}).eq("id",b.dataset.reviewReject);if(error)alert(error.message);else openPortal("organizer");});

    const financeAccess=legacyOrganizer||canManageTeam||staffPermissions.includes("finance.read");
    const refundApprovalAccess=legacyOrganizer||canManageTeam||staffPermissions.includes("finance.refund");
    const loyaltyAccess=legacyOrganizer||canManageTeam||staffPermissions.includes("loyalty.manage");
    const notificationAccess=legacyOrganizer||canManageTeam||staffPermissions.includes("notifications.manage");
    panel.insertAdjacentHTML("beforeend","<section class='apf-live-card'><h3>Finance · refund requests</h3><div id='apfRefundQueue'>Loading…</div></section><section class='apf-live-card'><h3>Food Passport · reward catalogue</h3><form id='apfRewardForm' class='form-grid'><label>Reward name<input name='name' maxlength='120' required></label><label>Points cost<input name='points_cost' type='number' min='1' required></label><label>Stock limit (optional)<input name='stock_total' type='number' min='0'></label><label>Description<textarea name='description'></textarea></label><label><input name='is_active' type='checkbox'> Publish reward</label><button class='btn'>Save reward</button><p id='apfRewardAdminMessage' class='apf-message'></p></form><div id='apfRedemptionQueue'>Loading redemptions…</div></section><section class='apf-live-card'><h3>Guest email notifications</h3><p class='apf-muted'>Payment and refund events create in-app notifications. Queued email uses Brevo when its credentials are configured.</p><button id='apfDispatchNotifications' class='btn'>Send queued emails</button><p id='apfDispatchResult' class='apf-message'></p></section>");
    if(financeAccess){
      const {data:refunds}=await client.from("refund_requests").select("id,amount_kobo,reason,status,created_at,payment:payments(currency,provider_reference)").order("created_at",{ascending:false}).limit(50);
      $("apfRefundQueue").innerHTML=(refunds||[]).map(r=>"<article class='apf-live-card'><strong>"+money(r.amount_kobo)+" "+esc(r.payment?.currency||"NGN")+"</strong><span class='tag'>"+esc(r.status)+"</span><p>"+esc(r.reason)+"</p><small>"+new Date(r.created_at).toLocaleString()+" · "+esc(r.payment?.provider_reference||"")+"</small>"+(r.status==="pending"&&refundApprovalAccess?"<div class='apf-actions'><button data-refund-process='"+r.id+"'>Approve & submit to Paystack</button><button data-refund-reject='"+r.id+"'>Reject</button></div>":"")+"</article>").join("")||"<p class='apf-muted'>No refund requests.</p>";
      $("apfRefundQueue").querySelectorAll("[data-refund-process]").forEach(b=>b.onclick=async()=>{if(ACTIVATION_HOLD){alert("Refund execution is on hold. No money will be moved.");return;}if(!confirm("Submit this refund to Paystack? This initiates a real money movement."))return;b.disabled=true;const {data,error}=await client.functions.invoke("process-payment-refund",{body:{refund_request_id:b.dataset.refundProcess}});if(error||data?.error){alert(error?.message||data?.error);b.disabled=false;}else{alert(data.message||"Refund submitted.");openPortal("organizer");}});
      $("apfRefundQueue").querySelectorAll("[data-refund-reject]").forEach(b=>b.onclick=async()=>{const note=prompt("Reason for rejecting this refund request:");if(note===null)return;const {error}=await client.rpc("reject_festival_refund_request",{p_refund_request_id:b.dataset.refundReject,p_note:note});if(error)alert(error.message);else{/* email dispatch intentionally not triggered by in-app guest actions during development hold */openPortal("organizer");}});
    }else $("apfRefundQueue").textContent="Your role cannot read refund requests.";
    if(loyaltyAccess){
      const {data:redeems}=await client.from("loyalty_redemptions").select("id,points_cost,status,created_at,reward:loyalty_rewards(name)").order("created_at",{ascending:false}).limit(50);
      $("apfRedemptionQueue").innerHTML=(redeems||[]).map(r=>"<div class='apf-actions'><strong>"+esc(r.reward?.name||"Reward")+"</strong><span>"+esc(r.status)+" · "+Number(r.points_cost).toLocaleString()+" points</span>"+(r.status==="pending"?"<button data-redemption-fulfil='"+r.id+"'>Mark fulfilled</button><button data-redemption-reject='"+r.id+"'>Reject & return points</button>":"")+"</div>").join("")||"<p class='apf-muted'>No redemption requests.</p>";
      $("apfRedemptionQueue").querySelectorAll("[data-redemption-fulfil]").forEach(b=>b.onclick=async()=>{const {error}=await client.rpc("review_festival_redemption",{p_redemption_id:b.dataset.redemptionFulfil,p_decision:"fulfilled",p_note:"Fulfilled by festival team"});if(error)alert(error.message);else openPortal("organizer");});
      $("apfRedemptionQueue").querySelectorAll("[data-redemption-reject]").forEach(b=>b.onclick=async()=>{const note=prompt("Reason for rejection:");if(note===null)return;const {error}=await client.rpc("review_festival_redemption",{p_redemption_id:b.dataset.redemptionReject,p_decision:"rejected",p_note:note});if(error)alert(error.message);else openPortal("organizer");});
      $("apfRewardForm")?.addEventListener("submit",async e=>{e.preventDefault();const fd=new FormData(e.currentTarget);const {error}=await client.from("loyalty_rewards").insert({name:String(fd.get("name")).trim(),points_cost:Number(fd.get("points_cost")),stock_total:fd.get("stock_total")?Number(fd.get("stock_total")):null,description:String(fd.get("description")||"").trim()||null,is_active:fd.get("is_active")==="on"});message($("apfRewardAdminMessage"),error?.message||"Reward saved.",!!error);if(!error)e.currentTarget.reset();});
    }else $("apfRedemptionQueue").textContent="Your role cannot manage rewards.";
    $("apfRewardForm")?.closest("section")?.querySelector("form")?.classList.toggle("apf-hidden",!loyaltyAccess);
    $("apfDispatchNotifications")?.addEventListener("click",async()=>{if(ACTIVATION_HOLD){message($("apfDispatchResult"),"Outbound email delivery is paused. In-app notifications remain active.");return;}const b=$("apfDispatchNotifications");b.disabled=true;const {data,error}=await client.functions.invoke("dispatch-festival-notifications",{body:{}});message($("apfDispatchResult"),error?.message||JSON.stringify(data),!!error);b.disabled=false;});
    if(!notificationAccess)$("apfDispatchNotifications").disabled=true;
  }
  async function updateMedia(id,status){const {error}=await client.from("vendor_media").update({moderation_status:status}).eq("id",id);if(error)alert(error.message);else openPortal("organizer");}
  async function updateVendor(id,status){const {error}=await client.from("vendors").update({status,approved_at:status==="approved"?new Date().toISOString():null}).eq("id",id);if(error)alert(error.message);else openPortal("organizer");}
  async function updatePerformer(id,status){const {error}=await client.from("performer_applications").update({status}).eq("id",id);if(error)alert(error.message);else openPortal("organizer");}



  async function loadPublishedProgramme(){
    if(!client)return;
    try{
      const event=await getPublishedEvent();if(!event)return;
      const {data:items}=await client.from("programme_items").select("title,description,stage_name,category,starts_at,ends_at").eq("event_id",event.id).eq("is_published",true).order("starts_at");
      const schedule=document.querySelector("#program .schedule");
      if(schedule&&items?.length){
        schedule.innerHTML=items.map(item=>`<div class="slot"><small>${item.starts_at?new Date(item.starts_at).toLocaleTimeString([],{hour:"2-digit",minute:"2-digit"}):"FESTIVAL PROGRAMME"} ${item.stage_name?" · "+esc(item.stage_name):""}</small><h3>${esc(item.title)}</h3><p class="notice">${esc(item.description||item.category)}</p></div>`).join("");
      }
      const note=document.querySelector(".hero-note");
      if(note){const details=[event.venue_name,event.starts_at?new Date(event.starts_at).toLocaleDateString():null].filter(Boolean).join(" · ");if(details)note.textContent=details+" · NIGERIAN ROOTS · AFRICAN CUISINES · LIVE STAGE";}
    }catch(_e){}
  }
  loadPublishedProgramme();
  async function loadPublicFestivalAnnouncements(){
    if(!client)return;
    const {data,error}=await client.from("festival_announcements").select("id,title,message,announcement_type").eq("is_published",true).in("audience",["public","all"]).lte("starts_at",new Date().toISOString()).or("ends_at.is.null,ends_at.gt."+new Date().toISOString()).order("starts_at",{ascending:false}).limit(3);
    if(error)return;
    let strip=document.getElementById("apfPublicAnnouncements");
    if(!data?.length){strip?.remove();return;}
    if(!strip){strip=document.createElement("section");strip.id="apfPublicAnnouncements";strip.className="apf-announcement-strip";const main=document.querySelector("main");const hero=main?.querySelector(".hero");if(hero)hero.before(strip);else main?.prepend(strip);}
    strip.replaceChildren();
    data.forEach(item=>{const card=document.createElement("article");card.className="apf-announcement apf-announcement-"+item.announcement_type;const heading=document.createElement("strong");heading.textContent=item.title;const body=document.createElement("p");body.textContent=item.message;card.append(heading,body);strip.append(card);});
  }
  loadPublicFestivalAnnouncements();

  // Approved vendor directory and explicit customer-interest signals.
  const vendorDirectory=document.createElement("div");vendorDirectory.id="liveVendorDirectory";vendorDirectory.className="apf-live-grid";
  $("vendors")?.querySelector(".vendor-grid")?.after(vendorDirectory);
  async function loadVendorDirectory(){
    if(!client){vendorDirectory.innerHTML='<div class="apf-live-card"><p class="apf-muted">Live vendor shops will appear when the festival database is connected.</p></div>';return;}
    const {data:vendors,error}=await client.from("vendors").select("id,business_name,category,description").eq("status","approved").order("business_name");
    if(error){vendorDirectory.textContent=error.message;return;}
    const vendorIds=(vendors||[]).map(v=>v.id);
    const {data:products}=vendorIds.length?await client.from("vendor_products").select("id,vendor_id,name,description,price_kobo,image_url").in("vendor_id",vendorIds).eq("is_available",true):{data:[]};
    const {data:media}=vendorIds.length?await client.from("vendor_media").select("id,vendor_id,media_type,storage_path,source_url,permalink,thumbnail_url,caption").in("vendor_id",vendorIds).eq("moderation_status","approved"):{data:[]};
    const {data:reviews}=vendorIds.length?await client.from("vendor_reviews").select("vendor_id,rating").in("vendor_id",vendorIds).eq("status","approved"):{data:[]};
    const reviewMap=new Map();(reviews||[]).forEach(r=>{const a=reviewMap.get(r.vendor_id)||[];a.push(Number(r.rating));reviewMap.set(r.vendor_id,a);});
    const productMap=new Map();(products||[]).forEach(p=>{const arr=productMap.get(p.vendor_id)||[];arr.push(p);productMap.set(p.vendor_id,arr);});
    const mediaMap=new Map();for(const item of (media||[])){let src=item.thumbnail_url||item.source_url||"";if(item.storage_path){const {data:signed}=await client.storage.from("festival-vendor-media").createSignedUrl(item.storage_path,1800);src=signed?.signedUrl||src;}const arr=mediaMap.get(item.vendor_id)||[];arr.push({...item,display_url:src});mediaMap.set(item.vendor_id,arr);}
    vendorDirectory.innerHTML=(vendors||[]).map(v=>`<article class="apf-live-card"><span class="tag">${esc(v.category)}</span><h3>${esc(v.business_name)}</h3>${reviewMap.has(v.id)?`<p class="apf-muted" aria-label="Customer rating">${(reviewMap.get(v.id).reduce((a,b)=>a+b,0)/reviewMap.get(v.id).length).toFixed(1)} / 5 · ${reviewMap.get(v.id).length} verified review(s)</p>`:""}<p class="apf-muted">${esc(v.description||"Festival vendor")}</p><div class="apf-live-grid">${(mediaMap.get(v.id)||[]).map(m=>`${m.display_url?`<a href="${esc(m.permalink||m.source_url||m.display_url)}" target="_blank" rel="noopener"><img src="${esc(m.display_url)}" alt="${esc(v.business_name)} festival media" style="width:100%;max-height:140px;object-fit:cover;border-radius:10px"></a>`:""}`).join("")}</div><div>${(productMap.get(v.id)||[]).map(p=>`<div class="apf-actions"><strong>${esc(p.name)}</strong><span>${money(p.price_kobo)}</span><button data-product-interest="${p.id}" data-vendor-id="${v.id}">Interested</button><button data-buy-product="${p.id}" data-vendor-id="${v.id}">Buy now</button></div>`).join("")}</div><button class="btn outline" data-vendor-interest="${v.id}">I'm interested in this shop</button></article>`).join("")||'<div class="apf-live-card"><p class="apf-muted">Approved vendor shops will be listed here as applications are accepted.</p></div>';
    const recordInterest=async(btn,vendorId,productId=null)=>{
      if(!currentUser){openAuth("signup");return;}btn.disabled=true;
      try{const event=await getPublishedEvent();const query=client.from("vendor_interests").select("id").eq("vendor_id",vendorId).eq("user_id",currentUser.id).eq("interest_type",productId?"product":"shop");if(productId)query.eq("product_id",productId);const {data:prior}=await query.limit(1);if(!prior?.length){const {error:insertError}=await client.from("vendor_interests").insert({vendor_id:vendorId,user_id:currentUser.id,event_id:event?.id??null,interest_type:productId?"product":"shop",product_id:productId});if(insertError)throw insertError;}btn.textContent="Interest registered";
      }catch(err){alert(err.message||"Could not register interest");btn.disabled=false;}
    };
    vendorDirectory.querySelectorAll("[data-vendor-interest]").forEach(btn=>btn.addEventListener("click",()=>recordInterest(btn,btn.dataset.vendorInterest)));
    vendorDirectory.querySelectorAll("[data-product-interest]").forEach(btn=>btn.addEventListener("click",()=>recordInterest(btn,btn.dataset.vendorId,btn.dataset.productInterest)));
    vendorDirectory.querySelectorAll("[data-buy-product]").forEach(btn=>btn.addEventListener("click",async()=>{
      if(ACTIVATION_HOLD){alert("Marketplace checkout is on hold.");return;}
      if(!currentUser){openAuth("signin");return;}
      btn.disabled=true;
      try{
        const {data,error}=await client.functions.invoke("create-vendor-product-checkout",{body:{vendor_id:btn.dataset.vendorId,items:[{product_id:btn.dataset.buyProduct,quantity:1}]}});
        if(error)throw error;
        if(!data?.authorization_url)throw new Error(data?.error||"Checkout could not be started.");
        location.assign(data.authorization_url);
      }catch(err){alert(err.message||"Could not start product checkout.");btn.disabled=false;}
    }));
  }
  loadVendorDirectory();

  if(typeof window.openPortal==="function"){
    const original=window.openPortal;
    window.openPortal=function(role){original(role);setTimeout(async()=>{
      try{
        if(role==="guest")await guestPortal();
        if(role==="vendor")await vendorPortal();
        if(role==="performer")await performerWalletPortal();
        if(role==="organizer")await organizerPortal();
      }catch(err){const p=$("portalContent");if(p)p.innerHTML+='<p class="apf-message">'+esc(err.message)+'</p>';}
    },50);};
  }

  const socialStatus=new URLSearchParams(location.search).get("social");
  if(socialStatus){const labels={connected:"Social account connected. You can now choose approved content for your shop.",cancelled:"Social account connection was cancelled.",expired:"Social connection expired. Please try again.",error:"Social account connection failed. Check the Meta app configuration."};setTimeout(()=>alert(labels[socialStatus]||"Social connection updated."),300);history.replaceState({},document.title,location.pathname+location.hash);}
  window.APF={client,openAuth,refreshSession};
})();