/*
 * AUV Jimeng (即梦) credits extraction core.
 *
 * Like the other extractors, this file has no browser API dependency. It reads
 * only the exact official Jimeng home route, and only the credit balance in
 * its top bar, with the membership word of the account panel beside it. What
 * leaves is one fixed bucket identifier, a credit count and an optional fixed
 * plan word. No user name, UID, prompt, work, notification count or other page
 * text ever leaves this function.
 *
 * Layout (signed-in page, zh-CN, 2026-12-22):
 *   <div class="compact-credit-display-anchor-CkyfXV"
 *        data-main-frame-2026-credit-display-anchor>
 *     <div class="credit-amount-container-…">
 *       <svg/><div class="credit-amount-text-u_Sicg …">140</div>
 *   … <span class="membership-label-iWU07y">免费</span>   (account panel)
 * The class names end in a build hash, so only the part before it is matched.
 * Signed out, the same route shows a "登录" button and no balance.
 *
 * The balance is a count of credits that run out, with no full scale and no
 * single reset, so no percentage, total or reset time is reported.
 */
(function (root) {
  "use strict";

  const CONTRACT = Object.freeze({
    provider: "jimeng",
    schemaVersion: 1,
    sourceLayoutVersion: 1,
    origin: "https://jimeng.jianying.com",
    path: "/ai-tool/home",
    href: "https://jimeng.jianying.com/ai-tool/home",
    maximumCredits: 100000000,
  });

  const FAILURE_REASONS = Object.freeze({
    routeNotReady: "ROUTE_NOT_READY",
    providerStructureUnsupported: "PROVIDER_STRUCTURE_UNSUPPORTED",
    providerSessionUnavailable: "PROVIDER_SESSION_UNAVAILABLE",
    targetDataNotReady: "TARGET_DATA_NOT_READY",
    extractionValidationFailed: "EXTRACTION_VALIDATION_FAILED",
  });

  const BUCKET_IDS = Object.freeze(["available"]);

  // Only the word seen on the page. A paid account's word is not known yet and
  // is reported as no plan, not guessed.
  const PLAN_WORDS = Object.freeze({ "免费": "free" });
  const PLAN_VALUES = Object.freeze(Object.values(PLAN_WORDS));

  const ANCHOR_SELECTOR = "[data-main-frame-2026-credit-display-anchor]";

  function exactUsageURL(locationLike) {
    if (!locationLike || locationLike.protocol !== "https:"
        || locationLike.origin !== CONTRACT.origin) return false;
    return (locationLike.pathname === CONTRACT.path
        || locationLike.pathname === `${CONTRACT.path}/`)
      && !locationLike.search
      && !locationLike.hash;
  }

  function usageRouteState(locationLike) {
    return exactUsageURL(locationLike) ? "exact" : "rejected";
  }

  function text(element, maximum) {
    if (!element) return null;
    const value = String(element.textContent || "").replace(/\s+/g, " ").trim();
    return value && value.length <= maximum ? value : null;
  }

  // Elements with a class "<name>-<build hash>".
  function hashedClass(scope, name) {
    const pattern = new RegExp(`^${name}-[A-Za-z0-9_-]{4,12}$`);
    return Array.from(scope.querySelectorAll(`[class*="${name}-"]`))
      .filter((element) => Array.from(element.classList).some((item) => pattern.test(item)));
  }

  // Asked only when no balance is on the page: a work in the feed may carry
  // the same word as its title.
  function showsSignIn(documentLike) {
    return Array.from(documentLike.querySelectorAll('button, a, [role="button"], div, span'))
      .some((element) => element.childElementCount === 0 && text(element, 8) === "登录");
  }

  const CREDIT_UNITS = Object.freeze({ "万": 10000, "亿": 100000000 });

  // "1,247" or "1247", or shortened as "1.2万" (12000). Anything
  // else is not a credit count. The app writes the number in its own units.
  function creditCount(raw) {
    if (typeof raw !== "string") return null;
    const match = raw.trim().match(/^((?:\d{1,3}(?:,\d{3})+|\d+)(?:\.\d{1,2})?)\s*([万亿]?)$/);
    if (!match) return null;
    const number = Number(match[1].replace(/,/g, ""));
    const parsed = match[2] ? Math.round(number * CREDIT_UNITS[match[2]]) : number;
    return Number.isInteger(parsed) && parsed <= CONTRACT.maximumCredits ? parsed : null;
  }

  function availableBucket(documentLike) {
    const anchors = Array.from(documentLike.querySelectorAll(ANCHOR_SELECTOR)).slice(0, 2);
    if (anchors.length === 0) return { found: false, bucket: null };
    if (anchors.length !== 1) return { found: true, bucket: null };
    const amounts = hashedClass(anchors[0], "credit-amount-text");
    // The bar is drawn before its balance has arrived.
    if (amounts.length === 0 || (amounts.length === 1 && !text(amounts[0], 24))) {
      return { found: false, bucket: null };
    }
    const remaining = amounts.length === 1 ? creditCount(text(amounts[0], 24)) : null;
    if (remaining === null) return { found: true, bucket: null };
    return { found: true, bucket: { bucketID: "available", remainingCredits: remaining } };
  }

  function planLabel(documentLike) {
    const labels = hashedClass(documentLike, "membership-label");
    return labels.length === 1 ? PLAN_WORDS[text(labels[0], 8) || ""] || null : null;
  }

  function normalizedTimestamp(raw) {
    if (typeof raw !== "string" || raw.length > 64) return null;
    if (!/^\d{4}-\d{2}-\d{2}T/.test(raw)) return null;
    const milliseconds = Date.parse(raw);
    return Number.isFinite(milliseconds) ? new Date(milliseconds).toISOString() : null;
  }

  function validateBucket(bucket) {
    if (!bucket || Object.getPrototypeOf(bucket) !== Object.prototype) return false;
    if (Object.keys(bucket).sort().join(",") !== "bucketID,remainingCredits") return false;
    return BUCKET_IDS.includes(bucket.bucketID)
      && Number.isInteger(bucket.remainingCredits)
      && bucket.remainingCredits >= 0 && bucket.remainingCredits <= CONTRACT.maximumCredits;
  }

  function validateObservation(value) {
    if (!value || Object.getPrototypeOf(value) !== Object.prototype) return false;
    if (Object.keys(value).sort().join(",")
        !== "buckets,extractorSchemaVersion,observedAt,planLabel,sourceLayoutVersion") return false;
    if (value.planLabel !== null && !PLAN_VALUES.includes(value.planLabel)) return false;
    if (value.extractorSchemaVersion !== CONTRACT.schemaVersion) return false;
    if (value.sourceLayoutVersion !== CONTRACT.sourceLayoutVersion) return false;
    if (!normalizedTimestamp(value.observedAt)) return false;
    return Array.isArray(value.buckets) && value.buckets.length === 1
      && value.buckets.every(validateBucket);
  }

  function extract(documentLike, locationLike, now) {
    if (!exactUsageURL(locationLike)) return null;
    const { bucket } = availableBucket(documentLike);
    if (!bucket) return null;
    const observation = {
      buckets: [bucket],
      planLabel: planLabel(documentLike),
      observedAt: (now || new Date()).toISOString(),
      extractorSchemaVersion: CONTRACT.schemaVersion,
      sourceLayoutVersion: CONTRACT.sourceLayoutVersion,
    };
    // The SPA may navigate while extraction runs.
    if (!exactUsageURL(locationLike)) return null;
    return validateObservation(observation) ? observation : null;
  }

  function extractResult(documentLike, locationLike, now) {
    if (!exactUsageURL(locationLike)) {
      return { status: "routeRejected", reasonCode: FAILURE_REASONS.routeNotReady };
    }
    const observation = extract(documentLike, locationLike, now);
    if (observation) return { status: "success", observation };
    if (!exactUsageURL(locationLike)) {
      return { status: "routeRejected", reasonCode: FAILURE_REASONS.routeNotReady };
    }
    if (availableBucket(documentLike).found) {
      return {
        status: "usageUnavailable",
        reasonCode: FAILURE_REASONS.providerStructureUnsupported,
      };
    }
    if (showsSignIn(documentLike)) {
      return { status: "signInRequired", reasonCode: FAILURE_REASONS.providerSessionUnavailable };
    }
    return { status: "usageUnavailable", reasonCode: FAILURE_REASONS.targetDataNotReady };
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

  root.UMAJimengUsageExtractor = Object.freeze({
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
