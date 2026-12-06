(() => {
  const $ = id => document.getElementById(id);
  const cfg = window.APF_CONFIG || {};
  const db = window.supabase && /^https:\/\//.test(cfg.supabaseUrl || "") && cfg.supabasePublishableKey
    ? window.supabase.createClient(cfg.supabaseUrl, cfg.supabasePublishableKey) : null;
  const escapeHtml = value => String(value ?? "").replace(/[&<>"']/g, c => ({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"}[c]));
  const money = kobo => new Intl.NumberFormat("en-NG",{style:"currency",currency:"NGN",maximumFractionDigits:0}).format(Number(kobo || 0)/100);
  const prospects = {urbancuisine:"UrbanCuisine Ltd",nivep:"Nivep Catering Services",olaiya:"Olaiya Foods & Catering",palmwine:"Palm Wine Social",showlay:"Showlay Chops",pepperroni:"Pepper Roni Small Chops",ganador:"Ganador Catering Services",laredo:"Laredochops",celebra:"Celebrazioni Catering",jevinik:"Jevinik Restaurant",cocktailville:"CocktailVille N Chops",neekeebee:"Neekeebee Party Solutions",tilapia:"Tilapia & Tinz African Signature Restaurant",haleemat:"Haleemat Bush Meat, Grill and Drinks",delicaciesplus:"Delicacies Plus Ventures Ltd",ibile:"Ibile Foods & Lounge",palmwinespecial:"Palmwine Special",olaiyavi:"Olaiya Foods & Catering · Victoria Island",olaiyalekki:"Olaiya Foods & Catering · Lekki Phase 1",larryspice:"Larry Spice",gf:"G&F Catering Services",ileeros:"iLÉ EROS Lagos",kedesh:"Kedesh Drinks N More",gourmettwist:"Gourmet Twist",saycheese:"SayCheese Cakes",cakescreamvi:"Cakes And Cream · Victoria Island",cakescreamojodu:"Cakes And Cream · Ojodu",bakendales:"Bakendales Cafe",boomsky:"Boomsky Smoothies",frutta:"Frutta Juice & Services",tastytime:"Tasty Time Drinks",kots:"KOTS Catering",nativefoods:"Native Foods Limited",tastebudz:"Tastebudz Culinary Academy & Catering",utazi:"Utazi Kitchen & Bar",itenem:"Ite Nnem (Native Kitchen)",beccah:"Beccah's Kitchen & Events Services"};
  function readPlan(){try{return JSON.parse(localStorage.getItem("apf-food-plan")||"[]");}catch{return [];}}
  function writePlan(items){localStorage.setItem("apf-food-plan",JSON.stringify(items));renderPlan();}
  function renderPlan(){
    const items=readPlan(), target=$("festivalFoodPlanItems"), count=$("foodPlanCount");
    if(count)count.textContent=String(items.length);
    if(target)target.innerHTML=items.length?items.map((x,i)=>'<div class="food-plan-item"><span><strong>'+escapeHtml(x.name)+'</strong><small>'+escapeHtml(x.detail||"Saved to your food trail")+'</small></span><button type="button" data-remove-plan="'+i+'">Remove</button></div>').join(""):'<p class="notice">No saved vendors yet. Add a shop above to start your food trail.</p>';
    target?.querySelectorAll("[data-remove-plan]").forEach(btn=>btn.addEventListener("click",()=>{const a=readPlan();a.splice(Number(btn.dataset.removePlan),1);writePlan(a);}));
  }
  function savePlan(slug,name,detail){
    const a=readPlan();if(!a.some(x=>x.slug===slug))a.push({slug,name,detail});
    writePlan(a);
  }
  function closeMarketplace(){
    const panel=$("vendors");if(!panel)return;
    panel.classList.remove("is-open");panel.setAttribute("aria-hidden","true");document.body.classList.remove("marketplace-open");
  }
  document.addEventListener("click",event=>{
    const trigger=event.target.closest('a[href="#vendors"]');
    if(trigger){
      event.preventDefault();const panel=$("vendors");if(!panel)return;
      panel.classList.add("is-open");panel.setAttribute("aria-hidden","false");document.body.classList.add("marketplace-open");
      document.querySelector(".festival-menu")?.removeAttribute("open");panel.scrollTop=0;$("marketplaceClose")?.focus();return;
    }
    const vendorPortalLink=event.target.closest('#vendors a[href="#portals"]');
    if(vendorPortalLink){
      event.preventDefault();
      closeMarketplace();
      document.querySelector(".festival-menu")?.removeAttribute("open");
      if(typeof window.openPortal==="function"){
        window.openPortal("vendor");
      }else{
        document.getElementById("portals")?.scrollIntoView({behavior:"smooth",block:"start"});
        document.querySelector('.portal-dropdown')?.setAttribute("open","");
      }
      return;
    }
    if(event.target.closest("#marketplaceClose"))closeMarketplace();
  });
  document.addEventListener("keydown",event=>{if(event.key==="Escape"&&$("vendors")?.classList.contains("is-open"))closeMarketplace();});
  document.querySelectorAll("[data-save-prospect]").forEach(btn=>btn.addEventListener("click",()=>{
    const slug=btn.dataset.saveProspect;savePlan(slug,prospects[slug],"Public business listing · contact directly to confirm menu, price and availability");btn.textContent="Saved to plan";
  }));
  function filterDirectory(){
    const q=($("vendorSearch")?.value||"").toLowerCase().trim(), category=$("vendorFilter")?.value||"all";
    document.querySelectorAll("#publicVendorDirectory .shop-card").forEach(card=>{
      card.hidden=!!(q&&!card.dataset.vendorSearch.includes(q))||!!(category!=="all"&&card.dataset.vendorCategory!==category);
    });
    document.querySelectorAll("#liveVendorShops .shop-card").forEach(card=>{
      const text=card.textContent.toLowerCase();
      card.hidden=!!(q&&!text.includes(q))||!!(category!=="all"&&!text.includes(category.toLowerCase()));
    });
  }
  $("vendorSearch")?.addEventListener("input",filterDirectory);
  $("vendorFilter")?.addEventListener("change",filterDirectory);
  async function currentUser(){
    if(!db)return null;
    const {data:{user}}=await db.auth.getUser();return user;
  }
  async function addVendorInterest(vendorId,productId,kind){
    const user=await currentUser();if(!user)return;
    const {data:event}=await db.from("events").select("id").eq("status","published").order("starts_at").limit(1).maybeSingle();
    const {error}=await db.from("vendor_interests").upsert({vendor_id:vendorId,user_id:user.id,event_id:event?.id||null,interest_type:kind,product_id:productId||null},{onConflict:"vendor_id,user_id,event_id,interest_type,product_id"});
    if(error)throw error;
  }
  async function loadApprovedShops(){
    const target=$("liveVendorShops");if(!target)return;
    if(!db){target.innerHTML='<article class="shop-card shop-loading"><div class="shop-card-body"><strong>Live festival shops are not connected.</strong><p class="notice">The public business directory is available above. Connect the festival Supabase project to publish approved shops, current menu prices and online checkout.</p></div></article>';return;}
    try{
      const {data:vendors,error}=await db.from("vendors").select("id,business_name,slug,category,description,contact_phone,contact_email,website_url").eq("status","approved").order("business_name");
      if(error)throw error;
      if(!vendors?.length){target.innerHTML='<article class="shop-card shop-loading"><div class="shop-card-body"><strong>Festival vendor storefronts are opening.</strong><p class="notice">No vendor account has been approved for a live shop yet. Businesses can apply through the vendor portal.</p></div></article>';return;}
      const {data:products,error:productError}=await db.from("vendor_products").select("id,vendor_id,name,description,price_kobo,sale_price_kobo,promotion_label,image_url,is_available").in("vendor_id",vendors.map(v=>v.id)).eq("is_available",true).order("created_at",{ascending:false});
      if(productError)throw productError;
      target.innerHTML=vendors.map(v=>{
        const list=(products||[]).filter(p=>p.vendor_id===v.id);
        const menu=list.map(p=>{
          const price=p.sale_price_kobo?'<del>'+money(p.price_kobo)+'</del> <strong>'+money(p.sale_price_kobo)+'</strong>':'<strong>'+money(p.price_kobo)+'</strong>';
          return '<div class="live-menu-item"><span><b>'+escapeHtml(p.name)+'</b><small>'+escapeHtml(p.description||"")+'</small>'+(p.promotion_label?'<em>'+escapeHtml(p.promotion_label)+'</em>':"")+'</span>'+price+'<button type="button" data-save-product="'+p.id+'" data-vendor-id="'+v.id+'" data-vendor-name="'+escapeHtml(v.business_name)+'" data-product-name="'+escapeHtml(p.name)+'">Save</button><label>Qty <input type="number" min="1" max="20" value="1" data-qty="'+p.id+'"></label><button type="button" data-buy-product="'+p.id+'" data-vendor-id="'+v.id+'">Buy</button></div>';
        }).join("");
        return '<article class="shop-card" data-live-vendor="'+v.id+'"><div class="shop-cover shop-cover-wine"><span class="shop-cover-kicker">Festival-approved vendor</span><strong>'+escapeHtml(v.business_name)+'</strong><small>'+escapeHtml(v.category||"Food & drink")+'</small></div><div class="shop-card-body"><div class="shop-card-top"><span class="tag">Official festival shop</span><span class="shop-status">Approved</span></div><h3>'+escapeHtml(v.business_name)+'</h3><p>'+escapeHtml(v.description||"Festival food and drink vendor.")+'</p><div class="shop-menu"><b>Shop menu</b>'+(menu||'<p class="notice">Menu is being prepared. Contact the vendor for current dishes and prices.</p>')+'</div><p class="shop-contact">'+escapeHtml(v.contact_phone||"")+' '+(v.contact_email?"· "+escapeHtml(v.contact_email):"")+' '+(v.website_url?'· <a href="'+escapeHtml(v.website_url)+'" target="_blank" rel="noopener noreferrer">Website ↗</a>':"")+'</p><div class="shop-actions"><button class="btn outline" type="button" data-save-shop="'+v.id+'" data-shop-name="'+escapeHtml(v.business_name)+'">＋ Add shop to plan</button><button class="btn" type="button" data-open-booking="'+v.id+'">Advance event booking</button></div><div class="vendor-booking-wrap" id="booking-'+v.id+'" hidden><form class="vendor-booking-form" data-booking-form="'+v.id+'"><h4>Request an advance booking</h4><p class="notice">The vendor must confirm availability, quotation and deposit terms. This request is not a confirmed reservation.</p><label>Your name<input name="customer_name" required></label><label>Phone / WhatsApp<input name="phone" required></label><label>Event date<input name="event_date" type="date" required></label><label>Event type<input name="event_type" required placeholder="Wedding, birthday, corporate…"></label><label>Estimated guests<input name="guest_count" type="number" min="1" max="10000" required></label><label>Requirements<textarea name="service_request" placeholder="Menu, venue, service style, budget and special requests"></textarea></label><button class="btn" type="submit">Send booking request</button><p class="apf-message" aria-live="polite"></p></form></div></div></article>';
      }).join("");
      target.querySelectorAll("[data-save-shop]").forEach(btn=>btn.addEventListener("click",async()=>{
        try{await addVendorInterest(btn.dataset.saveShop,null,"shop");savePlan(btn.dataset.saveShop,btn.dataset.shopName,"Festival-approved shop");btn.textContent="Saved to plan";}catch(e){alert(e.message||"Could not save vendor interest");}
      }));
      target.querySelectorAll("[data-save-product]").forEach(btn=>btn.addEventListener("click",async()=>{
        try{await addVendorInterest(btn.dataset.vendorId,btn.dataset.saveProduct,"product");savePlan(btn.dataset.saveProduct,btn.dataset.productName,"From "+btn.dataset.vendorName);btn.textContent="Saved";}catch(e){alert(e.message||"Could not save dish");}
      }));
      target.querySelectorAll("[data-open-booking]").forEach(btn=>btn.addEventListener("click",()=>{const form=$("booking-"+btn.dataset.openBooking);form.hidden=!form.hidden;form.scrollIntoView({behavior:"smooth",block:"nearest"});}));
      target.querySelectorAll("[data-booking-form]").forEach(form=>form.addEventListener("submit",async e=>{
        e.preventDefault();const user=await currentUser();
        if(!user){$("apfNavAuth")?.click();const note=form.querySelector(".apf-message");note.textContent="Sign in first to send and track this booking request.";return;}
        const values=new FormData(form),submit=form.querySelector('button[type="submit"]');submit.disabled=true;
        try{
          const {error}=await db.from("vendor_booking_enquiries").insert({vendor_id:form.dataset.bookingForm,user_id:user.id,customer_name:values.get("customer_name"),phone:values.get("phone"),event_date:values.get("event_date"),event_type:values.get("event_type"),guest_count:Number(values.get("guest_count")),service_request:values.get("service_request")||null});
          if(error)throw error;
          form.querySelector(".apf-message").textContent="Booking enquiry sent. The vendor will contact you to confirm details and payment terms.";form.reset();
        }catch(err){form.querySelector(".apf-message").textContent=err.message||"Could not send booking request.";}
        finally{submit.disabled=false;}
      }));
      target.querySelectorAll("[data-buy-product]").forEach(btn=>btn.addEventListener("click",async()=>{
        const user=await currentUser();if(!user){$("apfNavAuth")?.click();alert("Sign in to place a paid order.");return;}
        const qty=Math.max(1,Math.min(20,Number(target.querySelector('[data-qty="'+btn.dataset.buyProduct+'"]')?.value||1)));
        btn.disabled=true;
        try{const {data,error}=await db.functions.invoke("create-vendor-product-checkout",{body:{vendor_id:btn.dataset.vendorId,items:[{product_id:btn.dataset.buyProduct,quantity:qty}],promo_code:btn.closest(".shop-card")?.querySelector("[data-promo-code]")?.value?.trim()||null}});if(error)throw error;if(!data?.authorization_url)throw new Error(data?.error||"Payment checkout unavailable");location.href=data.authorization_url;}
        catch(err){alert(err.message||"Could not start checkout.");btn.disabled=false;}
      }));
      filterDirectory();
    }catch(error){target.innerHTML='<article class="shop-card shop-loading"><div class="shop-card-body"><strong>Festival shops could not load.</strong><p class="notice">'+escapeHtml(error.message||"Database error")+'</p></div></article>';}
  }
  document.addEventListener("DOMContentLoaded",()=>{renderPlan();loadApprovedShops();});
})();