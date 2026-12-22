// The cases behind script/test_web_extractors.sh. Each one runs a shipped
// extractor on a fixture page and compares the whole result, so a field that
// should not leave the page fails the case as much as a wrong number does.
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { createRequire } from "node:module";
import { join } from "node:path";
import { runInThisContext } from "node:vm";

const [root, cache] = process.argv.slice(2);
if (!root || !cache) {
  console.error("Run script/test_web_extractors.sh instead.");
  process.exit(2);
}
const { JSDOM } = createRequire(join(cache, "package.json"))("jsdom");
const now = new Date("2026-12-22T16:40:00Z");

const read = (values, planLabel = null) => ({
  status: "success",
  observation: {
    buckets: [values],
    planLabel,
    observedAt: now.toISOString(),
    extractorSchemaVersion: 1,
    sourceLayoutVersion: 1,
  },
});
const unavailable = (reasonCode) => ({ status: "usageUnavailable", reasonCode });
const notReady = unavailable("TARGET_DATA_NOT_READY");
const unsupported = unavailable("PROVIDER_STRUCTURE_UNSUPPORTED");
const signIn = { status: "signInRequired", reasonCode: "PROVIDER_SESSION_UNAVAILABLE" };
const rejected = { status: "routeRejected", reasonCode: "ROUTE_NOT_READY" };

const suites = [
  {
    name: "Grok",
    file: "grok-usage-extractor.js",
    global: "UMAGrokUsageExtractor",
    fixtures: "GrokUsage",
    url: "https://grok.com/dashboard/usage",
    cases: [
      ["weekly pool and reset day", "weekly", read({
        bucketID: "weekly", period: "weekly", usedPercentage: 42.4, resetAt: "2026-12-28T00:00:00.000Z",
      })],
      ["monthly pool, reset next year", "monthly", read({
        bucketID: "monthly", period: "monthly", usedPercentage: 0.3, resetAt: "2027-01-09T00:00:00.000Z",
      })],
      ["reset without a day is left out", "no-reset", read({
        bucketID: "weekly", period: "weekly", usedPercentage: 100, resetAt: null,
      })],
      ["card not rendered yet", "loading", notReady],
      ["figure and meter disagree", "mismatch", unsupported],
      ["figure counts what is left", "remaining", unsupported],
      ["signed out", "loading", signIn, "https://accounts.x.ai/sign-in?redirect=grok-com"],
      ["another dashboard page", "weekly", rejected, "https://grok.com/dashboard"],
      ["home page", "weekly", rejected, "https://grok.com/"],
      ["query on the route", "weekly", rejected, "https://grok.com/dashboard/usage?x=1"],
      ["fragment on the route", "weekly", rejected, "https://grok.com/dashboard/usage#x"],
      ["another origin", "weekly", rejected, "https://x.ai/dashboard/usage"],
      ["plain http", "weekly", rejected, "http://grok.com/dashboard/usage"],
    ],
  },
  {
    name: "Jimeng",
    file: "jimeng-usage-extractor.js",
    global: "UMAJimengUsageExtractor",
    fixtures: "JimengUsage",
    url: "https://jimeng.jianying.com/ai-tool/home",
    cases: [
      ["balance and free plan", "free", read({ bucketID: "available", remainingCredits: 1360 }, "free")],
      ["empty balance, unknown plan word", "empty", read({ bucketID: "available", remainingCredits: 0 })],
      ["shortened balance", "shortened", read({ bucketID: "available", remainingCredits: 12000 }, "free")],
      ["balance not arrived yet", "loading", notReady],
      ["signed out", "signed-out", signIn],
      ["another page", "free", rejected, "https://jimeng.jianying.com/ai-tool/generate"],
      ["query on the route", "free", rejected, "https://jimeng.jianying.com/ai-tool/home?x=1"],
      ["fragment on the route", "free", rejected, "https://jimeng.jianying.com/ai-tool/home#x"],
      ["another origin", "free", rejected, "https://www.jianying.com/ai-tool/home"],
    ],
  },
];

let passed = 0;
let failed = 0;
for (const suite of suites) {
  const path = join(root, "BrowserExtension/Shared", suite.file);
  runInThisContext(readFileSync(path, "utf8"), { filename: path });
  const extractor = globalThis[suite.global];
  for (const [name, fixture, expected, url = suite.url] of suite.cases) {
    const html = readFileSync(join(root, "Tests/Fixtures", suite.fixtures, `${fixture}.html`), "utf8");
    const { document } = new JSDOM(html).window;
    try {
      assert.deepEqual(extractor.extractResult(document, new URL(url), now), expected);
      passed += 1;
      console.log(`ok    ${suite.name}: ${name}`);
    } catch (error) {
      failed += 1;
      console.log(`FAIL  ${suite.name}: ${name}\n${error.message}`);
    }
  }
}
// The same written number means the same count in every credits extractor.
for (const [file, global] of [
  ["workbuddy-usage-extractor.js", "UMAWorkBuddyUsageExtractor"],
  ["libtv-usage-extractor.js", "UMALibTVUsageExtractor"],
  ["jimeng-usage-extractor.js", "UMAJimengUsageExtractor"],
]) {
  const path = join(root, "BrowserExtension/Shared", file);
  runInThisContext(readFileSync(path, "utf8"), { filename: path });
  for (const [written, expected] of [
    ["1,247", 1247], ["1.2万", 12000], ["1.15 万", 11500], ["12万", 120000], ["22万", 220000],
    ["100万", 1000000], ["1亿", 100000000], ["2亿", null], ["1.2千", null], ["万", null], ["-1万", null], ["1.2万+", null],
  ]) {
    const actual = globalThis[global].creditCount(written);
    if (actual === expected) { passed += 1; continue; }
    failed += 1;
    console.log(`FAIL  ${file}: "${written}" read as ${actual}, not ${expected}`);
  }
}
console.log(`\n${passed} passed, ${failed} failed`);
process.exit(failed === 0 ? 0 : 1);
