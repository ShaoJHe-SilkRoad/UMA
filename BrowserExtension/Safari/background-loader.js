globalThis.UMA_BROWSER_CONFIG = Object.freeze({
  browserFamily: "safari",
  nativeApplication: "com.silkrd.uma",
  supportsAutomaticRefresh: true,
  supportsManualAction: false,
  exactHostPermission: "https://claude.ai/new*",
  providerHostPermissions: Object.freeze({
    claude: "https://claude.ai/new*",
    gemini: "https://gemini.google.com/usage*",
    workbuddy: "https://www.workbuddy.cn/profile/plans-usage*",
    libtv: "https://www.liblib.art/calculation*",
    grok: "https://grok.com/dashboard/usage*",
    jimeng: "https://jimeng.jianying.com/ai-tool/home*",
  }),
  wakeMessageName: "umaClaudeWakeBridge",
  automaticRefreshMessageName: "umaClaudeAutomaticRefresh",
  closeOwnedTabMessageName: "umaClaudeCloseOwnedUsageTab",
});
