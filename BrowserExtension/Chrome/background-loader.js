// AUV Browser Companion for Google Chrome on the Mac.
// `companionVersion` is the manifest's version, and AUV asks an extension of
// another version to load its new files: from its folder, or from the Chrome
// Web Store if it came from there. `runtimeGenerationID` names
// the message contract with AUVChromeBridge (Sources/ClaudeBrowserBridgeProtocol/
// ChromeBridgeContract.swift); both are checked by tests.
globalThis.UMA_BROWSER_CONFIG = Object.freeze({
  browserFamily: "chromium",
  nativeApplication: "com.silkrd.auv.chrome_bridge",
  companionVersion: "1.3.0",
  runtimeGenerationID: "81626f7b-51a5-4f92-8282-1bfec8e40f62",
  providerHostPermissions: Object.freeze({
    claude: "https://claude.ai/new*",
    gemini: "https://gemini.google.com/usage*",
    workbuddy: "https://www.workbuddy.cn/profile/plans-usage*",
    libtv: "https://www.liblib.art/calculation*",
    grok: "https://grok.com/dashboard/usage*",
    jimeng: "https://jimeng.jianying.com/ai-tool/home*",
  }),
});
importScripts(
  "Shared/claude-usage-extractor.js",
  "Shared/gemini-usage-extractor.js",
  "Shared/workbuddy-usage-extractor.js",
  "Shared/libtv-usage-extractor.js",
  "Shared/grok-usage-extractor.js",
  "Shared/jimeng-usage-extractor.js",
  "Shared/provider-ownership-v2.js",
  "background-chrome.js"
);
