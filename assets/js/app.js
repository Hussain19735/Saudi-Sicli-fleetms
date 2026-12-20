import "./pwa"
// If you want to use Phoenix channels, run `mix help phx.gen.channel`
// to get started and then uncomment the line below.
// import "./user_socket.js"

// You can include dependencies in two ways.
//
// The simplest option is to put them in assets/vendor and
// import them using relative paths:
//
//     import "../vendor/some-package.js"
//
// Alternatively, you can `npm install some-package --prefix assets` and import
// them using a path starting with the package name:
//
//     import "some-package"
//

// Include phoenix_html to handle method=PUT/DELETE in forms and buttons.
import "phoenix_html"
// Establish Phoenix Socket and LiveView configuration.
import { Socket } from "phoenix"
import { LiveSocket } from "phoenix_live_view"

// import 'svgmap/dist/svgMap.min.css';
import 'flowbite/dist/flowbite.phoenix.js'
import Alpine from "alpinejs"
// import * as Components from "../svelte/**/*.svelte"
import Hooks from "./hooks";
// import './charts';
// import './map';
// import './kanban';

import topbar from "../vendor/topbar"

window.Alpine = Alpine;
Alpine.start();


let csrfToken = document.querySelector("meta[name='csrf-token']").getAttribute("content")
let liveSocket = new LiveSocket("/live", Socket, {
  longPollFallbackMs: 2500,
    params: { _csrf_token: csrfToken, locale: (document.cookie.match(/(?:^|; )fleetms_locale=([^;]*)/) || [])[1] || document.documentElement.lang || "ar" }, hooks: Hooks, dom: {
        onBeforeElUpdated(from, to) {
            if (from.hasAttribute('data-clone-attributes')) {
                const attributes = from.attributes;

                for (let i = 0; i < attributes.length; i++) {
                    const attribute = attributes[i];
                    to.setAttribute(attribute.name, attribute.value);
                }
            }

            if (from._x_dataStack) {
                window.Alpine.clone(from, to);
            }
        }
    }
})

// Show progress bar on live navigation and form submits
topbar.config({ barColors: { 0: "#29d" }, shadowColor: "rgba(0, 0, 0, .3)" })
window.addEventListener("phx:page-loading-start", _info => topbar.show(300))
window.addEventListener("phx:page-loading-stop", _info => {
    topbar.hide()
})

// window.document.addEventListener("phx:page-loading-stop", _info => console.log("Loaded"))


// connect if there are any LiveViews on the page
liveSocket.connect()

// expose liveSocket on window for web console debug logs and latency simulation:
// >> liveSocket.enableDebug()
// >> liveSocket.enableLatencySim(1000)  // enabled for duration of browser session
// >> liveSocket.disableLatencySim()
window.liveSocket = liveSocket

window.addEventListener("phx:create_download_link", (event) => {
    let link = document.createElement("a")
    link.href = event.detail.download_link
    link.style.display = 'none'
    link.target = "_blank"
    document.body.appendChild(link)
    link.click()
    document.body.removeChild(link)
})


// Immediate tactile feedback + double-click guard for every button/link.
// LiveView phx-click/phx-submit already disable some controls; this covers
// plain navigation and gives a visible pressed/loading state on first tap.
document.addEventListener("click", (event) => {
  const el = event.target.closest("button, a[href], [role='button']");
  if (!el || el.closest("[data-dropdown-toggle], a[href^='/locale/']") || el.disabled || el.getAttribute("aria-disabled") === "true") return;
  if (el.dataset.busy === "1") { event.preventDefault(); event.stopImmediatePropagation(); return; }
  el.dataset.busy = "1";
  el.classList.add("is-pressed");
  window.setTimeout(() => { delete el.dataset.busy; el.classList.remove("is-pressed"); }, 1200);
}, true);
document.addEventListener("submit", (event) => {
  const btn = event.submitter;
  if (btn) { btn.classList.add("is-pressed"); btn.setAttribute("aria-busy", "true"); }
}, true);
window.addEventListener("phx:page-loading-stop", () => {
  document.querySelectorAll(".is-pressed").forEach((el) => { el.classList.remove("is-pressed"); delete el.dataset.busy; el.removeAttribute("aria-busy"); });
});


// User menu + mobile sidebar: own handlers (Flowbite init is lost after LiveView patches)
document.addEventListener("click", (event) => {
  const btn = event.target.closest("#user-menu-button-2");
  const menu = document.getElementById("dropdown-2");
  if (btn && menu) {
    event.preventDefault();
    const open = menu.classList.toggle("hidden") === false;
    btn.setAttribute("aria-expanded", String(open));
    return;
  }
  if (menu && !event.target.closest("#dropdown-2")) menu.classList.add("hidden");
  if (event.target.closest("#sidebar a")) {
    document.getElementById("sidebar")?.classList.add("hidden");
    document.getElementById("sidebarBackdrop")?.classList.add("hidden");
  }
});

// Cancel buttons: clear typed values immediately (uncontrolled inputs would
// otherwise keep DOM values after the LiveView re-render).
document.addEventListener("click", (event) => {
  const btn = event.target.closest("button[phx-click='cancel']");
  if (!btn) return;
  const form = btn.closest("form");
  if (!form) return;
  window.setTimeout(() => {
    form.reset();
    form.querySelectorAll("input:not([type=hidden]):not([type=file]), textarea").forEach((i) => { i.value = ""; });
    form.querySelectorAll("select").forEach((s) => { s.selectedIndex = 0; });
  }, 60);
});
