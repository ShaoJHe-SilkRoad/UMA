// Tells the service worker, which cannot see it, whether Chrome is dark, for the
// colour of the toolbar icon. This page is never shown and does nothing else.
const dark = matchMedia("(prefers-color-scheme: dark)");
let last = null;
function tell() {
  if (dark.matches === last) return;
  last = dark.matches;
  chrome.runtime.sendMessage({ type: "auvAppearanceV1", dark: last }).catch(() => { last = null; });
}
dark.addEventListener("change", tell);
// A page nobody sees may not be told of a change.
setInterval(tell, 5_000);
tell();
