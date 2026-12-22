/*
 * AUV WorkBuddy credits extraction core.
 *
 * Like the Claude and Gemini extractors, this file has no browser API
 * dependency. It reads only the exact official "套餐与积分" (plans and
 * credits) route of the WorkBuddy user centre, and only two fixed regions of
 * it: the available-credits total and the plan-credits block. What leaves is
 * one or two fixed bucket identifiers, credit counts, a bounded used
 * percentage and an optional monthly refresh time. No account name, task,
 * order, reward-credit title or any other page text ever leaves this
 * function.
 *
 * Layout (signed-in page, zh-CN, user centre build a335464e, 2026-12-19):
 *   <section class="buddy-one-credits">
 *     <div class="buddy-one-credits__eyebrow">可用积分 …</div>
 *     <div class="buddy-one-credits__total">1,247<span> / 1,247</span></div>
 *     … breakdown: 套餐基础积分 500 / 购买积分 0 / 平台奖励积分 747 (ignored)
 *   <section class="buddy-one-platform-credits">
 *     <h3>套餐积分</h3><span>下次刷新时间：2027/01/01 00:00:00</span>
 *     <div class="buddy-one-credit-line">
 *       <span>基础积分</span> <span>已用 0 / 500 积分</span> <span>剩余 500</span>
 * While the page loads, the same sections render as a skeleton under
 * `.plans-usage-cn__skeleton-root`; nothing is read from it.
 *
 * "monthly" is the plan's own credits, which refresh each month; "total" is
 * every credit the account can spend now (plan, purchased and reward
 * credits), which has no single reset.
 */
