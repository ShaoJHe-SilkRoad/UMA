(function () {
  "use strict";

  // Signed out, claude.ai sends AUV's read page to its sign-in page, and the
  // read's marker is lost on the way. This script only tells the companion
  // that the page it is on is the provider's sign-in page, so the read ends at
  // once as "sign in needed" and its page closes, instead of waiting out the
  // read deadline while the person tries to sign in there. It reads nothing
  // from the page; the companion acts only on a tab its own read opened.
  if (globalThis.top !== globalThis.self) return;
  const runtime = globalThis.browser?.runtime || globalThis.chrome?.runtime;
  if (!runtime?.sendMessage) return;
  // claude.ai and WorkBuddy's user centre both send a signed-out read to
  // /login on their own origin.
  if (!["https://claude.ai", "https://www.workbuddy.cn"].includes(globalThis.location?.origin)) return;
  if (!/^\/login(?:\/|$)/i.test(globalThis.location.pathname || "")) return;

  const message = Object.freeze({ type: "umaProviderSignInPageV1" });
  const send = () => {
    try { runtime.sendMessage(message)?.catch?.(() => {}); } catch (_) {}
  };
  // The companion may learn its tab's ID a moment after the page loads, so
  // the page says it a few times.
  send();
  for (const delay of [800, 2_000, 4_000]) setTimeout(send, delay);
})();
