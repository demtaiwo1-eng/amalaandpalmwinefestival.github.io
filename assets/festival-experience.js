(() => {
  const $ = (id) => document.getElementById(id);
  const escapeHtml = (value) => String(value ?? "").replace(/[&<>"']/g, (c) => ({
    "&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"
  }[c]));
  const formatTime = (seconds) => {
    if (!Number.isFinite(seconds) || seconds < 0) return "0:00";
    const mins = Math.floor(seconds / 60);
    const secs = Math.floor(seconds % 60);
    return mins + ":" + String(secs).padStart(2, "0");
  };

  function initMusic() {
    const audio = $("festivalAudio");
    const play = $("musicButton");
    const stop = $("musicStop");
    const label = $("musicLabel");
    const extra = $("musicExtra");
    const expand = $("musicExpand");
    if (!audio || !play || !label) return;
    audio.loop = true;
    let savedVolume = NaN;
    try { savedVolume = Number(localStorage.getItem("apf-music-volume")); } catch { /* Storage is optional. */ }
    audio.volume = Number.isFinite(savedVolume) && savedVolume >= 0 && savedVolume <= 1 ? savedVolume : 0.35;
    const volume = $("musicVolume");
    if (volume) volume.value = String(audio.volume);
    const current = $("musicCurrent"), duration = $("musicDuration"), seek = $("musicSeek");
    const setPlaying = (isPlaying) => {
      play.textContent = isPlaying ? "Ⅱ" : "▶";
      play.setAttribute("aria-label", isPlaying ? "Pause Wale Waves music" : "Play Wale Waves music");
      label.textContent = isPlaying ? "Wale Waves · Playing · Repeat on" : "Festival soundtrack · Repeat on";
    };
    play.addEventListener("click", async () => {
      if (audio.paused) {
        try { await audio.play(); }
        catch { label.textContent = "Music unavailable — tap to retry"; }
      } else audio.pause();
    });
    if (stop) stop.addEventListener("click", () => {
      audio.pause();
      try { audio.currentTime = 0; } catch { /* Metadata may not have loaded yet. */ }
      setPlaying(false);
      if (label) label.textContent = "Wale Waves · Stopped · Repeat on";
      if (current) current.textContent = "0:00";
      if (seek) seek.value = "0";
    });
    audio.addEventListener("play", () => setPlaying(true));
    audio.addEventListener("pause", () => setPlaying(false));
    audio.addEventListener("error", () => { label.textContent = "Could not load Wale Waves audio"; });
    audio.addEventListener("loadedmetadata", () => {
      if (duration) duration.textContent = formatTime(audio.duration);
      if (seek) seek.max = String(Math.floor(audio.duration || 0));
    });
    audio.addEventListener("timeupdate", () => {
      if (current) current.textContent = formatTime(audio.currentTime);
      if (seek) seek.value = String(Math.floor(audio.currentTime));
    });
    if (seek) seek.addEventListener("input", () => { audio.currentTime = Number(seek.value); });
    if (volume) volume.addEventListener("input", () => {
      audio.volume = Number(volume.value);
      try { localStorage.setItem("apf-music-volume", String(audio.volume)); } catch { /* Storage is optional. */ }
    });
    if (expand && extra) expand.addEventListener("click", () => {
      extra.hidden = !extra.hidden;
      expand.textContent = extra.hidden ? "⌃" : "⌄";
      expand.setAttribute("aria-label", extra.hidden ? "Show music controls" : "Hide music controls");
    });
  }

  function instagramUrl(value) {
    try {
      const url = new URL(value);
      return url.protocol === "https:" && (url.hostname === "instagram.com" || url.hostname.endsWith(".instagram.com"));
    } catch { return false; }
  }

  function renderStory(story) {
    const image = story.cover_image_url && story.image_rights_confirmed
      ? '<img class="news-image" loading="lazy" src="' + escapeHtml(story.cover_image_url) + '" alt="' + escapeHtml(story.subject) + '">'
      : '<div class="news-art news-art-africa" aria-hidden="true">✦</div>';
    const source = instagramUrl(story.instagram_permalink)
      ? '<a class="news-link" href="' + escapeHtml(story.instagram_permalink) + '" target="_blank" rel="noopener noreferrer">View original Instagram post ↗</a>'
      : "";
    const section = ["experience","cuisines","program","vendors","tickets","portals"].includes(story.related_section) ? story.related_section : "experience";
    return '<article class="news-card">' + image +
      '<div class="news-card-body"><span class="tag">' + escapeHtml(story.category || "highlight") + '</span>' +
      '<h3>' + escapeHtml(story.headline) + '</h3><p>' + escapeHtml(story.summary) + '</p>' +
      '<details class="news-story-more"><summary>Read the full highlight</summary><p>' + escapeHtml(story.story_body) + '</p><p><strong>Featured subject:</strong> ' + escapeHtml(story.subject) + '</p></details>' +
      source + '<a class="news-link" href="#' + section + '">Explore more festival information ↗</a></div></article>';
  }

  async function loadFestivalNews() {
    const grid = $("festivalCommunityStories");
    const cfg = window.APF_CONFIG || {};
    if (!grid || !window.supabase?.createClient || !/^https:\/\//.test(cfg.supabaseUrl || "") || !cfg.supabasePublishableKey) return;
    try {
      const client = window.supabase.createClient(cfg.supabaseUrl, cfg.supabasePublishableKey);
      const { data, error } = await client.from("festival_stories")
        .select("id,headline,summary,story_body,subject,category,instagram_permalink,instagram_handle,cover_image_url,image_rights_confirmed,related_section,published_at")
        .eq("is_published", true).order("published_at", { ascending: false }).limit(6);
      if (error || !data?.length) return;
      grid.innerHTML = data.map(renderStory).join("");
    } catch { /* Keep the editorial fallback visible while the database is offline. */ }
  }


  const foodPlates = [
    {name:"Amala, gbegiri & ewedu",region:"South-West Nigeria",note:"Soft amala with bean soup, ewedu, pepper stew and assorted meat.",image:"https://upload.wikimedia.org/wikipedia/commons/1/1b/Amala_and_Gbegiri_with_Ewedu_soup.jpg",credit:"Bukky658 · CC BY-SA 4.0",source:"https://commons.wikimedia.org/wiki/File:Amala_and_Gbegiri_with_Ewedu_soup.jpg"},
    {name:"Jollof rice & chicken",region:"Nigeria",note:"Party-style tomato rice served with chicken.",image:"https://upload.wikimedia.org/wikipedia/commons/thumb/f/f4/A_plate_of_jollof_rice_and_chicken.jpg/960px-A_plate_of_jollof_rice_and_chicken.jpg",credit:"Obaniyi covenant · CC BY-SA 4.0",source:"https://commons.wikimedia.org/wiki/File:A_plate_of_jollof_rice_and_chicken.jpg"},
    {name:"Egusi & pounded yam",region:"Nigeria",note:"Rich melon-seed soup with leafy vegetables and pounded yam.",image:"https://upload.wikimedia.org/wikipedia/commons/c/c1/Plates_of_Egusi_Soup_with_vegetables_and_wrapped_Pounded_Yam.jpg",credit:"James Moore200 · CC BY-SA 4.0",source:"https://commons.wikimedia.org/wiki/File:Plates_of_Egusi_Soup_with_vegetables_and_wrapped_Pounded_Yam.jpg"},
    {name:"Ofada rice & ayamase",region:"Yoruba cuisine",note:"Local rice with a bold pepper sauce, traditionally served on a leaf.",image:"https://upload.wikimedia.org/wikipedia/commons/3/3d/Ofada_Rice_and_stew_on_leaf.jpg",credit:"Bukky658 · CC BY-SA 4.0",source:"https://commons.wikimedia.org/wiki/File:Ofada_Rice_and_stew_on_leaf.jpg"},
    {name:"Waakye",region:"Ghana · West Africa",note:"Rice and beans with gari and fresh accompaniments.",image:"https://upload.wikimedia.org/wikipedia/commons/3/34/Waakye.jpg",credit:"Kwabena · CC BY 3.0",source:"https://commons.wikimedia.org/wiki/File:Waakye.jpg"},
    {name:"Moi moi",region:"Nigeria",note:"Steamed bean pudding, a favourite side for rice and a meal on its own.",image:"https://upload.wikimedia.org/wikipedia/commons/thumb/7/7a/Moi_moi.jpg/768px-Moi_moi.jpg",credit:"Daniel Paullll · CC BY-SA 4.0",source:"https://commons.wikimedia.org/wiki/File:Moi_moi.jpg"},
    {name:"Small chops platter",region:"Nigerian party favourite",note:"Puff-puff, samosa, spring rolls and savoury bites for sharing.",image:"https://commons.wikimedia.org/wiki/Special:FilePath/A_plate_of_small_chops.jpg",credit:"TessiDon · CC BY-SA 4.0",source:"https://commons.wikimedia.org/wiki/File:A_plate_of_small_chops.jpg"},
    {name:"Banku & tilapia",region:"Ghana · West Africa",note:"Fermented corn-and-cassava dough served with grilled tilapia and pepper sauce.",image:"https://commons.wikimedia.org/wiki/Special:FilePath/Banku_with_Tilapia.jpg",credit:"Abdul-Rauf Moshie · CC BY-SA 4.0",source:"https://commons.wikimedia.org/wiki/File:Banku_with_Tilapia.jpg"},
    {name:"Suya skewers",region:"Northern Nigeria",note:"Smoky grilled beef coated in a fragrant yaji spice blend.",image:"https://commons.wikimedia.org/wiki/Special:FilePath/Suya_1.jpg",credit:"Obasi Ogbeyialu Precious · Wikimedia Commons",source:"https://commons.wikimedia.org/wiki/File:Suya_1.jpg"}
  ];

  function initFoodGallery() {
    const section = $("experience");
    if (!section || section.dataset.foodGalleryReady === "true") return;
    const oldCards = section.querySelector(".cards");
    if (!oldCards) return;
    section.dataset.foodGalleryReady = "true";
    section.classList.add("food-experience-section");
    const gallery = document.createElement("div");
    gallery.className = "food-plate-grid";
    gallery.setAttribute("aria-label", "Photographs of Nigerian and African festival dishes");
    gallery.innerHTML = foodPlates.map((dish, index) =>
      '<article class="food-plate-card">' +
        '<a class="food-plate-photo" href="' + escapeHtml(dish.source) + '" target="_blank" rel="noopener noreferrer" aria-label="View photo source for ' + escapeHtml(dish.name) + '">' +
          '<img src="' + escapeHtml(dish.image) + '" alt="' + escapeHtml(dish.name) + ' served ready to eat" loading="lazy" decoding="async">' +
          '<span class="food-photo-number">' + String(index + 1).padStart(2, "0") + '</span>' +
        '</a>' +
        '<div class="food-plate-copy"><span class="food-plate-region">' + escapeHtml(dish.region) + '</span>' +
          '<h3>' + escapeHtml(dish.name) + '</h3><p>' + escapeHtml(dish.note) + '</p>' +
          '<a class="food-photo-credit" href="' + escapeHtml(dish.source) + '" target="_blank" rel="noopener noreferrer">Photo credit: ' + escapeHtml(dish.credit) + ' ↗</a>' +
        '</div></article>'
    ).join("");
    const intro = section.querySelector(".section-head");
    if (intro) {
      const note = document.createElement("p");
      note.className = "food-gallery-note";
      note.textContent = "A visual tasting tour of real dishes photographed as they are served. These are food-culture examples, not a promise that every dish or pictured plate will be available from a confirmed festival stall.";
      intro.insertAdjacentElement("afterend", note);
    }
    oldCards.replaceWith(gallery);
    const style = document.createElement("style");
    style.id = "apf-food-plate-styles";
    style.textContent = `
      .food-experience-section{background:linear-gradient(180deg,#fffdf8 0%,#fff6e7 100%)}
      .food-gallery-note{max-width:820px;margin:-8px 0 25px;color:var(--muted);font-size:13px;line-height:1.7}
      .food-plate-grid{display:grid;grid-template-columns:repeat(3,minmax(0,1fr));gap:20px}
      .food-plate-card{min-width:0;overflow:hidden;background:#fff;border:1px solid var(--line);border-radius:22px;box-shadow:var(--shadow);transition:transform .22s ease,box-shadow .22s ease}
      .food-plate-card:hover{transform:translateY(-4px);box-shadow:0 22px 55px #391b1124}
      .food-plate-photo{position:relative;display:block;height:255px;overflow:hidden;background:#eadbc9}
      .food-plate-photo img{display:block;width:100%;height:100%;object-fit:cover;transition:transform .45s ease}
      .food-plate-card:hover .food-plate-photo img{transform:scale(1.045)}
      .food-photo-number{position:absolute;left:14px;top:14px;display:grid;place-items:center;width:36px;height:36px;border-radius:50%;background:#421810e8;color:#ffe3aa;font:700 13px Georgia,serif;border:1px solid #f2b54480}
      .food-plate-copy{padding:18px 19px 20px}
      .food-plate-region{font-size:10px;letter-spacing:.13em;text-transform:uppercase;font-weight:900;color:#b45b2d}
      .food-plate-copy h3{font:700 23px/1.08 Georgia,serif;color:var(--wine);margin:9px 0}
      .food-plate-copy p{font-size:13px;line-height:1.65;color:var(--muted);margin:0 0 13px}
      .food-photo-credit{display:inline-block;font-size:10px;line-height:1.45;color:#826b58;text-decoration:underline;text-underline-offset:3px}
      @media(max-width:850px){.food-plate-grid{grid-template-columns:repeat(2,minmax(0,1fr))}.food-plate-photo{height:230px}}
      @media(max-width:560px){.food-plate-grid{grid-template-columns:1fr;gap:15px}.food-plate-photo{height:260px}.food-plate-copy{padding:16px}.food-plate-copy h3{font-size:22px}}
      @media(prefers-reduced-motion:reduce){.food-plate-card,.food-plate-photo img{transition:none}.food-plate-card:hover{transform:none}}
    `;
    document.head.appendChild(style);
    gallery.querySelectorAll("img").forEach((img) => {
      img.addEventListener("error", () => {
        img.closest(".food-plate-photo")?.classList.add("food-image-unavailable");
        img.alt = img.alt + " (photo source temporarily unavailable)";
      }, { once: true });
    });
  }

  document.addEventListener("DOMContentLoaded", () => {
    initFoodGallery();
    initMusic();
    loadFestivalNews();
  });
  window.refreshFestivalNews = loadFestivalNews;
})();