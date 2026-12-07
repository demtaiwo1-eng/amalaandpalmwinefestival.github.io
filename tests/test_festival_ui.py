import time
from pathlib import Path
from selenium import webdriver
from selenium.webdriver.common.by import By
from selenium.webdriver.chrome.options import Options
from selenium.webdriver.support.ui import WebDriverWait
from selenium.webdriver.support import expected_conditions as EC

options = Options()
options.add_argument("--headless=new")
options.add_argument("--no-sandbox")
options.add_argument("--disable-dev-shm-usage")
options.add_argument("--window-size=1440,1000")
options.set_capability("goog:loggingPrefs", {"browser": "ALL"})

driver = webdriver.Chrome(options=options)
try:
    driver.get("http://127.0.0.1:8000/")
    wait = WebDriverWait(driver, 20)
    wait.until(EC.presence_of_element_located((By.CSS_SELECTOR, ".hero h1")))
    assert "Amala" in driver.title
    assert driver.find_element(By.ID, "festival-overview").is_displayed()
    assert "13 December 2026" in driver.find_element(By.ID, "festival-overview").text
    assert driver.find_element(By.ID, "experience").is_displayed()
    cuisines = driver.find_element(By.ID, "cuisines")
    assert cuisines.is_displayed()
    cuisine_dropdown = driver.find_element(By.CSS_SELECTOR, ".cuisine-dropdown")
    driver.execute_script("arguments[0].open = true", cuisine_dropdown)
    assert all(country in cuisines.text for country in ["Nigeria", "Ghana", "Senegal", "North African", "Central African", "Southern Africa"])
    assert driver.find_element(By.ID, "program").is_displayed()
    marketplace = driver.find_element(By.ID, "vendors")
    assert not marketplace.is_displayed(), "Full vendor directory must stay off the landing page"
    nav_dropdown = driver.find_element(By.CSS_SELECTOR, ".nav-dropdown")
    driver.execute_script("arguments[0].open = true", nav_dropdown)
    marketplace_menu = driver.find_element(By.CSS_SELECTOR, ".menu-marketplace")
    driver.execute_script("arguments[0].open = true", marketplace_menu)
    marketplace_link = wait.until(EC.element_to_be_clickable((By.CSS_SELECTOR, ".menu-marketplace-content a[href='#vendors']")))
    marketplace_link.click()
    wait.until(EC.visibility_of_element_located((By.ID, "vendors")))
    assert driver.find_element(By.ID, "publicVendorDirectory").is_displayed()
    assert len(driver.find_elements(By.CSS_SELECTOR, "#publicVendorDirectory .shop-card")) >= 37
    assert "Gourmet Twist" in driver.find_element(By.ID, "publicVendorDirectory").text
    assert "Boomsky Smoothies" in driver.find_element(By.ID, "publicVendorDirectory").text
    assert "Beccah's Kitchen" in driver.find_element(By.ID, "publicVendorDirectory").text
    assert "UrbanCuisine Ltd" in driver.find_element(By.ID, "publicVendorDirectory").text
    assert "Nivep Catering Services" in driver.find_element(By.ID, "publicVendorDirectory").text
    assert driver.find_element(By.ID, "liveVendorShops").is_displayed()
    assert driver.find_element(By.ID, "festivalFoodPlan").is_displayed()
    assert driver.find_element(By.ID, "vendorSearch").is_displayed()
    driver.find_element(By.ID, "marketplaceClose").click()
    wait.until(lambda d: not d.find_element(By.ID, "vendors").is_displayed())
    assert not driver.find_element(By.ID, "vendors").is_displayed()

    assert driver.find_element(By.ID, "tickets").is_displayed()
    assert driver.find_element(By.ID, "portals").is_displayed()
    assert driver.find_element(By.ID, "news").is_displayed()
    partners = driver.find_element(By.ID, "partners")
    assert partners.is_displayed()
    assert "Eko Tourism Foundation" in partners.text
    assert "Meet the vendor community" in partners.text
    assert "Chief Olorogun Adodo" in partners.text
    assert "not labelled as a paid sponsorship" in partners.text
    assert driver.find_element(By.CSS_SELECTOR, '.sponsor-invite a[href*="instagram.com/amala_and_palmwine_festival"]')
    assert len(driver.find_elements(By.CSS_SELECTOR, "#festivalNewsGrid .instagram-source-card")) >= 4
    instagram_rail = driver.find_element(By.ID, "festivalNewsGrid")
    assert instagram_rail.get_attribute("role") == "region"
    rail_metrics = driver.execute_script("""
      const rail = arguments[0], cards = [...rail.querySelectorAll('.instagram-source-card')];
      return {overflow: rail.scrollWidth > rail.clientWidth,
              horizontal: getComputedStyle(rail).overflowX,
              cardCount: cards.length,
              cardWidth: cards[0]?.getBoundingClientRect().width || 0,
              railWidth: rail.clientWidth};
    """, instagram_rail)
    assert rail_metrics["overflow"], f"Instagram cards should scroll horizontally: {rail_metrics}"
    assert rail_metrics["horizontal"] in ("auto", "scroll"), rail_metrics
    assert rail_metrics["cardCount"] >= 4 and rail_metrics["cardWidth"] > 250, rail_metrics
    assert len(driver.find_elements(By.CSS_SELECTOR, ".apf-instagram-embed")) >= 5
    assert "DgczMJ4oM9F" in driver.page_source
    assert "DgkDprhCIxA" in driver.page_source
    assert "DgnLzikCMX7" in driver.page_source
    assert driver.find_element(By.ID, "festivalCommunityStories")
    driver.execute_script("arguments[0].open = true", nav_dropdown)
    assert driver.find_element(By.CSS_SELECTOR, ".nav-dropdown-menu a[href='#news']").is_displayed()
    assert len(driver.find_elements(By.CSS_SELECTOR, ".cuisine-grid .cuisine-card")) >= 6
    portal_dropdown = driver.find_element(By.CSS_SELECTOR, ".portal-dropdown")
    driver.execute_script("arguments[0].open = true", portal_dropdown)
    driver.execute_script("arguments[0].open = false; arguments[1].open = false", nav_dropdown, cuisine_dropdown)
    audio = driver.find_element(By.ID, "festivalAudio")
    assert driver.execute_script("return arguments[0].loop", audio)
    audio_src = audio.get_attribute("src")
    assert audio_src.startswith("https://raw.githubusercontent.com/demtaiwo1-eng/amalaandpalmwinefestival/main/")
    assert "A%26PF%5B1%5D.mp3" in audio_src
    WebDriverWait(driver, 20).until(lambda d: d.execute_script(
        "const a=document.getElementById('festivalAudio'); return !!a && a.readyState >= 1 && Number.isFinite(a.duration) && a.duration > 0"
    ))
    assert driver.find_element(By.ID, "musicButton").is_displayed()
    stop_button = driver.find_element(By.ID, "musicStop")
    assert stop_button.is_displayed()
    assert stop_button.get_attribute("aria-label") == "Stop Wale Waves music"
    experience_source = Path("assets/festival-experience.js").read_text(encoding="utf-8")
    assert 'stop.addEventListener("click"' in experience_source
    assert 'audio.currentTime = 0' in experience_source

    # Marketing source and social import must remain Instagram-only.
    app_source = Path("assets/app.js").read_text(encoding="utf-8")
    oauth_callback = Path("supabase/functions/social-oauth-callback/index.ts").read_text(encoding="utf-8")
    # Feature-contract checks for the guest → vendor → finance workflow.
    assert 'food-passport-qr' in app_source and 'scan-food-passport' in app_source
    assert 'redeem_festival_reward' in app_source and 'request_festival_refund' in app_source
    assert 'process-payment-refund' in app_source and 'dispatch-festival-notifications' in app_source
    assert app_source.count('client.functions.invoke("dispatch-festival-notifications"') == 1  # organizer-only manual action
    assert 'apfStartPassportCamera' in app_source
    assert Path("supabase/migrations/202612071800_food_passport_rewards_refunds_notifications.sql").exists()
    assert Path("supabase/migrations/202612071801_notification_and_refund_permission_hardening.sql").exists()
    assert Path("supabase/migrations/202612071802_food_passport_stamp_notifications.sql").exists()
    assert Path("supabase/functions/food-passport-qr/index.ts").exists()
    assert Path("supabase/functions/scan-food-passport/index.ts").exists()
    assert Path("supabase/functions/process-payment-refund/index.ts").exists()
    assert Path("supabase/functions/dispatch-festival-notifications/index.ts").exists()
    refund_source = Path("supabase/functions/process-payment-refund/index.ts").read_text(encoding="utf-8")
    webhook_source = Path("supabase/functions/paystack-webhook/index.ts").read_text(encoding="utf-8")
    assert 'finance.refund' in refund_source
    assert 'FESTIVAL_CHECKOUTS_ENABLED' in Path('supabase/functions/create-ticket-checkout/index.ts').read_text(encoding='utf-8')
    assert 'FESTIVAL_CHECKOUTS_ENABLED' in Path('supabase/functions/create-vendor-enrollment-checkout/index.ts').read_text(encoding='utf-8')
    assert 'FESTIVAL_CHECKOUTS_ENABLED' in Path('supabase/functions/create-vendor-product-checkout/index.ts').read_text(encoding='utf-8')
    assert 'FESTIVAL_REFUNDS_ENABLED' in refund_source
    assert 'FESTIVAL_EMAIL_DELIVERY_ENABLED' in Path('supabase/functions/dispatch-festival-notifications/index.ts').read_text(encoding='utf-8')
    for function_name in ['create-ticket-checkout','create-vendor-enrollment-checkout','create-vendor-product-checkout','process-payment-refund','dispatch-festival-notifications']:
        assert 'const ACTIVATION_HOLD = true' in Path(f'supabase/functions/{function_name}/index.ts').read_text(encoding='utf-8')
    assert 'const ACTIVATION_HOLD = true' in app_source
    assert 'festival_team_members' in app_source and 'festival_team_invites' in app_source
    assert 'apfTeamInviteForm' in app_source and 'apfCentralPromotions' in app_source
    assert 'vendors.review' in app_source and 'promotions.manage' in app_source
    assert 'function guestPortal' in app_source and 'function vendorPortal' in app_source and 'function organizerPortal' in app_source
    assert "festival_wallets" in app_source and "festival_wallet_topups" in app_source
    assert "festival-wallet-receipts" in app_source and "review_festival_wallet_topup" in app_source
    assert "apfWalletPayForm" in app_source and "create_festival_wallet_payment" in app_source
    assert "apfVendorWalletRedeemForm" in app_source and "redeem_festival_wallet_payment" in app_source
    assert "apfVendorWalletCamera" not in app_source or "apfVendorStartWalletCamera" in app_source
    assert "apfArtistTipForm" in app_source and "tip_festival_performer" in app_source
    assert "apfVendorWalletOps" in app_source and "festival_wallet_vendor_balances" in app_source
    assert "performerWalletPortal" in app_source and "festival_wallet_artist_tips" in app_source
    wallet_migration = Path("supabase/migrations/202612071805_festival_wallet_manual_topups.sql").read_text(encoding="utf-8")
    circulation_migration = Path("supabase/migrations/202612072030_festival_wallet_circulation.sql").read_text(encoding="utf-8")
    assert "private.tip_festival_performer" in circulation_migration
    assert "private.redeem_festival_wallet_payment" in wallet_migration
    assert "'artist_tip'" in wallet_migration  # Performer tips must be accepted by the wallet ledger constraint
    assert "vendor owners read their wallet payments" in circulation_migration
    assert "apfWalletTopupForm" in app_source and "apfWalletReceivingForm" in app_source
    assert "private.review_festival_wallet_topup" in wallet_migration and "finance.refund" in wallet_migration
    assert "festival_wallet_ledger" in wallet_migration and "balance_kobo" in wallet_migration
    assert "private.has_permission('finance.read')" in wallet_migration  # Finance readers can view wallet and settlement reports
    assert "read own or finance wallet receipts" in wallet_migration and "private.has_permission('finance.read')" in wallet_migration
    private_security = Path("supabase/migrations/202612072033_private_oauth_storage_rls.sql").read_text(encoding="utf-8")
    assert private_security.count("enable row level security") == 2
    assert "revoke all on table private.social_tokens" in private_security
    assert "revoke all on table private.oauth_states" in private_security
    assert "alter table private.social_tokens enable row level security" in Path("supabase/schema.sql").read_text(encoding="utf-8")
    assert "alter table private.oauth_states enable row level security" in Path("supabase/schema.sql").read_text(encoding="utf-8")
    assert 'href="#vendors">Open food marketplace' not in Path("index.html").read_text(encoding="utf-8")
    home_source = Path("index.html").read_text(encoding="utf-8")
    marketplace_source = Path("assets/marketplace.js").read_text(encoding="utf-8")
    style_source = Path("assets/app.css").read_text(encoding="utf-8")
    assert 'class="partner-marquee"' in home_source
    assert "Eko Tourism Foundation" in home_source and "OFFICIAL ENDORSEMENT" in home_source
    assert "partner-showcase-scroll" in style_source and "prefers-reduced-motion:reduce" in style_source
    assert "vendorPortalLink" in marketplace_source and 'window.openPortal("vendor")' in marketplace_source
    assert 'items:vendor_order_items(quantity,unit_price_kobo,line_total_kobo,product:vendor_products(name))' in app_source
    assert 'vendor:vendors(business_name)' in app_source
    assert 'Order #' in app_source and 'Fulfilment:' in app_source
    assert 'refund.processed' in webhook_source and 'refund.failed' in webhook_source
    assert 'passport_stamp_awarded:true' in Path("supabase/functions/scan-ticket/index.ts").read_text(encoding="utf-8")
    assert "Connect Instagram</button>" in app_source
    # Vendor Food Passport scanner must render during portal load, not only after clicking social-connect.
    connect_handler = app_source.index('$("apfConnectInstagram")?.addEventListener("click"')
    scanner_markup = app_source.index("Food Passport vendor scanner", connect_handler)
    assert 'External Instagram connection is not being activated during development.' in app_source
    assert 'create-vendor-enrollment-checkout' in app_source
    assert 'create-vendor-product-checkout' in app_source
    assert 'Vendor package checkout is on hold.' in app_source
    assert 'Marketplace checkout is on hold.' in app_source
    assert scanner_markup > connect_handler
    assert app_source.index('    });', connect_handler) < scanner_markup
    assert "Connect Instagram / Facebook" not in app_source
    assert '.eq("provider","instagram")' in app_source
    assert 'provider:"instagram"' in oauth_callback
    assert 'await save("facebook"' not in oauth_callback

    if not driver.execute_script("return !!window.APF"):
        print("Browser console:", driver.get_log("browser"))
        raise AssertionError("Festival app.js did not initialize")

    # Guest and organizer portals must require the correct authenticated account before exposing private data.
    driver.execute_script("openPortal('guest')")
    wait.until(EC.visibility_of_element_located((By.ID, "apfAuthModal")))
    assert driver.find_element(By.ID, "apfAuthTitle").text == "Create your festival account"
    driver.find_element(By.CSS_SELECTOR, "#apfAuthModal .apf-close").click()
    driver.execute_script("closePortal()")

    driver.execute_script("openPortal('organizer')")
    wait.until(EC.visibility_of_element_located((By.ID, "apfAuthModal")))
    assert driver.find_element(By.ID, "apfAuthTitle").text == "Welcome back"
    driver.find_element(By.CSS_SELECTOR, "#apfAuthModal .apf-close").click()
    driver.execute_script("closePortal()")

    vendor_portal_button = driver.find_element(By.CSS_SELECTOR, "button[onclick*=vendor]")
    driver.execute_script("arguments[0].scrollIntoView({block: 'center'}); arguments[0].click();", vendor_portal_button)
    vendor_category = wait.until(EC.presence_of_element_located((By.CSS_SELECTOR, "#vendorForm select")))
    categories = [option.text for option in vendor_category.find_elements(By.TAG_NAME, "option")]
    assert "Nigerian cuisine & local dishes" in categories and "West African cuisine" in categories
    assert "Non-alcoholic beverages & mocktails" in categories
    assert "Fashion, textiles & accessories" in categories
    assert "Sponsors & corporate partners" in categories
    auth_modal = driver.find_element(By.ID, "apfAuthModal")
    if not auth_modal.is_displayed():
        auth = wait.until(EC.element_to_be_clickable((By.ID, "apfNavAuth")))
        auth.click()
    wait.until(EC.visibility_of_element_located((By.ID, "apfAuthModal")))
    assert driver.find_element(By.ID, "apfAuthTitle").text

    driver.find_element(By.CSS_SELECTOR, "#apfAuthModal .apf-close").click()
    driver.execute_script("closePortal()")

    # Marketplace's Vendor portal action must close the overlay and open the actual vendor workspace.
    marketplace_trigger = driver.find_element(By.CSS_SELECTOR, 'a[href="#vendors"]')
    driver.execute_script("arguments[0].click();", marketplace_trigger)
    wait.until(lambda d: "is-open" in d.find_element(By.ID, "vendors").get_attribute("class"))
    driver.find_element(By.CSS_SELECTOR, '#vendors .marketplace-overlay-actions a[href="#portals"]').click()
    wait.until(EC.visibility_of_element_located((By.ID, "apfAuthModal")))
    assert driver.find_element(By.ID, "apfAuthTitle").text == "Create your festival account"
    driver.find_element(By.CSS_SELECTOR, "#apfAuthModal .apf-close").click()
    driver.execute_script("closePortal()")
    driver.execute_script("arguments[0].open = false", portal_dropdown)
    driver.set_window_size(390, 844)
    time.sleep(0.5)
    overflow = driver.execute_script("return document.documentElement.scrollWidth > window.innerWidth + 2")
    if overflow:
        offenders = driver.execute_script("return [...document.querySelectorAll('body *')].map(e => ({tag:e.tagName, id:e.id, cls:String(e.className).slice(0,90), left:Math.round(e.getBoundingClientRect().left), right:Math.round(e.getBoundingClientRect().right), width:Math.round(e.getBoundingClientRect().width), scroll:e.scrollWidth})).filter(e => e.right > window.innerWidth + 1 || e.left < -1).slice(0,35)")
        print("Mobile overflow offenders:", offenders)
    assert not overflow, "Mobile layout has horizontal overflow"

    print("PASS: official Instagram embeds, editorial news surface, dropdown navigation, Wale Waves repeat player, portals, account modal and mobile layout")
finally:
    driver.quit()
