(() => {
  const processEmbeds = () => {
    try { window.instgrm?.Embeds?.process?.(); } catch (_) { /* Instagram may be blocked by privacy tools. */ }
  };
  const loadInstagram = () => {
    if (window.instgrm?.Embeds?.process) { processEmbeds(); return; }
    let script = document.querySelector("script[data-apf-instagram-embed]");
    if (script) { script.addEventListener("load", processEmbeds, { once: true }); return; }
    script = document.createElement("script");
    script.async = true;
    script.src = "https://www.instagram.com/embed.js";
    script.dataset.apfInstagramEmbed = "true";
    script.onload = processEmbeds;
    script.onerror = () => document.documentElement.classList.add("instagram-embed-unavailable");
    document.body.appendChild(script);
  };
  if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", loadInstagram, { once: true });
  else loadInstagram();
})();