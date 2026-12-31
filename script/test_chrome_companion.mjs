// The Chrome companion's service worker against a stand-in for Chrome: the
// shipped worker, loader and shared scripts run unchanged; only Chrome, the
// provider's page and the clock are played here.
//
//   node script/test_chrome_companion.mjs
import { readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import vm from "node:vm";

const root = join(dirname(fileURLToPath(import.meta.url)), "..", "BrowserExtension");
const manifest = JSON.parse(readFileSync(join(root, "Chrome/manifest.json"), "utf8"));
const extensionID = "cgjmcfncmcdflkonmiccjkbicckmllgp";
const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/;
const providers = {
  claude: { origin: "https://claude.ai", prefix: "https://claude.ai/new#settings/usage?uma_ot=", clean: "https://claude.ai/new#settings/usage" },
  gemini: { origin: "https://gemini.google.com", prefix: "https://gemini.google.com/usage#uma_ot=" },
  workbuddy: { origin: "https://www.workbuddy.cn", prefix: "https://www.workbuddy.cn/profile/plans-usage#uma_ot=" },
  libtv: { origin: "https://www.liblib.art", prefix: "https://www.liblib.art/calculation#uma_ot=" },
  grok: { origin: "https://grok.com", prefix: "https://grok.com/dashboard/usage#uma_ot=" },
  jimeng: { origin: "https://jimeng.jianying.com", prefix: "https://jimeng.jianying.com/ai-tool/home#uma_ot=" },
};
const flush = async () => { for (let i = 0; i < 60; i += 1) await Promise.resolve(); };

let context;
const own = (value) => isMessage(value) ? vm.runInContext(`(${JSON.stringify(value)})`, context) : value;
const isMessage = (value) => value && Object.getPrototypeOf(value) === Object.prototype && ("type" in value || "kind" in value);
function listeners() {
  const all = new Set();
  // Chrome hands every message over as a value of the receiver's own.
  return { addListener: (one) => all.add(one), fire: (...args) => [...all].forEach((one) => one(...args.map(own))) };
}

class World {
  constructor(previous = null) {
    Object.assign(this, {
      now: Date.parse("2026-12-22T09:00:00Z"), timers: new Map(), nextTimer: 1, hostAvailable: true, allowed: () => true,
      fromStore: previous?.fromStore ?? false, updateChecks: 0, ports: [], tabs: previous?.tabs ?? new Map(), windows: previous?.windows ?? new Map([[1, { id: 1, state: "normal", incognito: false, focused: true }]]),
      session: previous?.session ?? {}, local: previous?.local ?? {}, created: [], closed: [], reloads: 0, icons: [], titles: [], offscreen: previous?.offscreen ?? [], nextID: previous?.nextID ?? 100, dragging: 0,
    });
    this.events = Object.fromEntries(["onConnect", "onMessage", "onStartup", "onInstalled", "onUpdated", "onRemoved", "onAlarm", "onUpdateAvailable"].map((name) => [name, listeners()]));
    this.start();
  }
  storage(values) {
    const copy = (value) => value === undefined ? undefined : JSON.parse(JSON.stringify(value));
    return { get: async (key) => ({ [key]: copy(values[key]) }), set: async (more) => { Object.assign(values, copy(more)); } };
  }
  newTab(url, windowId, active) {
    const tab = { id: this.nextID++, url, windowId, active, status: "loading" };
    this.tabs.set(tab.id, tab); this.created.push(tab);
    return { ...tab };
  }
  chrome() {
    const world = this, e = this.events;
    const tabOr = (id) => { if (!world.tabs.has(id)) throw new Error(`No tab with id: ${id}.`); return world.tabs.get(id); };
    return {
      runtime: {
        id: extensionID, lastError: undefined, ...e, getURL: (path) => `chrome-extension://${extensionID}/${path}`, reload: () => { world.reloads += 1; },
        getManifest: () => (world.fromStore ? { ...manifest, update_url: "https://clients2.google.com/service/update2/crx" } : manifest),
        requestUpdateCheck: async () => { world.updateChecks += 1; return { status: "no_update" }; },
        connectNative(name) {
          if (name !== "com.silkrd.auv.chrome_bridge") throw new Error("unknown host");
          const port = { inbox: [], open: true, onMessage: listeners(), onDisconnect: listeners() };
          port.postMessage = (message) => { if (!port.open) throw new Error("closed"); port.inbox.push(JSON.parse(JSON.stringify(message))); };
          port.disconnect = () => { port.open = false; };
          world.ports.push(port);
          if (!world.hostAvailable) { port.open = false; Promise.resolve().then(() => port.onDisconnect.fire()); }
          return port;
        },
      },
      storage: { session: this.storage(this.session), local: this.storage(this.local) },
      permissions: { contains: async ({ origins }) => world.allowed(origins[0]) },
      i18n: { getUILanguage: () => world.language ?? "en-US" },
      action: {
        setIcon: async ({ path }) => { world.icons.push(path[32]); },
        setTitle: async ({ title }) => { world.titles.push(title); },
      },
      offscreen: {
        hasDocument: async () => world.offscreen.length > 0,
        createDocument: async ({ url, reasons }) => { if (world.offscreen.length) throw new Error("only one"); world.offscreen.push({ url, reasons: [...reasons] }); },
      },
      alarms: { create: async () => {}, onAlarm: e.onAlarm },
      windows: {
        getAll: async () => [...world.windows.values()].map((one) => ({ ...one })),
        get: async (id) => ({ ...world.windows.get(id) }),
        // `keepsInView`: how often this Chrome shows the window although it was
        // asked to minimize it.
        create: async ({ url, focused, state, width, height }) => {
          if (state === "minimized" && (width || height)) throw new Error("Invalid value for state");
          const id = world.nextID++;
          const shown = (world.keepsInView ?? 0) > 0 ? "normal" : state ?? "normal";
          world.windows.set(id, { id, state: shown, incognito: false, focused, temporary: true });
          if (shown === "normal") world.keepsInView -= 1;
          return { ...world.windows.get(id), tabs: [world.newTab(url, id, true)] };
        },
        update: async (id, change) => {
          world.windowChanges = [...(world.windowChanges ?? []), { id, ...change }];
          if ((world.keepsInView ?? 0) > 0) world.keepsInView -= 1;
          else Object.assign(world.windows.get(id), change);
          return { ...world.windows.get(id) };
        },
        remove: async (id) => {
          for (const tab of [...world.tabs.values()]) if (tab.windowId === id) world.tabs.delete(tab.id);
          world.windows.delete(id);
        },
      },
      tabs: {
        onUpdated: e.onUpdated, onRemoved: e.onRemoved,
        create: async ({ url, active, windowId }) => { const tab = world.newTab(url, windowId, active); await world.slowCreate; return tab; },
        get: async (id) => ({ ...tabOr(id) }),
        update: async (id, change) => Object.assign(tabOr(id), change),
        query: async ({ windowId }) => [...world.tabs.values()].filter((one) => one.windowId === windowId),
        remove: async (id) => {
          const tab = tabOr(id);
          if (world.dragging > 0) { world.dragging -= 1; throw new Error("Tabs cannot be edited right now (user may be dragging a tab)."); }
          world.tabs.delete(id); world.closed.push(id);
          if (world.windows.get(tab.windowId)?.temporary && ![...world.tabs.values()].some((one) => one.windowId === tab.windowId)) world.windows.delete(tab.windowId);
          e.onRemoved.fire(id, {});
        },
      },
    };
  }
  start() {
    const world = this;
    class FakeDate extends Date {
      constructor(...args) { super(...(args.length ? args : [world.now])); }
      static now() { return world.now; }
    }
    context = vm.createContext({
      chrome: this.chrome(), crypto, btoa, URL, URLSearchParams, TextEncoder, Date: FakeDate, console, queueMicrotask,
      setTimeout: (run, delay = 0) => { world.timers.set(world.nextTimer, { run, at: world.now + delay }); return world.nextTimer++; },
      clearTimeout: (id) => world.timers.delete(id),
      importScripts: (...files) => files.forEach((file) => {
        const path = join(root, file.startsWith("Shared/") ? file : `Chrome/${file}`);
        vm.runInContext(readFileSync(path, "utf8"), context, { filename: path });
      }),
    });
    vm.runInContext(readFileSync(join(root, "Chrome/background-loader.js"), "utf8"), context);
    this.config = context.UMA_BROWSER_CONFIG;
  }
  async advance(milliseconds) {
    const end = this.now + milliseconds;
    await flush();
    for (;;) {
      const due = [...this.timers].filter(([, one]) => one.at <= end).sort((a, b) => a[1].at - b[1].at)[0];
      if (!due) break;
      this.timers.delete(due[0]); this.now = Math.max(this.now, due[1].at); due[1].run();
      await flush();
    }
    this.now = end;
  }
  get host() { return this.ports.findLast((port) => port.open); }
  command(command, more = {}) {
    const requestID = crypto.randomUUID();
    this.host.onMessage.fire({ kind: "auvCompanionCommand", schemaVersion: 1, command, requestID, ...more });
    return requestID;
  }
  read(provider = "claude", placement = "backgroundTab") { return this.command("umaClaudeAutomaticRefresh", { provider, placement }); }
  sent(requestID) { return this.ports.flatMap((port) => port.inbox).filter((message) => message.requestID === requestID); }
  end(requestID) { return this.sent(requestID).find((message) => message.kind === "claudeBrowserTerminalPacket"); }

  // The page script's side of the read's tab.
  page(tab, provider, answer, nonce = tab.url.slice(providers[provider].prefix.length)) {
    const world = this, page = { received: [], asked: 0 };
    const clean = providers[provider].clean ?? providers[provider].prefix.split("#")[0];
    const port = {
      name: "umaClaudeOwnedProviderV2", onMessage: listeners(), onDisconnect: listeners(),
      sender: { id: extensionID, frameId: 0, origin: providers[provider].origin, url: clean, tab: { id: tab.id } },
      postMessage: (message) => {
        page.received.push(message.type);
        const reply = (type, more = {}) => Promise.resolve().then(() => port.onMessage.fire({ type, requestID: message.requestID, runtimeGenerationID: message.runtimeGenerationID, ...more }));
        if (message.type === "umaClaudeProviderOwnershipAcceptedV2") reply("umaClaudeProviderReadyV2");
        if (message.type === "umaClaudeExtractProviderUsageV2" && answer && ++page.asked === (answer.after ?? 1)) reply("umaClaudeProviderResultV2", answer.result);
        if (message.type === "umaClaudeProviderRouteEventV2" && answer) reply("umaClaudeProviderAliveV2");
      },
    };
    page.port = port;
    this.tabs.get(tab.id).url = clean;
    world.events.onConnect.fire(port);
    port.onMessage.fire({ type: "umaClaudeProviderDocumentDiscoveredV2", ownershipNonce: nonce });
    return page;
  }
  loaded(tab, url) {
    Object.assign(this.tabs.get(tab.id), { url, status: "complete" });
    this.events.onUpdated.fire(tab.id, { status: "complete" });
  }
}

const observedAt = "2026-12-22T09:00:00.000Z";
const claudeFigures = {
  fiveHour: { usedPercentage: 8, resetAt: "2026-12-22T12:00:00.000Z" }, weeklyAllModels: { usedPercentage: 41, resetAt: null },
  modelSpecificWeekly: null, observedAt, extractorSchemaVersion: 2, sourceLayoutVersion: 1,
};
const success = (observation) => ({ result: { status: "success", observation } });

const failures = [];
let count = 0;
async function check(name, body) {
  count += 1;
  try {
    const wrong = await body();
    if (wrong !== true) failures.push(`${name}\n    ${JSON.stringify(wrong)}`);
  } catch (error) { failures.push(`${name}\n    ${error.stack}`); }
}

await check("the loader matches the manifest: version, sites, page scripts", async () => {
  const { config } = new World();
  const scripts = manifest.content_scripts;
  const covered = Object.values(config.providerHostPermissions).every((site) => manifest.host_permissions.includes(site)
    && scripts.some((one) => one.matches.includes(site) && one.js.at(-1) === "Shared/content-script.js" && one.all_frames === false));
  return (config.companionVersion === manifest.version && covered && manifest.host_permissions.length === 8
    && !["tabs", "cookies", "scripting", "webRequest", "history", "<all_urls>"].some((one) => JSON.stringify(manifest.permissions.concat(manifest.host_permissions)).includes(`"${one}"`)))
    || { version: config.companionVersion, covered };
});

await check("it connects at start, says which release it is, and answers AUV's check", async () => {
  const world = new World();
  const [hello] = world.host.inbox;
  const id = world.command("umaClaudeRuntimeQualification");
  const [ready] = world.sent(id);
  return (world.ports.length === 1 && hello.kind === "auvCompanionHello" && hello.companionVersion === manifest.version
    && ready.kind === "auvCompanionReady" && ready.runtimeGenerationID === world.config.runtimeGenerationID) || { hello, ready };
});

await check("a Claude read opens a tab behind the others, sends the figures and closes the tab", async () => {
  const world = new World();
  const id = world.read();
  await flush();
  const [tab] = world.created;
  if (tab.active || tab.windowId !== 1 || !/^https:\/\/claude\.ai\/new#settings\/usage\?uma_ot=[A-Za-z0-9_-]{43}$/.test(tab.url)) return tab;
  world.page(tab, "claude", success(claudeFigures));
  await world.advance(50);
  const end = world.end(id), text = JSON.stringify(world.ports[0].inbox);
  return (world.sent(id)[0].status === "refreshStarted" && end.status === "refreshCompleted" && end.browserFamily === "chromium"
    && end.observation.kind === "claudeUsageObservation" && end.observation.schemaVersion === 2 && end.observation.requestID === id
    && uuid.test(end.observation.observationID) && end.observation.observation.fiveHour.usedPercentage === 8
    && world.closed.includes(tab.id) && world.session.auvOwnTabsV1.length === 0 && !text.includes("uma_ot") && !text.includes("https://")) || { end, closed: world.closed };
});

for (const name of Object.keys(providers).filter((one) => one !== "claude")) {
  await check(`${name} opens its own page, and figures its reader would not accept are refused`, async () => {
    const world = new World();
    const id = world.read(name);
    await flush();
    const [tab] = world.created;
    if (!tab.url.startsWith(providers[name].prefix)) return tab;
    world.page(tab, name, success(claudeFigures));
    await world.advance(50);
    const end = world.end(id);
    return (end.status === "usageUnavailable" && end.providerFailureReason === "EXTRACTION_VALIDATION_FAILED" && end.observation === null
      && world.closed.includes(tab.id)) || end;
  });
}

await check("another provider's figures ride in a field of their own", async () => {
  const common = { planLabel: null, observedAt, extractorSchemaVersion: 1, sourceLayoutVersion: 1 };
  const figures = {
    grok: { ...common, buckets: [{ bucketID: "weekly", period: "weekly", usedPercentage: 12, resetAt: null }] },
    libtv: { ...common, totalCredits: 1200, subscriptionCredits: 0, subscriptionResetAt: null, rechargeCredits: 1200, modelCardCredits: 0, freeCredits: 0, spending: null },
  };
  for (const [name, observation] of Object.entries(figures)) {
    const world = new World(); const id = world.read(name); await flush();
    world.page(world.created[0], name, success(observation));
    await world.advance(50);
    const end = world.end(id), envelope = end[`${name}Observation`];
    if (end.status !== "refreshCompleted" || end.observation !== null || envelope?.kind !== `${name}UsageObservation`
        || envelope.schemaVersion !== 1 || envelope.sourceID !== `${name}-browser-usage` || JSON.stringify(envelope.observation) !== JSON.stringify(observation)) return { name, end };
  }
  return true;
});

await check("the page may prove itself before Chrome has said which tab it is", async () => {
  const world = new World();
  let release; world.slowCreate = new Promise((resolve) => { release = resolve; });
  const id = world.read();
  await flush();
  world.page(world.created[0], "claude", success(claudeFigures));
  await flush();
  const early = world.end(id);
  release();
  await world.advance(50);
  return (!early && world.end(id)?.status === "refreshCompleted" && world.tabs.size === 0) || { early, end: world.end(id) };
});

await check("with no Chrome window, the read gets one in the Dock that goes away", async () => {
  for (const keepsInView of [0, 1]) {
    const world = new World(); world.windows.clear(); world.keepsInView = keepsInView;
    const id = world.read(); await flush();
    const [tab] = world.created;
    const window = world.windows.get(tab.windowId);
    if (!window?.temporary || window.focused || window.state !== "minimized") return { window };
    if ((world.windowChanges?.length ?? 0) !== keepsInView) return { changes: world.windowChanges };
    world.page(tab, "claude", success(claudeFigures));
    await world.advance(50);
    if (world.end(id)?.status !== "refreshCompleted" || world.windows.has(tab.windowId)) return { end: world.end(id) };
  }
  return true;
});

await check("a window that will not leave the screen is closed, and the read ends", async () => {
  const world = new World(); world.windows.clear(); world.keepsInView = 9;
  const id = world.read(); await flush(); await world.advance(1_000);
  return (world.end(id)?.status === "tabUnavailable" && world.windows.size === 0) || { end: world.end(id), windows: world.windows.size };
});

await check("with only minimized windows, three reads are tabs behind the others and no window is opened, raised or changed", async () => {
  for (const placement of ["backgroundTab", "temporaryWindow"]) {
    const world = new World(); Object.assign(world.windows.get(1), { state: "minimized", focused: false });
    const ids = ["claude", "gemini", "grok"].map((provider) => world.read(provider, placement)); await flush();
    if (world.created.length !== 3 || world.created.some((tab) => tab.windowId !== 1 || tab.active)) return { created: world.created };
    world.page(world.created[0], "claude", success(claudeFigures)); await world.advance(50);
    if (world.end(ids[0])?.status !== "refreshCompleted") return { end: world.end(ids[0]) };
    await world.advance(31_000);
    const window = world.windows.get(1);
    if (world.tabs.size || world.windows.size !== 1 || world.windowChanges || window.state !== "minimized" || window.focused) return { window, tabs: world.tabs.size };
  }
  return true;
});

await check("an incognito window is never used", async () => {
  const world = new World(); world.windows.get(1).incognito = true;
  world.read(); await flush();
  return world.created[0].windowId !== 1 || world.created;
});

await check("a page that misses the first request is asked again, and one that stays silent ends the read early", async () => {
  const slow = new World(); const slowID = slow.read(); await flush();
  slow.page(slow.created[0], "claude", { ...success(claudeFigures), after: 3 });
  await slow.advance(2_100);
  const silent = new World(); const silentID = silent.read(); await flush();
  silent.page(silent.created[0], "claude", null);
  await silent.advance(7_000);
  return (slow.end(slowID)?.status === "refreshCompleted" && silent.end(silentID)?.status === "tabUnavailable" && silent.tabs.size === 0)
    || { slow: slow.end(slowID), silent: silent.end(silentID) };
});

await check("signed out: a sign-in page ends the read at once, on its own site or another", async () => {
  for (const [provider, url] of [["gemini", undefined], ["gemini", "https://accounts.google.com/signin"], ["claude", "https://claude.ai/login?returnTo=x"], ["grok", undefined]]) {
    const world = new World(); const id = world.read(provider); await flush();
    world.loaded(world.created[0], url);
    await world.advance(1_600);
    const end = world.end(id);
    if (end?.status !== "signInRequired" || end.providerFailureReason !== "PROVIDER_SESSION_UNAVAILABLE" || world.tabs.size) return { provider, url, end };
  }
  return true;
});

await check("a page that moves to a sign-in page after it proved itself counts too", async () => {
  const world = new World(); const id = world.read("gemini"); await flush();
  const page = world.page(world.created[0], "gemini", null);
  await world.advance(500);
  page.port.onDisconnect.fire();
  world.loaded(world.created[0], undefined);
  await world.advance(1_600);
  return world.end(id)?.status === "signInRequired" || world.end(id) || "no answer";
});

await check("the sign-in page script is believed only for the read's own tab", async () => {
  const world = new World(); const id = world.read(); await flush();
  const say = (tabID) => world.events.onMessage.fire({ type: "umaProviderSignInPageV1" }, { url: "https://claude.ai/login", tab: { id: tabID } });
  say(7); await flush();
  const other = world.end(id);
  say(world.created[0].id); await flush();
  return (!other && world.end(id)?.status === "signInRequired") || { other, end: world.end(id) };
});

await check("a page that shows the person signed in is passed on once, and only after a failed read", async () => {
  const world = new World(); const id = world.read("claude"); await flush();
  const say = (url) => world.events.onMessage.fire({ type: "umaProviderSignedInPageV1" }, { id: extensionID, frameId: 0, url, tab: { id: 7 } });
  const passed = () => world.ports.flatMap((port) => port.inbox).filter((one) => one.kind === "umaProviderSignedInV1");
  say(providers.claude.clean); await flush();
  const early = passed().length;
  world.events.onMessage.fire({ type: "umaProviderSignInPageV1" }, { url: "https://claude.ai/login", tab: { id: world.created[0].id } }); await flush();
  say("https://claude.ai/login"); say("https://gemini.google.com/usage"); say(providers.claude.clean); say(providers.claude.clean); await flush();
  return (early === 0 && world.end(id)?.status === "signInRequired" && JSON.stringify(passed()) === '[{"kind":"umaProviderSignedInV1","provider":"claude"}]') || passed();
});

await check("a sign-in page the person has in front stays open and is theirs", async () => {
  const world = new World(); world.read(); await flush();
  const [tab] = world.created; world.tabs.get(tab.id).active = true;
  world.loaded(tab, "https://claude.ai/login");
  await world.advance(1_600);
  return (world.tabs.has(tab.id) && world.session.auvOwnTabsV1.length === 0) || { session: world.session };
});

await check("a usage page that is still loading is not mistaken for a sign-in page", async () => {
  const world = new World(); const id = world.read(); await flush();
  world.loaded(world.created[0], providers.claude.clean);
  await world.advance(5_000);
  return !world.end(id) || world.end(id);
});

await check("a page that never loads ends at 30 seconds, and its tab is closed", async () => {
  const world = new World(); const id = world.read();
  await world.advance(29_000);
  const early = world.end(id);
  await world.advance(1_500);
  return (!early && world.end(id)?.status === "tabUnavailable" && world.tabs.size === 0) || { early, end: world.end(id) };
});

await check("a page with the wrong code, from another tab or another provider is ignored", async () => {
  const world = new World(); const id = world.read(); await flush();
  const [tab] = world.created; const nonce = tab.url.slice(providers.claude.prefix.length);
  const wrong = world.page(tab, "claude", success(claudeFigures), "A".repeat(43));
  world.tabs.set(5, { id: 5, windowId: 1 });
  const elsewhere = world.page({ id: 5 }, "claude", success(claudeFigures), nonce);
  const foreign = world.page(tab, "gemini", success(claudeFigures), nonce);
  await flush();
  return (![wrong, elsewhere, foreign].some((page) => page.received.length) && !world.end(id)) || { wrong, elsewhere, foreign };
});

await check("closing the tab by hand ends the read", async () => {
  const world = new World(); const id = world.read(); await flush();
  world.tabs.delete(world.created[0].id); world.events.onRemoved.fire(world.created[0].id, {});
  await world.advance(50);
  return world.end(id)?.providerFailureReason === "PROVIDER_TAB_CLOSED" || world.end(id) || "no answer";
});

await check("a site Chrome does not allow opens nothing; the others still read", async () => {
  const world = new World(); world.allowed = (site) => !site.includes("grok");
  const id = world.read("grok"); await flush();
  const end = world.end(id), opened = world.created.length;
  world.read("claude"); await flush();
  return (end.status === "permissionRequired" && opened === 0 && world.created.length === 1) || { end, opened };
});

await check("three sites are read at once, each in its own tab; a fourth, or the same one twice, is refused", async () => {
  const world = new World(); const names = ["claude", "grok", "libtv"];
  const ids = names.map((name) => world.read(name)); await flush();
  const tabs = names.map((name) => world.created.find((tab) => tab.url.startsWith(providers[name].prefix)));
  const fourth = world.read("gemini"); await flush();
  if (world.created.length !== 3 || world.sent(fourth)[0].status !== "usageUnavailable") return { created: world.created.length };
  // The one that was opened first may answer last, and one may be signed out.
  world.page(tabs[2], "libtv", success({ planLabel: null, observedAt, extractorSchemaVersion: 1, sourceLayoutVersion: 1, totalCredits: 5, subscriptionCredits: 0, subscriptionResetAt: null, rechargeCredits: 5, modelCardCredits: 0, freeCredits: 0, spending: null }));
  await world.advance(50);
  const early = [world.end(ids[2])?.status, world.end(ids[0]), world.tabs.size];
  const next = world.read("gemini"); const twice = world.read("claude"); await flush();
  world.loaded(tabs[1], "https://accounts.x.ai/sign-in"); world.page(tabs[0], "claude", success(claudeFigures));
  await world.advance(1_600);
  return (early[0] === "refreshCompleted" && !early[1] && early[2] === 2 && world.sent(twice)[0].status === "usageUnavailable"
    && world.end(ids[0])?.status === "refreshCompleted" && world.end(ids[1])?.status === "signInRequired" && !world.end(next)
    && world.tabs.size === 1) || { early, ends: ids.map((id) => world.end(id)?.status), tabs: world.tabs.size };
});

await check("reads that start together without a Chrome window share one in the Dock", async () => {
  const world = new World(); world.windows.clear();
  const ids = [world.read("claude"), world.read("grok"), world.read("gemini")]; await flush();
  const shared = new Set(world.created.map((tab) => tab.windowId)).size;
  world.page(world.created[0], "claude", success(claudeFigures)); await world.advance(50);
  return (world.created.length === 3 && shared === 1 && world.end(ids[0])?.status === "refreshCompleted" && world.tabs.size === 2) || { shared, tabs: world.tabs.size };
});

await check("what a page that could not be read looked like is noted as counts only", async () => {
  const world = new World(); const id = world.read(); await flush();
  const page = world.page(world.created[0], "claude", null); await flush();
  for (const step of ["shape-s0w0p2m2t1-en", "shape-https://claude.ai", "This week 14%"]) {
    page.port.onMessage.fire({ type: "umaClaudeProviderProgressV2", requestID: id, runtimeGenerationID: world.config.runtimeGenerationID, step });
  }
  await world.advance(31_000);
  const { trace } = world.ports[0].inbox.find((message) => message.kind === "umaCompanionPageTraceV1");
  return (trace.includes("shape-s0w0p2m2t1-en+") && !/https|week/.test(trace)) || trace;
});

await check("a repeated command runs once", async () => {
  const world = new World();
  const id = crypto.randomUUID();
  const again = { kind: "auvCompanionCommand", schemaVersion: 1, command: "umaClaudeRuntimeQualification", requestID: id };
  world.host.onMessage.fire(again); world.host.onMessage.fire(again);
  return world.sent(id).length === 1 || world.sent(id);
});

await check("anything that is not exactly one of AUV's commands is ignored", async () => {
  const world = new World(); const before = world.host.inbox.length;
  for (const [command, more] of [["openUrl", {}], ["umaClaudeAutomaticRefresh", {}], ["umaClaudeAutomaticRefresh", { provider: "constructor", placement: "backgroundTab" }],
    ["umaClaudeAutomaticRefresh", { provider: "claude", placement: "foreground" }], ["umaClaudeRuntimeQualification", { url: "https://example.com" }]]) world.command(command, more);
  await flush();
  return (world.created.length === 0 && world.host.inbox.length === before) || world.host.inbox;
});

await check("AUV can call a read off, also while its tab is still opening", async () => {
  const world = new World(); const id = world.read(); await flush();
  const close = world.command("umaClaudeCloseOwnedUsageTab", { targetRequestID: id }); await world.advance(50);
  const other = world.command("umaClaudeCloseOwnedUsageTab", { targetRequestID: id }); await flush();
  const first = world.end(close)?.status === "ownedTabClosed" && world.end(close).targetRequestID === id && !world.end(id)
    && world.tabs.size === 0 && world.end(other)?.status === "ownedTabOwnershipLost";
  let release; world.slowCreate = new Promise((resolve) => { release = resolve; });
  const late = world.read(); await flush();
  world.command("umaClaudeCloseOwnedUsageTab", { targetRequestID: late }); await flush();
  release(); await world.advance(50);
  return (first && world.tabs.size === 0) || { close: world.end(close), other: world.end(other), tabs: [...world.tabs] };
});

await check("a tab left behind by a stopped worker, or while the person dragged a tab, is closed later", async () => {
  const world = new World(); world.tabs.set(3, { id: 3, windowId: 1, url: "https://example.com" });
  world.read(); await flush();
  const next = new World(world); await next.advance(50);
  if (next.tabs.size !== 1 || !next.tabs.has(3)) return { tabs: [...next.tabs] };
  next.dragging = 4;
  const id = next.read(); await flush();
  next.page(next.created[0], "claude", success(claudeFigures)); await next.advance(3_000);
  const kept = next.tabs.has(next.created[0].id) && next.end(id)?.status === "refreshCompleted";
  next.read(); await next.advance(50);
  return (kept && !next.tabs.has(next.created[0].id) && next.tabs.has(3)) || { kept, tabs: [...next.tabs] };
});

await check("losing AUV's program ends the read, closes its tab and connects again", async () => {
  const world = new World(); world.read(); await flush();
  const { host } = world; host.open = false; host.onDisconnect.fire();
  await world.advance(100);
  return (world.tabs.size === 0 && world.ports.length === 2 && world.host.inbox[0].kind === "auvCompanionHello") || { ports: world.ports.length };
});

await check("the icon is grey until AUV uses the extension, then blue, brighter on a dark Chrome", async () => {
  const world = new World(); await flush();
  const use = (inUse, more = {}) => world.host.onMessage.fire({ kind: "auvCompanionUse", schemaVersion: 1, inUse, ...more });
  const page = (dark, url = `chrome-extension://${extensionID}/appearance.html`) => world.events.onMessage.fire({ type: "auvAppearanceV1", dark }, { id: extensionID, url });
  use(true); page(true); page(true); page(false, "https://claude.ai/new"); use(false); page(false); use(true); use("yes"); use(false, { more: 1 });
  await flush();
  const { host } = world; host.open = false; host.onDisconnect.fire(); await flush();
  const seen = world.icons.map((path) => path.replace(/^icons\/|-32\.png$/g, "")).join();
  return (seen === "off,light,dark,off,light,off" && world.titles.at(-1) === "AUV isn't connected"
    && world.offscreen.length === 1 && world.offscreen[0].url === "appearance.html" && world.offscreen[0].reasons[0] === "MATCH_MEDIA") || { seen, titles: world.titles, offscreen: world.offscreen };
});

await check("a restarted worker keeps to what was known of Chrome's appearance", async () => {
  const world = new World(); await flush();
  world.events.onMessage.fire({ type: "auvAppearanceV1", dark: true }, { id: extensionID, url: `chrome-extension://${extensionID}/appearance.html` }); await flush();
  const next = new World(world); await flush();
  next.host.onMessage.fire({ kind: "auvCompanionUse", schemaVersion: 1, inUse: true });
  return (next.icons.at(-1) === "icons/dark-32.png" && next.offscreen.length === 1) || next.icons;
});

await check("without AUV's program it tries again more and more slowly", async () => {
  const world = new World(); world.hostAvailable = false; world.host.open = false; world.ports[0].onDisconnect.fire();
  await world.advance(300_000);
  return world.ports.length <= 9 || { ports: world.ports.length };
});

await check("a program that no longer answers is replaced; one that answers is kept", async () => {
  const world = new World(); const tick = () => world.events.onAlarm.fire({ name: "auvLiveness" });
  tick(); const ping = world.host.inbox.at(-1);
  world.host.onMessage.fire({ kind: "auvCompanionPong", schemaVersion: 1, pingID: ping.pingID }); await world.advance(9_000);
  const kept = world.ports.length === 1;
  tick(); await world.advance(9_000);
  return (ping.kind === "auvCompanionPing" && kept && world.ports.length === 2 && !world.ports[0].open) || { ports: world.ports.length };
});

await check("AUV's update reloads it once, never during a read", async () => {
  const world = new World(); world.read(); await flush();
  world.command("umaClaudeReloadCompanion"); await flush();
  const during = world.reloads;
  await world.advance(31_000);
  world.command("umaClaudeReloadCompanion"); await flush(); world.command("umaClaudeReloadCompanion"); await flush();
  return (during === 0 && world.reloads === 1) || { during, reloads: world.reloads };
});

await check("the store's copy asks Chrome for its update instead, and takes it only between reads", async () => {
  const before = new World(); before.fromStore = true;
  const world = new World(before); world.read(); await flush();
  world.events.onUpdateAvailable.fire({ version: "9.0" }); await flush();
  const during = world.reloads;
  await world.advance(31_000);
  world.command("umaClaudeReloadCompanion"); await flush();
  const asked = [world.updateChecks, world.reloads];
  world.events.onAlarm.fire({ name: "auvLiveness" }); await flush();
  const plain = new World(); plain.events.onUpdateAvailable.fire({ version: "9.0" }); await flush();
  return (during === 0 && asked[0] === 1 && asked[1] === 0 && world.reloads === 1 && plain.reloads === 1) || { during, asked, reloads: world.reloads };
});

await check("the popup is told how things stand, and nobody else is", async () => {
  const world = new World(); await flush();
  const ask = (url = `chrome-extension://${extensionID}/popup.html`) => {
    let answer; world.events.onMessage.fire({ type: "auvStatusV1" }, { id: extensionID, url }, (value) => { answer = value?.status; }); return answer;
  };
  const fresh = ask();
  const use = (inUse) => world.host.onMessage.fire({ kind: "auvCompanionUse", schemaVersion: 1, inUse });
  use(false); const idle = ask(); use(true); const inUse = ask();
  const page = ask("https://claude.ai/new");
  const { host } = world; world.hostAvailable = false; host.open = false; host.onDisconnect.fire(); await flush();
  const gone = ask();
  return (fresh === "noApp" && idle === "idle" && inUse === "inUse" && page === undefined && gone === "noApp") || { fresh, idle, inUse, page, gone };
});

if (failures.length) { console.error(`${failures.length} of ${count} failed\n- ${failures.join("\n- ")}`); process.exit(1); }
console.log(`Chrome companion: ${count} checks passed`);
