(() => {
  const announce = (message) => {
    let status = document.getElementById("apfPwaStatus");
    if (!status) {
      status = document.createElement("p");
      status.id = "apfPwaStatus";
      status.className = "apf-pwa-status";
      status.setAttribute("role", "status");
      status.setAttribute("aria-live", "polite");
      document.body.append(status);
    }
    status.textContent = message;
    status.hidden = false;
    window.setTimeout(() => { status.hidden = true; }, 4500);
  };

  if ("serviceWorker" in navigator && location.protocol.startsWith("http")) {
    window.addEventListener("load", () => {
      navigator.serviceWorker.register("./sw.js", { scope: "./" })
        .catch(() => announce("Offline support could not be enabled on this visit."));
    });
  }

  let installPrompt = null;
  const nav = document.querySelector(".nav");
  const installButton = document.createElement("button");
  installButton.type = "button";
  installButton.className = "apf-install-button";
  installButton.textContent = "Install app";
  installButton.setAttribute("aria-label", "Install the Amala and Palmwine Festival app");
  installButton.hidden = true;
  if (nav) nav.append(installButton);

  window.addEventListener("beforeinstallprompt", (event) => {
    event.preventDefault();
    installPrompt = event;
    installButton.hidden = false;
  });
  installButton.addEventListener("click", async () => {
    if (!installPrompt) return;
    installButton.disabled = true;
    try {
      await installPrompt.prompt();
      const choice = await installPrompt.userChoice;
      if (choice?.outcome === "accepted") announce("Festival app installation started.");
    } finally {
      installPrompt = null;
      installButton.hidden = true;
      installButton.disabled = false;
    }
  });
  window.addEventListener("appinstalled", () => {
    installPrompt = null;
    installButton.hidden = true;
    announce("Festival app installed successfully.");
  });
})();
