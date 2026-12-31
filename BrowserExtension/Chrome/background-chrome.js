/*
 * AUV Browser Companion for Google Chrome on the Mac: the service worker.
 *
 * It does what the Safari companion's background page does
 * (background-core.js), for the same six providers and
 * with the same page scripts: open the provider's official usage page in a
 * background tab of its own, let the page script read the figures shown on it,
 * close that tab, and hand the figures to AUV.
 *
 * AUV is reached through one runtime.connectNative port to AUVChromeBridge, the
 * small program inside AUV.app. The open port also keeps this worker running.
 *
 * Only the figures shown on the usage page ever leave this worker. No address,
 * page text, cookie, token or account data is read or sent, and the person's own
 * tabs are never looked at or closed.
 */
(function (root) {
  "use strict";

  const api = root.chrome;
  const config = root.UMA_BROWSER_CONFIG;
  const ownership = root.UMAProviderOwnershipV2;
  const extractors = {
    claude: root.UMAClaudeUsageExtractor, gemini: root.UMAGeminiUsageExtractor,
    workbuddy: root.UMAWorkBuddyUsageExtractor, libtv: root.UMALibTVUsageExtractor,
    grok: root.UMAGrokUsageExtractor, jimeng: root.UMAJimengUsageExtractor,
  };
  if (!api?.runtime || !config || !ownership || Object.values(extractors).some((one) => !one)) return;

  // The six usage pages a read may open. A read names its provider, and every
  // page message must come from that provider's exact usage page.
  const providers = Object.freeze(Object.fromEntries(Object.entries(extractors).map(([name, extractor]) => [
    name, Object.freeze({
      extractor,
      hostPermission: config.providerHostPermissions[name],
      sourceID: `${name}-browser-usage`,
      observationKind: `${name}UsageObservation`,
      observationSchemaVersion: name === "claude" ? 2 : 1,
    }),
  ])));

  const requestIDPattern = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/;
  const failureReasons = new Set([
    "ROUTE_NOT_READY", "ROUTE_READINESS_TIMEOUT", "PROVIDER_DOCUMENT_NOT_READY",
    "TARGET_DATA_NOT_READY", "TARGET_DATA_TIMEOUT", "PROVIDER_STRUCTURE_UNSUPPORTED",
    "PROVIDER_SESSION_UNAVAILABLE", "SITE_PERMISSION_MISSING", "EXTRACTION_VALIDATION_FAILED",
    "REQUEST_CANCELLED", "PROVIDER_TAB_CLOSED",
  ]);
  const resultStatuses = new Set(["success", "signInRequired", "routeRejected", "usageUnavailable"]);
  const pageSteps = new Set([
    "extractReceived", "dataSeen", "extractorThrew", "deadlineFired",
    "resultPostedBy-mutation", "resultPostedBy-frame", "resultPostedBy-timer",
    "resultPostedBy-routeEvent", "resultPostedBy-deadline", "resultResent",
  ]);
  // What a page that could not be read looked like: counts and a language code.
  const pageShape = /^shape-[a-z0-9]{1,24}-[a-z]{2}$/;
  const placements = new Set(["backgroundTab", "temporaryWindow"]);
  const pagePortName = "umaClaudeOwnedProviderV2";
  const ownTabsKey = "auvOwnTabsV1";
  const updateReloadKey = "auvLastUpdateReload";
  const livenessAlarm = "auvLiveness";

  const readTimeout = 30_000;
  const nudgeInterval = 1_000;
  // A page that has not answered for this long is suspended: the read ends early
  // and AUV tries again with a new page.
  const silentPageLimit = 6_000;
  // A page that finished loading somewhere other than the usage page gets this
  // long to move on by itself before it counts as a sign-in page.
  const redirectSettle = 1_500;
  // How long Chrome gets to put a read's own window into the Dock.
  const minimizeSettle = 500;
  const pingReplyLimit = 8_000;
  const updateReloadSpacing = 2 * 60_000;
  const reconnectDelays = [0, 1_000, 5_000, 15_000, 60_000];

  // As many pages at a time as AUV asks for at most, each a site of its own.
  const maximumReads = 3;

  const reads = new Map();
  const allReads = () => [...reads.values()];
  const readOfTab = (tabID) => allReads().find((read) => read.tabID !== null && read.tabID === tabID);

  function isPlainObject(value) {
    return Boolean(value) && Object.getPrototypeOf(value) === Object.prototype;
  }
  function hasExactKeys(value, expected) {
    return isPlainObject(value) && Object.keys(value).sort().join() === [...expected].sort().join();
  }
  function providerForURL(raw) {
    return ownership.providerForLocation(raw || "");
  }

  // ---- The toolbar icon ----
  // In colour while AUV reads through this extension, brighter on a dark Chrome,
  // and grey while it does not: AUV is closed, reads through Safari or cannot be
  // reached.

  const appearancePage = "appearance.html";
  const popupPage = "popup.html";
  const darkKey = "auvDark";
  let inUse = false;
  let dark = false;
  let shownIcon = null;

  function showIcon() {
    const name = inUse ? (dark ? "dark" : "light") : "off";
    if (name === shownIcon) return;
    shownIcon = name;
    const chinese = /^zh/i.test(api.i18n.getUILanguage());
    const title = inUse
      ? (chinese ? "AUV 已连接" : "AUV is connected")
      : (chinese ? "AUV 没有连接" : "AUV isn't connected");
    const path = { 16: `icons/${name}-16.png`, 32: `icons/${name}-32.png` };
    api.action.setIcon({ path }).catch(() => { shownIcon = null; });
    api.action.setTitle({ title }).catch(() => {});
  }
  function setInUse(next) {
    inUse = next;
    showIcon();
  }
  // Only a page can tell whether Chrome is dark; this one is never shown. What
  // it said last holds until it speaks again.
  async function watchAppearance() {
    const known = (await api.storage.session.get(darkKey))?.[darkKey];
    if (typeof known === "boolean") { dark = known; showIcon(); }
    if (await api.offscreen.hasDocument()) return;
    await api.offscreen.createDocument({
      url: appearancePage, reasons: ["MATCH_MEDIA"], justification: "Matches the toolbar icon to a light or dark Chrome.",
    });
  }
  function setDark(next) {
    dark = next;
    showIcon();
    api.storage.session.set({ [darkKey]: next }).catch(() => {});
  }

  // ---- The port to AUVChromeBridge ----

  let hostPort = null;
  let hostMessages = 0;
  // The bridge at the other end of this very port has said something.
  let hostSpoke = false;
  let reconnectAttempt = 0;
  let reconnectTimer = null;
  let pingPending = false;

  function send(message) {
    if (!hostPort) return false;
    try { hostPort.postMessage(message); return true; } catch (_) { return false; }
  }

  function connectHost() {
    if (hostPort) return;
    if (reconnectTimer !== null) { clearTimeout(reconnectTimer); reconnectTimer = null; }
    let port;
    try { port = api.runtime.connectNative(config.nativeApplication); } catch (_) { reconnectLater(); return; }
    hostPort = port;
    hostSpoke = false;
    port.onMessage.addListener((message) => {
      if (hostPort !== port) return;
      hostMessages += 1;
      hostSpoke = true;
      reconnectAttempt = 0;
      handleHostMessage(message);
    });
    port.onDisconnect.addListener(() => {
      void api.runtime.lastError;
      if (hostPort !== port) return;
      hostPort = null;
      setInUse(false);
      // Nobody is left to take the figures; the read's tab closes with it.
      for (const read of allReads()) void finishRead(read, "usageUnavailable");
      reconnectLater();
    });
    send({ kind: "auvCompanionHello", schemaVersion: 1, ...identity() });
  }
  function reconnectLater() {
    if (reconnectTimer !== null) return;
    const delay = reconnectDelays[Math.min(reconnectAttempt, reconnectDelays.length - 1)];
    reconnectAttempt += 1;
    reconnectTimer = setTimeout(() => { reconnectTimer = null; connectHost(); }, delay);
  }
  // Once a minute; the alarm also wakes a worker Chrome stopped. A host that no
  // longer answers is replaced. A read in progress is never interrupted.
  async function checkHost() {
    takeStoreUpdate();
    if (!hostPort) { connectHost(); return; }
    if (reads.size || pingPending) return;
    const port = hostPort;
    const before = hostMessages;
    pingPending = true;
    send({ kind: "auvCompanionPing", schemaVersion: 1, pingID: root.crypto.randomUUID() });
    await new Promise((resolve) => setTimeout(resolve, pingReplyLimit));
    pingPending = false;
    if (hostMessages > before || hostPort !== port || reads.size) return;
    hostPort = null;
    setInUse(false);
    try { port.disconnect(); } catch (_) {}
    connectHost();
  }
  // The copy from the Chrome Web Store is the one with an update address.
  const fromStore = Boolean(api.runtime.getManifest().update_url);
  let updateWaiting = false;
  // Chrome has the store's next release ready. The open port keeps this worker
  // running, so Chrome would not swap it by itself; between reads, it is.
  function takeStoreUpdate() {
    if (updateWaiting && !reads.size) api.runtime.reload();
  }

  // AUV wants another release of this extension: it has put it into the folder,
  // or asks the store's copy to look for it. Spaced out so that a release that
  // does not come cannot keep restarting it.
  async function reloadForUpdate() {
    if (reads.size) return;
    const last = Number((await api.storage.local.get(updateReloadKey))?.[updateReloadKey]);
    if (reads.size || (last > 0 && Math.abs(Date.now() - last) < updateReloadSpacing)) return;
    await api.storage.local.set({ [updateReloadKey]: Date.now() });
    if (fromStore) await api.runtime.requestUpdateCheck();
    else api.runtime.reload();
  }

  // ---- What is sent to AUV (the Safari companion's schema) ----

  function identity() {
    return { companionVersion: config.companionVersion, runtimeGenerationID: config.runtimeGenerationID };
  }
  function eventEnvelope(requestID, status) {
    return {
      kind: "claudeBrowserAutomationEvent", schemaVersion: 2, sourceID: "claude-browser-usage",
      browserFamily: "chromium", requestID, status, occurredAt: new Date().toISOString(),
    };
  }
  function observationEnvelope(read, observation) {
    const spec = providers[read.provider];
    return {
      kind: spec.observationKind, schemaVersion: spec.observationSchemaVersion, sourceID: spec.sourceID,
      browserFamily: "chromium", routeState: "verifiedUsage", requestID: read.requestID,
      observationID: root.crypto.randomUUID(), observation,
    };
  }
  function terminalEnvelope(requestID, status, details = {}) {
    // Claude's figures ride in `observation`, every other provider's in a field
    // of their own, as from Safari.
    const field = details.provider && details.provider !== "claude" ? `${details.provider}Observation` : "observation";
    return {
      kind: "claudeBrowserTerminalPacket", schemaVersion: 2, sourceID: "claude-browser-usage",
      browserFamily: "chromium", requestID, targetRequestID: details.targetRequestID ?? null,
      runtimeGenerationID: config.runtimeGenerationID, status, occurredAt: new Date().toISOString(),
      observation: null,
      ...(details.observation ? { [field]: details.observation } : {}),
      providerFailureReason: details.reason ?? null,
    };
  }

  // ---- The tabs this worker opened ----
  // Their IDs, and nothing else, are kept in chrome.storage.session, which lives
  // exactly as long as Chrome's tab IDs mean something: a tab left open because
  // the worker was stopped in the middle of a read is closed by the next one.

  let ownTabsQueue = Promise.resolve();
  function changeOwnTabs(change) {
    const next = ownTabsQueue.then(async () => {
      const stored = (await api.storage.session.get(ownTabsKey))?.[ownTabsKey];
      const before = Array.isArray(stored) ? stored.filter(Number.isInteger) : [];
      const after = change(before);
      if (after !== before) await api.storage.session.set({ [ownTabsKey]: after });
      return after;
    });
    ownTabsQueue = next.catch(() => {});
    return next;
  }
  const rememberTab = (tabID) => changeOwnTabs((tabs) => tabs.includes(tabID) ? tabs : [...tabs, tabID]);
  const forgetTab = (tabID) => changeOwnTabs((tabs) => tabs.filter((one) => one !== tabID));

  // `keepInFront`: a page that turned out to be a sign-in page stays if the
  // person has it in front of them. It is theirs from then on.
  async function closeOwnTab(tabID, keepInFront) {
    for (let attempt = 0; attempt < 4; attempt += 1) {
      try {
        const tab = await api.tabs.get(tabID);
        const inFront = keepInFront && tab.active && (await api.windows.get(tab.windowId)).focused;
        if (!inFront) await api.tabs.remove(tabID);
        await forgetTab(tabID);
        return;
      } catch (error) {
        if (/no tab with id/i.test(error?.message || "")) { await forgetTab(tabID).catch(() => {}); return; }
        // Chrome refuses while the person drags a tab; the next read tries again.
        await new Promise((resolve) => setTimeout(resolve, 500));
      }
    }
  }
  async function closeLeftoverTabs() {
    try {
      for (const tabID of await changeOwnTabs((tabs) => tabs)) {
        if (!readOfTab(tabID)) await closeOwnTab(tabID, true);
      }
    } catch (_) {}
  }

  // A read never puts a page in front of the person. It opens as a tab behind
  // the others in a normal Chrome window, minimized or not; Chrome loads it in
  // either. Only with no such window (Chrome stays open without one on the Mac)
  // is one opened, in the Dock, and it goes away with its last tab. Pages open
  // one after another, so reads that start together share the first one's.
  let openQueue = Promise.resolve();
  function openPage(read, url) {
    const next = openQueue.then(() => read.finished ? null : placePage(read, url));
    openQueue = next.catch(() => {});
    return next;
  }
  async function placePage(read, url) {
    const windows = (await api.windows.getAll({ windowTypes: ["normal"] })).filter((one) => !one.incognito);
    const home = windows.find((one) => one.state !== "minimized") || windows[0];
    if (home) return api.tabs.create({ url, active: false, windowId: home.id });
    const created = await api.windows.create({ url, focused: false, state: "minimized" });
    if (created.state !== "minimized" && !await putInDock(created.id)) {
      await api.windows.remove(created.id).catch(() => {});
      throw new Error("Chrome did not minimize the window");
    }
    return created.tabs?.[0] ?? (await api.tabs.query({ windowId: created.id }))[0];
  }
  // For a Chrome that opens the window without minimizing it.
  async function putInDock(windowID) {
    try {
      await api.windows.update(windowID, { state: "minimized" });
      if ((await api.windows.get(windowID)).state === "minimized") return true;
      await new Promise((resolve) => setTimeout(resolve, minimizeSettle));
      return (await api.windows.get(windowID)).state === "minimized";
    } catch (_) {
      return false;
    }
  }

  // ---- One read ----

  function note(read, step) {
    if (read.trace.length < 24) read.trace.push(`${step}+${Date.now() - read.startedAt}`);
  }

  async function beginRead({ requestID, provider, placement }) {
    if (reads.size >= maximumReads || allReads().some((one) => one.provider === provider)) {
      send(eventEnvelope(requestID, "usageUnavailable"));
      return;
    }
    const bytes = root.crypto.getRandomValues(new Uint8Array(32));
    const read = {
      requestID, provider, placement, startedAt: Date.now(), trace: [], finished: false,
      nonce: root.btoa(String.fromCharCode(...bytes)).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, ""),
      tabID: null, port: null, waitingPage: null, proven: false, extracting: false, lastHeardAt: 0,
      timeoutTimer: null, nudgeTimer: null, redirectTimer: null,
    };
    reads.set(requestID, read);
    send(eventEnvelope(requestID, "refreshStarted"));
    read.timeoutTimer = setTimeout(() => void finishRead(read, "tabUnavailable"), readTimeout);
    try {
      // Each site is allowed on its own: one that is not leaves the others working.
      const allowed = await api.permissions.contains({ origins: [providers[provider].hostPermission] });
      if (read.finished) return;
      if (!allowed) { await finishRead(read, "permissionRequired", { reason: "SITE_PERMISSION_MISSING" }); return; }
      await closeLeftoverTabs();
      if (read.finished) return;
      const tab = await openPage(read, ownership.providerURLForNonce(read.nonce, provider));
      if (!tab) return;
      // AUV called the read off while Chrome was still opening its tab.
      if (read.finished) { await rememberTab(tab.id); await closeOwnTab(tab.id, true); return; }
      // Named before it is written down: another read closes what was left
      // behind, and must know that this tab is in use.
      read.tabID = tab.id;
      await rememberTab(tab.id);
      if (read.finished) return;
      note(read, "tabOpened");
      // Chrome could otherwise put the tab to sleep to save memory.
      api.tabs.update(tab.id, { autoDiscardable: false }).catch(() => {});
      watchForRedirect(read);
      if (read.waitingPage) provePage(read, read.waitingPage);
    } catch (_) {
      await finishRead(read, "tabUnavailable");
    }
  }

  async function finishRead(read, status, details = {}) {
    if (read.finished) return;
    read.finished = true;
    for (const timer of [read.timeoutTimer, read.nudgeTimer, read.redirectTimer]) clearTimeout(timer);
    send({
      kind: "umaCompanionPageTraceV1",
      trace: `provider=${read.provider} status=${status} steps=${read.trace.join(",")}`.slice(0, 800),
    });
    if (read.tabID !== null) await closeOwnTab(read.tabID, !read.proven);
    reads.delete(read.requestID);
    if (status === "refreshCompleted") failedProviders.delete(read.provider); else failedProviders.add(read.provider);
    if (!details.silent) {
      send(terminalEnvelope(read.requestID, status, { ...details, provider: read.provider }));
    }
  }

  // Sites whose last read failed. A page of the person's that shows them signed
  // in is passed on for these, once, as the site's name and nothing else.
  const failedProviders = new Set();
  function takeSignedInPage(sender) {
    const provider = providerForURL(sender?.url);
    if (!provider || sender.id !== api.runtime.id || sender.frameId !== 0 || !Number.isInteger(sender.tab?.id)
        || !failedProviders.has(provider) || allReads().some((one) => one.provider === provider)) return;
    failedProviders.delete(provider);
    send({ kind: "umaProviderSignedInV1", provider });
  }

  // ---- A read sent to a sign-in page ----
  // Signed out, a site sends the read's page to its sign-in page, on its own site
  // or another one, and that page can never prove itself. The read then ends as
  // "sign in needed" at once instead of waiting out its deadline. Only the read's
  // own tab is looked at. Chrome hides the address of a page on a site the
  // extension has no access to, and that alone says the page has moved away.

  function redirectStatus(raw, provider) {
    let url;
    try { url = new URL(raw); } catch (_) { return "signInRequired"; }
    if (!/^https?:$/.test(url.protocol)) return null;
    if (url.origin !== providers[provider].extractor.CONTRACT.origin) return "signInRequired";
    if (providerForURL(raw) === provider) return null;
    return /^\/(?:auth|login|sign-?in)(?:\/|$)/i.test(url.pathname) ? "signInRequired" : "routeRejected";
  }
  function finishRedirected(read, status) {
    return finishRead(read, status, {
      reason: status === "signInRequired" ? "PROVIDER_SESSION_UNAVAILABLE" : "ROUTE_NOT_READY",
    });
  }
  function watchForRedirect(read) {
    clearTimeout(read.redirectTimer);
    read.redirectTimer = setTimeout(async () => {
      if (read.finished || read.port) return;
      const tab = await api.tabs.get(read.tabID).catch(() => null);
      if (!tab || tab.status !== "complete" || read.finished || read.port) return;
      const status = redirectStatus(tab.url, read.provider);
      if (status) await finishRedirected(read, status);
    }, redirectSettle);
  }

  // ---- The page of a read ----

  function trustedPage(port) {
    const sender = port.sender;
    const provider = providerForURL(sender?.url);
    return provider && sender.id === api.runtime.id && sender.frameId === 0
      && (sender.origin === undefined || sender.origin === providers[provider].extractor.CONTRACT.origin)
      && Number.isInteger(sender.tab?.id) ? provider : null;
  }
  function tellPage(read, type, more = {}) {
    try { read.port?.postMessage({ type, requestID: read.requestID, runtimeGenerationID: config.runtimeGenerationID, ...more }); } catch (_) {}
  }

  // The page proves it is the read's own by the one-time code in the address the
  // read opened, and by being in the tab Chrome created for it. Its message can
  // arrive before Chrome has said which tab that is.
  function provePage(read, port) {
    read.waitingPage = port;
    if (read.tabID === null || port.sender.tab.id !== read.tabID) return;
    read.waitingPage = null;
    read.port = port;
    read.proven = true;
    clearTimeout(read.redirectTimer);
    note(read, "pageProven");
    tellPage(read, "umaClaudeProviderOwnershipAcceptedV2", { provider: read.provider });
  }

  // The page may miss a message while it is busy loading, so it is asked again
  // every second until it answers.
  function askForFigures(read) {
    clearTimeout(read.nudgeTimer);
    if (read.finished) return;
    if (Date.now() - read.lastHeardAt >= silentPageLimit) {
      note(read, "pageSilent");
      void finishRead(read, "tabUnavailable");
      return;
    }
    tellPage(read, "umaClaudeExtractProviderUsageV2");
    if (read.extracting) {
      tellPage(read, "umaClaudeProviderRouteEventV2");
      tellPage(read, "umaClaudeProviderResendResultV2");
    }
    read.extracting = true;
    read.nudgeTimer = setTimeout(() => askForFigures(read), nudgeInterval);
  }

  function handlePageMessage(port, message) {
    const provider = trustedPage(port);
    if (!provider || !isPlainObject(message)) return;
    const read = allReads().find((one) => one.provider === provider);
    if (!read || read.finished) return;
    if (message.type === "umaClaudeProviderDocumentDiscoveredV2") {
      if (message.ownershipNonce === read.nonce) provePage(read, port);
      return;
    }
    if (read.port !== port || message.requestID !== read.requestID
        || message.runtimeGenerationID !== config.runtimeGenerationID) return;
    read.lastHeardAt = Date.now();
    switch (message.type) {
      case "umaClaudeProviderReadyV2":
        askForFigures(read);
        break;
      case "umaClaudeProviderProgressV2":
        if (pageSteps.has(message.step) || pageShape.test(message.step || "")) note(read, message.step);
        // Seen once; a page in the background is slow to look again itself.
        if (message.step === "dataSeen") {
          setTimeout(() => { if (!read.finished) tellPage(read, "umaClaudeProviderRouteEventV2"); }, 80);
        }
        break;
      case "umaClaudeProviderResultV2":
        takeResult(read, message);
        break;
      default:
        break;
    }
  }
  function takeResult(read, message) {
    if (!resultStatuses.has(message.status)) return;
    tellPage(read, "umaClaudeProviderResultAcceptedV2");
    if (message.status !== "success") {
      const reason = failureReasons.has(message.providerFailureReason) ? message.providerFailureReason : null;
      void finishRead(read, message.status, { reason });
    } else if (providers[read.provider].extractor.validateObservation(message.observation)) {
      void finishRead(read, "refreshCompleted", { observation: observationEnvelope(read, message.observation) });
    } else {
      void finishRead(read, "usageUnavailable", { reason: "EXTRACTION_VALIDATION_FAILED" });
    }
  }

  // ---- Commands from AUV ----

  const seenCommands = new Set();

  function handleHostMessage(message) {
    if (hasExactKeys(message, ["kind", "schemaVersion", "inUse"]) && message.kind === "auvCompanionUse"
        && message.schemaVersion === 1 && typeof message.inUse === "boolean") {
      setInUse(message.inUse);
      return;
    }
    if (!isPlainObject(message) || message.kind !== "auvCompanionCommand" || message.schemaVersion !== 1
        || !requestIDPattern.test(message.requestID || "")) return;
    const { command, requestID } = message;
    const keys = ["kind", "schemaVersion", "command", "requestID"];
    // A command runs once even if it is delivered twice.
    if (seenCommands.has(requestID)) return;
    seenCommands.add(requestID);
    if (seenCommands.size > 64) seenCommands.delete(seenCommands.values().next().value);

    if (command === "umaClaudeRuntimeQualification" && hasExactKeys(message, keys)) {
      send({ kind: "auvCompanionReady", schemaVersion: 1, requestID, ...identity() });
    } else if (command === "umaClaudeAutomaticRefresh" && hasExactKeys(message, [...keys, "placement", "provider"])
        && placements.has(message.placement) && Object.hasOwn(providers, message.provider)) {
      void beginRead(message);
    } else if (command === "umaClaudeCloseOwnedUsageTab" && hasExactKeys(message, [...keys, "targetRequestID"])) {
      void closeRead(requestID, message.targetRequestID);
    } else if (command === "umaClaudeReloadCompanion" && hasExactKeys(message, keys)) {
      reloadForUpdate().catch(() => {});
    }
  }
  async function closeRead(requestID, targetRequestID) {
    const read = reads.get(targetRequestID);
    const mine = read && !read.finished;
    if (mine) await finishRead(read, "ownedTabClosed", { silent: true });
    send(terminalEnvelope(requestID, mine ? "ownedTabClosed" : "ownedTabOwnershipLost", { targetRequestID }));
  }

  // ---- Wiring ----

  api.runtime.onConnect.addListener((port) => {
    if (port.name !== pagePortName) return;
    port.onMessage.addListener((message) => handlePageMessage(port, message));
    port.onDisconnect.addListener(() => {
      // The page went elsewhere before it answered: a sign-in page, perhaps.
      const read = allReads().find((one) => one.port === port);
      if (!read || read.finished) return;
      read.port = null;
      read.proven = false;
      watchForRedirect(read);
    });
  });
  // The sign-in page script says where it is. It is believed only for the tab
  // the read opened.
  api.runtime.onMessage.addListener((message, sender, respond) => {
    if (message?.type === "auvStatusV1" && sender?.id === api.runtime.id
        && sender.url === api.runtime.getURL(popupPage)) {
      // The person looks: a bridge that was not there a moment ago may be now.
      if (!hostPort) connectHost();
      respond({ status: inUse ? "inUse" : (hostPort && hostSpoke ? "idle" : "noApp") });
      return;
    }
    if (message?.type === "auvAppearanceV1" && typeof message.dark === "boolean" && sender?.id === api.runtime.id
        && sender.url === api.runtime.getURL(appearancePage)) {
      setDark(message.dark);
      return;
    }
    if (message?.type === "umaProviderSignedInPageV1") { takeSignedInPage(sender); return; }
    const read = readOfTab(sender?.tab?.id);
    if (!read || read.finished || read.port || message?.type !== "umaProviderSignInPageV1"
        || redirectStatus(sender.url, read.provider) !== "signInRequired") return;
    void finishRedirected(read, "signInRequired");
  });
  api.tabs.onUpdated.addListener((tabID, change) => {
    const read = readOfTab(tabID);
    if (read && !read.finished && !read.port && change.status === "complete") watchForRedirect(read);
  });
  api.tabs.onRemoved.addListener((tabID) => {
    const read = readOfTab(tabID);
    if (read && !read.finished) {
      void finishRead(read, "tabUnavailable", { reason: "PROVIDER_TAB_CLOSED" });
    }
  });
  api.alarms.onAlarm.addListener((alarm) => { if (alarm.name === livenessAlarm) void checkHost(); });
  api.runtime.onUpdateAvailable.addListener(() => { updateWaiting = true; takeStoreUpdate(); });
  api.runtime.onStartup.addListener(connectHost);
  api.runtime.onInstalled.addListener(connectHost);

  showIcon();
  watchAppearance().catch(() => {});
  void closeLeftoverTabs();
  void api.alarms.create(livenessAlarm, { periodInMinutes: 1 });
  connectHost();
})(globalThis);
