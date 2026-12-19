// Saudi Sicli PWA: service-worker registration + install help.
// Design is untouched; this only adds a small dismissible install banner
// on mobile when the app is not already installed.
(function () {
  if ("serviceWorker" in navigator) {
    window.addEventListener("load", function () {
      navigator.serviceWorker.register("/sw.js", { scope: "/" }).catch(function () {});
    });
  }

  var standalone =
    window.matchMedia("(display-mode: standalone)").matches ||
    window.navigator.standalone === true;
  if (standalone) return;
  try {
    if (localStorage.getItem("sicli-pwa-install-dismissed") === "1") return;
  } catch (e) {}

  var isIOS = /iphone|ipad|ipod/i.test(navigator.userAgent);
  var deferredPrompt = null;

  function showBanner(actionLabel, onAction) {
    if (document.getElementById("sicli-pwa-install")) return;
    var ar = (document.documentElement.lang || "ar").indexOf("ar") === 0;
    var bar = document.createElement("div");
    bar.id = "sicli-pwa-install";
    bar.setAttribute("dir", ar ? "rtl" : "ltr");
    bar.style.cssText =
      "position:fixed;inset-inline:12px;bottom:12px;z-index:9999;background:#111827;color:#fff;" +
      "border-radius:14px;padding:12px 14px;display:flex;gap:10px;align-items:center;" +
      "box-shadow:0 10px 30px rgba(0,0,0,.35);font-family:system-ui,sans-serif";
    var text = document.createElement("div");
    text.style.cssText = "flex:1;font-size:14px;line-height:1.5";
    text.textContent = ar
      ? "ثبّت تطبيق سيكلي السعودية على جوالك للوصول السريع"
      : "Install the Saudi Sicli app on your phone for quick access";
    var btn = document.createElement("button");
    btn.type = "button";
    btn.textContent = actionLabel;
    btn.style.cssText =
      "background:#dc2626;color:#fff;border:0;border-radius:10px;padding:9px 16px;" +
      "font-weight:700;font-size:14px;cursor:pointer;white-space:nowrap";
    btn.addEventListener("click", function () { onAction(bar, ar); });
    var close = document.createElement("button");
    close.type = "button";
    close.setAttribute("aria-label", ar ? "إغلاق" : "Dismiss");
    close.textContent = "×";
    close.style.cssText =
      "background:transparent;color:#d1d5db;border:0;font-size:20px;cursor:pointer;padding:2px 6px";
    close.addEventListener("click", function () {
      try { localStorage.setItem("sicli-pwa-install-dismissed", "1"); } catch (e) {}
      bar.remove();
    });
    bar.appendChild(text);
    bar.appendChild(btn);
    bar.appendChild(close);
    document.body.appendChild(bar);
  }

  // Android / Chromium: native install prompt.
  window.addEventListener("beforeinstallprompt", function (event) {
    event.preventDefault();
    deferredPrompt = event;
    var ar = (document.documentElement.lang || "ar").indexOf("ar") === 0;
    showBanner(ar ? "تثبيت التطبيق" : "Install app", function (bar) {
      if (!deferredPrompt) return;
      deferredPrompt.prompt();
      deferredPrompt.userChoice.then(function () {
        deferredPrompt = null;
        bar.remove();
      });
    });
  });

  // iOS Safari has no install prompt: show Add-to-Home-Screen help.
  if (isIOS) {
    window.addEventListener("load", function () {
      setTimeout(function () {
        var ar = (document.documentElement.lang || "ar").indexOf("ar") === 0;
        showBanner(ar ? "طريقة التثبيت" : "How to install", function (bar, isAr) {
          bar.firstChild.textContent = isAr
            ? "اضغط زر المشاركة في Safari ثم «إضافة إلى الشاشة الرئيسية»"
            : "Tap Share in Safari, then “Add to Home Screen”";
        });
      }, 2500);
    });
  }

  window.addEventListener("appinstalled", function () {
    var bar = document.getElementById("sicli-pwa-install");
    if (bar) bar.remove();
  });
})();
