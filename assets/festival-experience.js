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

  document.addEventListener("DOMContentLoaded", () => {
    initMusic();
    loadFestivalNews();
  });
  window.refreshFestivalNews = loadFestivalNews;
})();