(function (root) {
  "use strict";

  const CONTRACT = Object.freeze({
    provider: "workbuddy",
    schemaVersion: 1,
    sourceLayoutVersion: 1,
    origin: "https://www.workbuddy.cn",
    path: "/profile/plans-usage",
    href: "https://www.workbuddy.cn/profile/plans-usage",
    maximumCreditLines: 8,
    maximumCredits: 100000000,
  });

  const FAILURE_REASONS = Object.freeze({
    routeNotReady: "ROUTE_NOT_READY",
    providerStructureUnsupported: "PROVIDER_STRUCTURE_UNSUPPORTED",
    providerSessionUnavailable: "PROVIDER_SESSION_UNAVAILABLE",
    targetDataNotReady: "TARGET_DATA_NOT_READY",
    extractionValidationFailed: "EXTRACTION_VALIDATION_FAILED",
  });

  const BUCKET_IDS = Object.freeze(["monthly", "total"]);
  const PERIODS = Object.freeze({ monthly: "monthly", total: "unknown" });

  // A monthly refresh can be no further ahead than a month and a day.
  const MONTHLY_RESET_HORIZON_MINUTES = 32 * 24 * 60;

  const PLAN_WORDS = Object.freeze({
    "体验版": "trial",
    "标准版": "standard",
    "高级版": "advanced",
    "旗舰版": "flagship",
    "团队版": "team",
  });
  const PLAN_VALUES = Object.freeze(Object.values(PLAN_WORDS));

  function exactUsageURL(locationLike) {
    if (!locationLike || locationLike.protocol !== "https:"
        || locationLike.origin !== CONTRACT.origin) return false;
    return (locationLike.pathname === CONTRACT.path
        || locationLike.pathname === `${CONTRACT.path}/`)
      && !locationLike.search
      && !locationLike.hash;
  }

  // The signed-out page replaces itself with /login/?…redirect_uri=… on the
  // same origin.
  function loginRoute(locationLike) {
    return Boolean(locationLike) && locationLike.protocol === "https:"
      && locationLike.origin === CONTRACT.origin
      && /^\/login(\/|$)/.test(locationLike.pathname || "");
  }

  function usageRouteState(locationLike) {
    if (exactUsageURL(locationLike)) return "exact";
    if (loginRoute(locationLike)) return "signIn";
    return "rejected";
  }

  function text(element, maximum) {
    if (!element) return null;
    const value = String(element.textContent || "").replace(/\s+/g, " ").trim();
    return value && value.length <= maximum ? value : null;
  }

  function hasLoginForm(documentLike) {
    return Boolean(documentLike.querySelector(
      'input[type="password"], input[autocomplete="current-password"]'
    ));
  }

  function isLoading(documentLike) {
    return Boolean(documentLike.querySelector(".plans-usage-cn__skeleton-root"));
  }

  const CREDIT_UNITS = Object.freeze({ "万": 10000, "亿": 100000000 });

  // "1,247", "1247" or "12.5", or shortened as "1.2万" (12000). Anything
  // else is not a credit count. The app writes the number in its own units.
  function creditCount(raw) {
    if (typeof raw !== "string") return null;
    const match = raw.trim().match(/^((?:\d{1,3}(?:,\d{3})+|\d+)(?:\.\d{1,2})?)\s*([万亿]?)$/);
    if (!match) return null;
    const number = Number(match[1].replace(/,/g, ""));
    const parsed = match[2] ? Math.round(number * CREDIT_UNITS[match[2]]) : number;
    return Number.isFinite(parsed) && parsed >= 0 && parsed <= CONTRACT.maximumCredits
      ? parsed : null;
  }

  function usedPercentage(used, total) {
    // "0 / 0": an account with nothing left to spend is all used.
    if (total === 0 && used === 0) return 100;
    if (!(total > 0) || used < 0 || used > total) return null;
    return Math.round((used / total) * 1000) / 10;
  }

  // "1,247 / 1,247": available over total.
  function totalBucket(documentLike) {
    const sections = Array.from(documentLike.querySelectorAll("section.buddy-one-credits")).slice(0, 2);
    if (sections.length !== 1) return { found: sections.length > 0, bucket: null };
    const section = sections[0];
    const eyebrow = text(section.querySelector(".buddy-one-credits__eyebrow"), 32);
    if (!eyebrow || !eyebrow.startsWith("可用积分")) return { found: true, bucket: null };
    const totals = Array.from(section.querySelectorAll(".buddy-one-credits__total")).slice(0, 2);
    if (totals.length !== 1) return { found: true, bucket: null };
    const match = (text(totals[0], 48) || "").match(/^([\d,.]+\s*[万亿]?)\s*\/\s*([\d,.]+\s*[万亿]?)$/);
    if (!match) return { found: true, bucket: null };
    const remaining = creditCount(match[1]);
    const total = creditCount(match[2]);
    if (remaining === null || total === null || remaining > total) {
      return { found: true, bucket: null };
    }
    const percentage = usedPercentage(total - remaining, total);
    if (percentage === null) return { found: true, bucket: null };
    return {
      found: true,
      bucket: {
        bucketID: "total",
        period: PERIODS.total,
        usedPercentage: percentage,
        remainingCredits: remaining,
        totalCredits: total,
        resetAt: null,
      },
    };
  }

  // "2027/01/01 00:00:00" is China time: the page shows the server's
  // wall-clock string as it is (plus a second), whatever the viewer's zone.
  const CHINA_OFFSET_MINUTES = 8 * 60;
  function refreshDate(raw, now) {
    const match = String(raw || "").match(
      /^下次刷新时间[：:]\s*(\d{4})\/(\d{1,2})\/(\d{1,2})\s+(\d{1,2}):(\d{2})(?::(\d{2}))?$/
    );
    if (!match) return null;
    const [year, month, day, hour, minute, second] = match.slice(1).map((part) => Number(part || 0));
    const wall = new Date(Date.UTC(year, month - 1, day, hour, minute, second));
    if (!Number.isFinite(wall.getTime()) || hour > 23 || minute > 59 || second > 59
        || wall.getUTCFullYear() !== year || wall.getUTCMonth() !== month - 1 || wall.getUTCDate() !== day) {
      return null;
    }
    const date = new Date(wall.getTime() - CHINA_OFFSET_MINUTES * 60000);
    const ahead = (date.getTime() - now.getTime()) / 60000;
    if (ahead < -1 || ahead > MONTHLY_RESET_HORIZON_MINUTES) return null;
    return date.toISOString();
  }

  // Every line of the plan-credits block counts: "已用 0 / 500 积分".
  function monthlyBucket(documentLike, now) {
    const sections = Array.from(documentLike.querySelectorAll("section.buddy-one-platform-credits")).slice(0, 2);
    if (sections.length === 0) return { found: false, bucket: null };
    if (sections.length !== 1) return { found: true, bucket: null };
    const section = sections[0];
    const title = text(section.querySelector(".buddy-one-platform-credits__title-row h3"), 16);
    if (title !== "套餐积分") return { found: true, bucket: null };
    const lines = Array.from(section.querySelectorAll(".buddy-one-credit-line"));
    if (lines.length === 0 || lines.length > CONTRACT.maximumCreditLines) {
      return { found: true, bucket: null };
    }
    let used = 0;
    let total = 0;
    for (const line of lines) {
      const usage = Array.from(line.querySelectorAll(".buddy-one-credit-line__mid > *"))
        .map((node) => text(node, 48) || "")
        .map((value) => value.match(/^已用\s*([\d,.]+\s*[万亿]?)\s*\/\s*([\d,.]+\s*[万亿]?)\s*积分$/))
        .filter(Boolean);
      if (usage.length !== 1) return { found: true, bucket: null };
      const lineUsed = creditCount(usage[0][1]);
      const lineTotal = creditCount(usage[0][2]);
      if (lineUsed === null || lineTotal === null || lineUsed > lineTotal) {
        return { found: true, bucket: null };
      }
      used += lineUsed;
      total += lineTotal;
    }
    const percentage = usedPercentage(used, total);
    if (percentage === null) return { found: true, bucket: null };
    const refreshTexts = Array.from(section.querySelectorAll(".buddy-one-platform-credits__title-row > span"))
      .map((node) => text(node, 48))
      .filter((value) => value && value.startsWith("下次刷新时间"));
    const resetAt = refreshTexts.length === 1 ? refreshDate(refreshTexts[0], now) : null;
    return {
      found: true,
      bucket: {
        bucketID: "monthly",
        period: PERIODS.monthly,
        usedPercentage: percentage,
        remainingCredits: Math.round((total - used) * 100) / 100,
        totalCredits: total,
        resetAt,
      },
    };
  }

  // The plan name on the current-plan card ("体验版"), as a fixed word.
  function planLabel(documentLike) {
    const card = documentLike.querySelector("section.plans-usage__current-card");
    if (!card) return null;
    const found = new Set();
    for (const node of Array.from(card.querySelectorAll("div, span, strong, h2, h3, p")).slice(0, 256)) {
      if (node.childElementCount > 0) continue;
      const word = PLAN_WORDS[text(node, 8) || ""];
      if (word) found.add(word);
    }
    return found.size === 1 ? Array.from(found)[0] : null;
  }

  function normalizedTimestamp(raw) {
    if (typeof raw !== "string" || raw.length > 64) return null;
    if (!/^\d{4}-\d{2}-\d{2}T/.test(raw)) return null;
    const milliseconds = Date.parse(raw);
    return Number.isFinite(milliseconds) ? new Date(milliseconds).toISOString() : null;
  }

  function validCredits(value) {
    return typeof value === "number" && Number.isFinite(value)
      && value >= 0 && value <= CONTRACT.maximumCredits;
  }

  function validateBucket(bucket) {
    if (!bucket || Object.getPrototypeOf(bucket) !== Object.prototype) return false;
    if (Object.keys(bucket).sort().join(",")
        !== "bucketID,period,remainingCredits,resetAt,totalCredits,usedPercentage") return false;
    if (!BUCKET_IDS.includes(bucket.bucketID)) return false;
    if (bucket.period !== PERIODS[bucket.bucketID]) return false;
    if (typeof bucket.usedPercentage !== "number" || !Number.isFinite(bucket.usedPercentage)
        || bucket.usedPercentage < 0 || bucket.usedPercentage > 100) return false;
    if (!validCredits(bucket.remainingCredits) || !validCredits(bucket.totalCredits)
        || bucket.totalCredits < 0 || bucket.remainingCredits > bucket.totalCredits) return false;
    if (bucket.bucketID === "total" && bucket.resetAt !== null) return false;
    return bucket.resetAt === null || normalizedTimestamp(bucket.resetAt) !== null;
  }

  function validateObservation(value) {
    if (!value || Object.getPrototypeOf(value) !== Object.prototype) return false;
    const keys = Object.keys(value).sort().join(",");
    if (keys !== "buckets,extractorSchemaVersion,observedAt,planLabel,sourceLayoutVersion") return false;
    if (value.planLabel !== null && !PLAN_VALUES.includes(value.planLabel)) return false;
    if (value.extractorSchemaVersion !== CONTRACT.schemaVersion) return false;
    if (value.sourceLayoutVersion !== CONTRACT.sourceLayoutVersion) return false;
    if (!normalizedTimestamp(value.observedAt)) return false;
    if (!Array.isArray(value.buckets) || value.buckets.length === 0
        || value.buckets.length > BUCKET_IDS.length) return false;
    if (new Set(value.buckets.map((bucket) => bucket?.bucketID)).size !== value.buckets.length) return false;
    // The total is what the card is for; a monthly line alone is not enough.
    if (!value.buckets.some((bucket) => bucket?.bucketID === "total")) return false;
    return value.buckets.every(validateBucket);
  }

  function read(documentLike, now) {
    const monthly = monthlyBucket(documentLike, now);
    const total = totalBucket(documentLike);
    return { monthly, total };
  }

  function extract(documentLike, locationLike, now) {
    if (!exactUsageURL(locationLike) || hasLoginForm(documentLike) || isLoading(documentLike)) {
      return null;
    }
    const moment = now || new Date();
    const { monthly, total } = read(documentLike, moment);
    // A plan block that is there but cannot be read fails the whole reading:
    // the card must never show only part of what the page says.
    if (!total.bucket || (monthly.found && !monthly.bucket)) return null;
    const buckets = monthly.bucket ? [monthly.bucket, total.bucket] : [total.bucket];
    const observation = {
      buckets,
      planLabel: planLabel(documentLike),
      observedAt: moment.toISOString(),
      extractorSchemaVersion: CONTRACT.schemaVersion,
      sourceLayoutVersion: CONTRACT.sourceLayoutVersion,
    };
    // The SPA may navigate while extraction runs.
    if (!exactUsageURL(locationLike) || hasLoginForm(documentLike)) return null;
    return validateObservation(observation) ? observation : null;
  }

  function extractResult(documentLike, locationLike, now) {
    if (loginRoute(locationLike) || (exactUsageURL(locationLike) && hasLoginForm(documentLike))) {
      return { status: "signInRequired", reasonCode: FAILURE_REASONS.providerSessionUnavailable };
    }
    if (!exactUsageURL(locationLike)) {
      return { status: "routeRejected", reasonCode: FAILURE_REASONS.routeNotReady };
    }
    if (isLoading(documentLike)) {
      return { status: "usageUnavailable", reasonCode: FAILURE_REASONS.targetDataNotReady };
    }
    const observation = extract(documentLike, locationLike, now);
    if (observation) return { status: "success", observation };
    if (!exactUsageURL(locationLike)) {
      return { status: "routeRejected", reasonCode: FAILURE_REASONS.routeNotReady };
    }
    const { monthly, total } = read(documentLike, now || new Date());
    return {
      status: "usageUnavailable",
      reasonCode: monthly.found || total.found
        ? FAILURE_REASONS.providerStructureUnsupported
        : FAILURE_REASONS.targetDataNotReady,
    };
  }

  // Two equal readings, apart from the extraction time, confirm a result.
  function stableProjection(observation) {
    if (!observation) return null;
    return JSON.stringify({
      buckets: observation.buckets,
      planLabel: observation.planLabel,
      extractorSchemaVersion: observation.extractorSchemaVersion,
      sourceLayoutVersion: observation.sourceLayoutVersion,
    });
  }

  root.UMAWorkBuddyUsageExtractor = Object.freeze({
    CONTRACT,
    FAILURE_REASONS,
    BUCKET_IDS,
    exactUsageURL,
    usageViewURL: exactUsageURL,
    usageRouteState,
    creditCount,
    normalizedTimestamp,
    validateObservation,
    extract,
    extractResult,
    stableProjection,
  });
})(globalThis);
