// Test double for the Safari companion's background page. It stands in for
// Safari's extension API, the containing app's native port and receipt store,
// timers and the clock, so the shipped background-core.js can run in
// JavaScriptCore. Load it after the extractor and reducer and before
// background-core.js.
(function (root) {
  "use strict";

  const RealDate = Date;
  let nowMilliseconds = RealDate.parse("2026-10-29T03:00:00.000Z");
  class VirtualDate extends RealDate {
    constructor(...values) {
      if (values.length === 0) super(nowMilliseconds);
      else super(...values);
    }
    static now() { return nowMilliseconds; }
  }
  root.Date = VirtualDate;

  // Timers fire only when the test advances the clock. `suspendTimers` models
  // Safari holding back a background page's timers.
  let timerSequence = 0;
  let timersSuspended = false;
  const timers = new Map();
  root.setTimeout = (callback, delay) => {
    timerSequence += 1;
    timers.set(timerSequence, { callback, due: nowMilliseconds + Math.max(0, delay || 0) });
    return timerSequence;
  };
  root.clearTimeout = (id) => { timers.delete(id); };

  let uuidSequence = 0;
  root.crypto = {
    getRandomValues(bytes) {
      for (let index = 0; index < bytes.length; index += 1) bytes[index] = (index * 7 + 3) % 256;
      return bytes;
    },
    randomUUID() {
      uuidSequence += 1;
      return `00000000-0000-4000-8000-${String(uuidSequence).padStart(12, "0")}`;
    },
  };
  root.btoa = (binary) => {
    const alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    let output = "";
    for (let index = 0; index < binary.length; index += 3) {
      const a = binary.charCodeAt(index);
      const b = index + 1 < binary.length ? binary.charCodeAt(index + 1) : 0;
      const c = index + 2 < binary.length ? binary.charCodeAt(index + 2) : 0;
      output += alphabet[a >> 2] + alphabet[((a & 3) << 4) | (b >> 4)]
        + (index + 1 < binary.length ? alphabet[((b & 15) << 2) | (c >> 6)] : "=")
        + (index + 2 < binary.length ? alphabet[c & 63] : "=");
    }
    return output;
  };

  // The ownership module needs WebCrypto, which JavaScriptCore lacks. Only the
  // three members the background page reads are provided.
  root.UMAProviderOwnershipV2 = Object.freeze({
    markerPattern: /^uma-v2-[A-Za-z0-9_-]{43}$/,
    nonceDigest: async () => "a".repeat(64),
    providerURLForNonce: (nonce, provider = "claude") => {
      if (!nonce) return null;
      const page = {
        gemini: "https://gemini.google.com/usage",
        grok: "https://grok.com/dashboard/usage",
        jimeng: "https://jimeng.jianying.com/ai-tool/home",
      }[provider];
      return page ? `${page}#uma_ot=${nonce}` : `https://claude.ai/new?uma=${nonce}#settings/usage`;
    },
  });

  // Set before this file loads, with the other extractors loaded first, to
  // model a companion packaged with their site permissions.
  const packagedWithGemini = root.UMACompanionHarnessGemini === true;

  root.UMA_BROWSER_CONFIG = Object.freeze({
    browserFamily: "safari", nativeApplication: "com.silkrd.uma.safarihost",
    supportsAutomaticRefresh: true, supportsManualAction: false,
    exactHostPermission: "https://claude.ai/new*",
    ...(packagedWithGemini ? { providerHostPermissions: Object.freeze({
      claude: "https://claude.ai/new*",
      gemini: "https://gemini.google.com/usage*",
      grok: "https://grok.com/dashboard/usage*",
      jimeng: "https://jimeng.jianying.com/ai-tool/home*",
    }) } : {}),
    wakeMessageName: "umaClaudeWakeBridge",
    automaticRefreshMessageName: "umaClaudeAutomaticRefresh",
    closeOwnedTabMessageName: "umaClaudeCloseOwnedUsageTab",
    companionVersion: "0.0.1", companionBuild: "202601010000",
    protocolSchemaVersion: 2,
    containingApplicationIdentifier: "com.silkrd.uma.safarihost",
    extensionBundleIdentifier: "com.silkrd.uma.ClaudeBrowserCompanion",
    teamIdentifier: "C6TUZVJ6SJ",
    runtimeGenerationID: "3828ea01-d15a-47dc-8d2b-9ee20967da71",
  });

  const log = [];
  const terminals = [];
  const createdURLs = [];
  const deniedOrigins = new Set();
  const ports = [];
  const receipts = new Map();
  let tabSequence = 70;
  let windowSequence = 900;
  // The windows reads opened themselves, and the person's own.
  const windows = new Map();
  let personsWindows = [{ id: 1, type: "normal", state: "normal", incognito: false }];
  // How Safari treats a request for a window in the Dock: "minimized",
  // "minimizedLater" (only once asked again), "visible" or "refused".
  let windowBehavior = "minimized";
  // Tabs by ID, with the address they still show; one the page's script ran in
  // has lost the read's code.
  const tabs = new Map();
  // Tabs whose page has loaded, with what Safari says of them.
  const loadedTabs = new Map();
  let nativeAnswers = root.UMACompanionHarnessNativeAnswersAtStart !== false;
  let receiptLoads = 0;
  // What loadV2 finds: provider to request ID, or to "unreadable" or "foreign".
  const planted = new Map();
  // Lifecycle states the native store refuses to move a receipt into, as when
  // its reply came too late or a revision moved under the page.
  const refusedStates = new Set();
  const stored = new Map();
  root.localStorage = {
    getItem: (key) => (stored.has(key) ? stored.get(key) : null),
    setItem: (key, value) => { stored.set(key, String(value)); },
  };

  function listenerSet() {
    const listeners = [];
    return {
      listeners,
      addListener: (listener) => { listeners.push(listener); },
      removeListener: (listener) => {
        const index = listeners.indexOf(listener);
        if (index >= 0) listeners.splice(index, 1);
      },
    };
  }

  function receiptReply(payload) {
    const id = payload.requestID;
    switch (payload.action) {
      case "loadV2": {
        receiptLoads += 1;
        return {
          ok: true,
          receipts: [...planted].flatMap(([provider, requestID]) => {
            if (requestID === "unreadable") return [{ provider }];
            const receipt = receipts.get(requestID);
            if (!receipt) return [];
            return [{
              provider,
              schemaVersion: 3,
              requestID,
              runtimeGenerationID: receipt.generation || root.UMA_BROWSER_CONFIG.runtimeGenerationID,
              ownershipNonceDigest: "a".repeat(64),
              createdAt: new Date(nowMilliseconds - 300_000).toISOString(),
              expiresAt: new Date(nowMilliseconds - 180_000).toISOString(),
              lifecycleState: receipt.state,
              revision: receipt.revision,
              ...(Number.isInteger(receipt.ownedTabID)
                ? { providerCandidateTabID: receipt.ownedTabID, providerOwnedTabID: receipt.ownedTabID }
                : {}),
            }];
          }),
        };
      }
      case "saveV2":
        // One file for each provider, as the native store keeps them.
        if ([...receipts.values()].some((one) => one.provider === payload.provider)) return { ok: false };
        receipts.set(id, { provider: payload.provider, revision: 1, state: payload.lifecycleState });
        return { ok: true, revision: 1 };
      case "transitionV2":
      case "bindCandidateV2": {
        const receipt = receipts.get(id);
        if (!receipt || receipt.provider !== payload.provider
            || receipt.revision !== payload.expectedRevision) return { ok: false };
        if (refusedStates.has(payload.nextLifecycleState)) return { ok: false };
        // Binding the same tab again is a confirmation, not a new revision.
        if (payload.action === "bindCandidateV2"
            && receipt.candidateTabID === payload.providerCandidateTabID) {
          return { ok: true, revision: receipt.revision };
        }
        if (payload.action === "bindCandidateV2") receipt.candidateTabID = payload.providerCandidateTabID;
        receipt.revision += 1;
        if (payload.nextLifecycleState) receipt.state = payload.nextLifecycleState;
        return { ok: true, revision: receipt.revision };
      }
      case "removeV2":
        if (receipts.get(id)?.provider !== payload.provider) return { ok: false };
        receipts.delete(id);
        log.push(`receipt-removed ${payload.terminalLifecycleState}`);
        return { ok: true };
      default:
        return { ok: true };
    }
  }

  function nativeReply(payload) {
    if (payload?.kind === "claudeOwnedProviderTabV2ReceiptCommand") return receiptReply(payload);
    if (payload?.kind === "claudeBrowserAutomationEvent") log.push(`automation ${payload.status}`);
    if (payload?.kind === "umaProviderSignedInV1") log.push(`signedIn ${Object.keys(payload).length} ${payload.provider}`);
    if (payload?.kind === "umaCompanionPageTraceV1") log.push(`trace ${payload.trace}`);
    if (payload?.kind === "claudeBrowserTerminalPacket") terminals.push(JSON.parse(JSON.stringify(payload)));
    return { ok: true };
  }

  root.browser = {
    runtime: {
      id: "com.silkrd.uma.ClaudeBrowserCompanion",
      onMessage: listenerSet(),
      onConnect: listenerSet(),
      reload() { log.push("runtime.reload"); },
      getURL: (path) => `safari-web-extension://auv/${path}`,
      sendNativeMessage(_application, payload) {
        if (!nativeAnswers) return new Promise(() => {});
        return Promise.resolve(nativeReply(payload));
      },
      connectNative() {
        const port = {
          onMessage: listenerSet(),
          onDisconnect: listenerSet(),
          postMessage() {},
          disconnect() { log.push("port.disconnect"); },
        };
        ports.push(port);
        log.push("connect-native");
        return port;
      },
    },
    permissions: {
      contains: async ({ origins }) => !origins.some((origin) => deniedOrigins.has(origin)),
    },
    tabs: {
      onRemoved: listenerSet(),
      onReplaced: listenerSet(),
      onUpdated: listenerSet(),
      async create(properties) {
        tabSequence += 1;
        createdURLs.push(properties.url);
        tabs.set(tabSequence, properties.url);
        log.push(`tabs.create ${properties.active === false ? "background" : "active"}`);
        if (properties.windowId !== undefined) log.push(`tabs.create window=${properties.windowId}`);
        return { id: tabSequence };
      },
      async remove(id) { tabs.delete(id); log.push(`tabs.remove ${id}`); },
      async get(id) {
        if (loadedTabs.has(id)) return { id, status: "complete", ...loadedTabs.get(id) };
        if (tabsShown === "address") return { id, active: false, url: tabs.get(id) };
        return tabsShown === "behind" ? { id, active: false } : { id };
      },
    },
    windows: {
      async create(properties) {
        log.push(`windows.create focused=${properties.focused} state=${properties.state}`);
        if (properties.width !== undefined && properties.state) throw new Error("no size for a minimized window");
        if (windowBehavior === "refused") throw new Error("state is not supported");
        windowSequence += 1;
        tabSequence += 1;
        createdURLs.push(properties.url);
        const created = {
          id: windowSequence, type: "normal", incognito: false, tabs: [{ id: tabSequence }],
          state: windowBehavior === "minimized" ? "minimized" : "normal",
        };
        windows.set(created.id, created);
        return { ...created };
      },
      async getAll() { return [...personsWindows, ...windows.values()]; },
      async update(id, properties) {
        log.push(`windows.update ${id} ${Object.entries(properties).map((pair) => pair.join("=")).join(" ")}`);
        if (windowBehavior === "minimizedLater") windows.get(id).state = properties.state;
        return windows.get(id);
      },
      async get(id) {
        if (!windows.has(id)) throw new Error("no window");
        return windows.get(id);
      },
      async remove(id) {
        windows.delete(id);
        log.push(`windows.remove ${id}`);
      },
    },
  };

  let providerPort = null;
  const providerPorts = new Map();
  let tabsShown = "nothing";
  // JavaScriptCore has no URL; the provider sender check needs these two parts.
  root.URL = root.URL || class {
    constructor(value) {
      const match = /^(https?:\/\/[^/?#]+)(\/[^?#]*)?/.exec(String(value));
      if (!match) throw new TypeError("Invalid URL");
      this.origin = match[1];
      this.pathname = match[2] || "/";
    }
  };

  root.UMACompanionHarness = {
    log,
    // Connects a provider page in the given tab, as its content script does.
    connectProvider(tabID, url = "https://claude.ai/new") {
      const posted = [];
      providerPort = {
        name: "umaClaudeOwnedProviderV2",
        sender: {
          id: root.browser.runtime.id,
          frameId: 0,
          url,
          tab: { id: tabID },
        },
        posted,
        onMessage: listenerSet(),
        onDisconnect: listenerSet(),
        postMessage(message) { posted.push(message); },
        disconnect() {},
      };
      providerPorts.set(tabID, providerPort);
      for (const listener of root.browser.runtime.onConnect.listeners.slice()) {
        listener(providerPort);
      }
    },
    // claude.ai's sign-in page in the given tab, as sign-in-page.js says it.
    signInPage(tabID, url = "https://claude.ai/login?returnTo=%2Fnew%3F") {
      const sender = { id: root.browser.runtime.id, frameId: 0, url, tab: { id: tabID, url } };
      for (const listener of root.browser.runtime.onMessage.listeners.slice()) {
        listener({ type: "umaProviderSignInPageV1" }, sender);
      }
    },
    // A page of the person's that shows them signed in, as content-script.js says it.
    signedInPage(tabID, url) {
      const sender = { id: root.browser.runtime.id, frameId: 0, url, tab: { id: tabID, url } };
      for (const listener of root.browser.runtime.onMessage.listeners.slice()) {
        listener({ type: "umaProviderSignedInPageV1" }, sender);
      }
    },
    // The page in a tab has loaded; without a URL it is on another site.
    pageLoaded(tabID, url) {
      loadedTabs.set(tabID, url ? { url } : {});
      for (const listener of root.browser.tabs.onUpdated.listeners.slice()) listener(tabID, { status: "complete" });
    },
    providerSend(message) {
      for (const listener of providerPort.onMessage.listeners.slice()) listener(message);
    },
    // The same, for one of several pages.
    providerSendFrom(tabID, message) {
      for (const listener of providerPorts.get(tabID).onMessage.listeners.slice()) listener(message);
    },
    providerPostedIn: (tabID) => providerPorts.get(tabID).posted.map((message) => message.type),
    setPersonsWindows(states) {
      personsWindows = states.map((state, index) => ({
        id: index + 1, type: "normal", incognito: state === "private",
        state: state === "private" ? "normal" : state,
      }));
    },
    setWindowBehavior(value) { windowBehavior = value; },
    // What Safari says about a tab a read opened: nothing but its ID, that it
    // is "behind" the others, or its "address" too.
    showTabs(value) { tabsShown = value; },
    openOwnWindows: () => windows.size,
    providerPosted: () => providerPort.posted.map((message) => message.type),
    providerClearPosted: () => { providerPort.posted.length = 0; },
    entries: () => log.slice(),
    // Every terminal packet sent to the native side, as sent.
    terminals: () => terminals.slice(),
    createdURLs: () => createdURLs.slice(),
    denyOrigin(origin) { deniedOrigins.add(origin); },
    clearLog: () => { log.length = 0; },
    portCount: () => ports.length,
    receiptLoads: () => receiptLoads,
    // A receipt the native side saved after the page stopped waiting for it.
    // With a terminal state and a tab, it is one whose cleanup was confirmed
    // but whose removal reply never came back.
    plantExpiredReceipt(requestID, state, ownedTabID, provider = "claude", generation) {
      planted.set(provider, requestID);
      receipts.set(requestID, {
        provider,
        generation,
        revision: state ? 8 : 1,
        state: state || root.UMAOwnedProviderTabV2Reducer.STATES.requestIntentPersisted,
        ownedTabID,
      });
    },
    plantUnreadableReceipt(provider) { planted.set(provider, "unreadable"); },
    removePlantedReceipt(provider) { receipts.delete(planted.get(provider)); planted.delete(provider); },
    refuseTransitionsTo(state) { refusedStates.add(state); },
    // While false, sendNativeMessage returns a promise that never settles.
    setNativeAnswers(value) { nativeAnswers = value; },
    // Delivers a containing-app command on the newest port, as Safari does
    // for SFSafariApplication.dispatchMessage.
    dispatch(command) {
      const port = ports[ports.length - 1];
      for (const listener of port.onMessage.listeners.slice()) listener(command);
    },
    disconnectNewestPort() {
      const port = ports[ports.length - 1];
      for (const listener of port.onDisconnect.listeners.slice()) listener();
    },
    suspendTimers(value) { timersSuspended = value; },
    // Moves the clock forward, firing every due timer in order unless timers
    // are suspended.
    advance(milliseconds) {
      const target = nowMilliseconds + milliseconds;
      for (;;) {
        if (timersSuspended) break;
        let next = null;
        for (const [id, timer] of timers) {
          if (timer.due <= target && (next === null || timer.due < next[1].due)) next = [id, timer];
        }
        if (!next) break;
        timers.delete(next[0]);
        nowMilliseconds = Math.max(nowMilliseconds, next[1].due);
        next[1].callback();
      }
      nowMilliseconds = target;
    },
  };
})(globalThis);
