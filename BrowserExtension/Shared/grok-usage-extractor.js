/*
 * AUV Grok usage extraction core.
 *
 * Like the Claude, Gemini and WorkBuddy extractors, this file has no browser
 * API dependency. It reads only the exact official "Usage & Billing" route of
 * the Grok dashboard, and only one card on it: the plan's included usage. On
 * The X Subscription that one pool covers Grok, Grok Bot and Grok Build. What
 * leaves is one fixed bucket identifier, its fixed period, a bounded used
 * percentage and an optional reset time. No workspace or account name, spend,
 * credit balance, token count, usage event or other page text ever leaves this
 * function.
 *
 * Layout (signed-in page, English, 2026-12-22):
 *   <div data-slot="card" role="region" aria-label="Weekly included usage">
 *     <div data-slot="summary-card-title">Weekly included usage</div>
 *     <div data-slot="summary-card-value">
 *       <div data-slot="summary-card-number">0%</div>
 *       <div data-slot="summary-card-qualifier">used</div></div>
 *     <div role="meter" data-slot="meter" aria-label="Weekly included usage"
 *          aria-valuemin="0" aria-valuemax="100" aria-valuenow="0">
 *     <div data-slot="summary-card-footer">Resets Dec 28, 2026 (UTC)</div>
 * The page's code names the same card "Monthly included usage" for a plan
 * whose pool is monthly. "Additional usage" beside it is paid spend (ignored).
 *
 * The figure and the meter must agree, so a card that is only half rendered,
 * or one whose number means something else, is not read.
 */
(function (root) {
  "use strict";

  const CONTRACT = Object.freeze({
    provider: "grok",
    schemaVersion: 1,
    sourceLayoutVersion: 1,
    origin: "https://grok.com",
    path: "/dashboard/usage",
    href: "https://grok.com/dashboard/usage",
  });

  const FAILURE_REASONS = Object.freeze({
    routeNotReady: "ROUTE_NOT_READY",
    providerStructureUnsupported: "PROVIDER_STRUCTURE_UNSUPPORTED",
    providerSessionUnavailable: "PROVIDER_SESSION_UNAVAILABLE",
    targetDataNotReady: "TARGET_DATA_NOT_READY",
    extractionValidationFailed: "EXTRACTION_VALIDATION_FAILED",
  });

  const DAY_MINUTES = 24 * 60;
  // A reset can be no further ahead than its window is long, plus a day for
  // the date-only text.
  const BUCKETS = Object.freeze({
    weekly: Object.freeze({ label: "Weekly included usage", horizonMinutes: 8 * DAY_MINUTES }),
    monthly: Object.freeze({ label: "Monthly included usage", horizonMinutes: 32 * DAY_MINUTES }),
  });
  const BUCKET_IDS = Object.freeze(Object.keys(BUCKETS));

  const MONTHS = Object.freeze([
    "jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec",
  ]);

  // The figure is rounded for display; the meter may carry the decimals.
  const MAXIMUM_ROUNDING = 1;

  function exactUsageURL(locationLike) {
    if (!locationLike || locationLike.protocol !== "https:"
        || locationLike.origin !== CONTRACT.origin) return false;
    return (locationLike.pathname === CONTRACT.path
        || locationLike.pathname === `${CONTRACT.path}/`)
      && !locationLike.search
      && !locationLike.hash;
  }

  // Signed out, the dashboard sends the page to accounts.x.ai/sign-in.
  function signInRoute(locationLike) {
    return Boolean(locationLike) && locationLike.protocol === "https:"
      && locationLike.origin === "https://accounts.x.ai"
      && /^\/sign-in(\/|$)/.test(locationLike.pathname || "");
  }

  function usageRouteState(locationLike) {
    if (exactUsageURL(locationLike)) return "exact";
    if (signInRoute(locationLike)) return "signIn";
    return "rejected";
  }

  function text(element, maximum) {
    if (!element) return null;
    const value = String(element.textContent || "").replace(/\s+/g, " ").trim();
    return value && value.length <= maximum ? value : null;
  }

  function only(scope, selector) {
    const found = Array.from(scope.querySelectorAll(selector)).slice(0, 2);
    return found.length === 1 ? found[0] : null;
  }

  function hasLoginForm(documentLike) {
    return Boolean(documentLike.querySelector(
      'input[type="password"], input[autocomplete="current-password"]'
    ));
  }

  // Once the plan is in use the meter carries a raw number, such as
  // "7.123456789012345" or "5e-7" (signed-in page, 2026-12-31).
  function boundedPercentage(raw) {
    if (typeof raw !== "string" || raw.length > 32
        || !/^\d{1,3}(?:\.\d+)?(?:e-\d{1,2})?$/.test(raw.trim())) return null;
    const value = Number(raw.trim());
    return Number.isFinite(value) && value >= 0 && value <= 100 ? value : null;
  }

  // "Resets Dec 28, 2026 (UTC)" or "Resets Dec 28 (UTC)". The page gives the
  // day only, so the time is that day's start in UTC, never a guessed hour.
  function resetDate(raw, now, horizonMinutes) {
    const match = String(raw || "").match(
      /^Resets ([A-Z][a-z]{2}) (\d{1,2})(?:, (\d{4}))? \(UTC\)$/
    );
    if (!match) return null;
    const month = MONTHS.indexOf(match[1].toLowerCase());
    const day = Number(match[2]);
    if (month < 0) return null;
    const years = match[3]
      ? [Number(match[3])] : [now.getUTCFullYear(), now.getUTCFullYear() + 1];
    for (const year of years) {
      const date = new Date(Date.UTC(year, month, day));
      if (date.getUTCMonth() !== month || date.getUTCDate() !== day) continue;
      const ahead = (date.getTime() - now.getTime()) / 60000;
      // On its last day the reset day has already begun.
      if (ahead >= -DAY_MINUTES && ahead <= horizonMinutes) return date.toISOString();
    }
    return null;
  }

  function cards(documentLike) {
    return BUCKET_IDS.flatMap((bucketID) => Array.from(documentLike.querySelectorAll(
      `[data-slot="card"][role="region"][aria-label="${BUCKETS[bucketID].label}"]`
    )).slice(0, 2).map((card) => ({ bucketID, card })));
  }

  function bucketFromCard({ bucketID, card }, now) {
    const { label, horizonMinutes } = BUCKETS[bucketID];
    if (text(only(card, '[data-slot="summary-card-title"]'), 40) !== label) return null;
    if (text(only(card, '[data-slot="summary-card-qualifier"]'), 16) !== "used") return null;
    const figure = (text(only(card, '[data-slot="summary-card-number"]'), 12) || "")
      .match(/^(<?)\s*(\d{1,3}(?:\.\d+)?)\s*%$/);
    const meter = only(card, '[role="meter"]');
    if (!figure || !meter || meter.getAttribute("aria-label") !== label
        || meter.getAttribute("aria-valuemin") !== "0"
        || meter.getAttribute("aria-valuemax") !== "100") return null;
    const shown = boundedPercentage(figure[2]);
    const measured = boundedPercentage(meter.getAttribute("aria-valuenow"));
    if (shown === null || measured === null
        || Math.abs(shown - measured) > MAXIMUM_ROUNDING) return null;
    return {
      bucketID,
      period: bucketID,
      usedPercentage: Math.round(measured * 10) / 10,
      resetAt: resetDate(
        text(only(card, '[data-slot="summary-card-footer"]'), 48), now, horizonMinutes
      ),
    };
  }

  function normalizedTimestamp(raw) {
    if (typeof raw !== "string" || raw.length > 64) return null;
    if (!/^\d{4}-\d{2}-\d{2}T/.test(raw)) return null;
    const milliseconds = Date.parse(raw);
    return Number.isFinite(milliseconds) ? new Date(milliseconds).toISOString() : null;
  }

  function validateBucket(bucket) {
    if (!bucket || Object.getPrototypeOf(bucket) !== Object.prototype) return false;
    if (Object.keys(bucket).sort().join(",") !== "bucketID,period,resetAt,usedPercentage") return false;
    if (!BUCKET_IDS.includes(bucket.bucketID) || bucket.period !== bucket.bucketID) return false;
    if (typeof bucket.usedPercentage !== "number" || !Number.isFinite(bucket.usedPercentage)
        || bucket.usedPercentage < 0 || bucket.usedPercentage > 100) return false;
    return bucket.resetAt === null || normalizedTimestamp(bucket.resetAt) !== null;
  }

  function validateObservation(value) {
    if (!value || Object.getPrototypeOf(value) !== Object.prototype) return false;
    if (Object.keys(value).sort().join(",")
        !== "buckets,extractorSchemaVersion,observedAt,planLabel,sourceLayoutVersion") return false;
    // The page shows the plan beside the account's name, outside the one card
    // this file reads, so no plan is reported.
    if (value.planLabel !== null) return false;
    if (value.extractorSchemaVersion !== CONTRACT.schemaVersion) return false;
    if (value.sourceLayoutVersion !== CONTRACT.sourceLayoutVersion) return false;
    if (!normalizedTimestamp(value.observedAt)) return false;
    return Array.isArray(value.buckets) && value.buckets.length === 1
      && value.buckets.every(validateBucket);
  }

  function extract(documentLike, locationLike, now) {
    if (!exactUsageURL(locationLike) || hasLoginForm(documentLike)) return null;
    const moment = now || new Date();
    const found = cards(documentLike);
    // One pool, weekly or monthly. Two cards would leave it open which counts.
    if (found.length !== 1) return null;
    const bucket = bucketFromCard(found[0], moment);
    if (!bucket) return null;
    const observation = {
      buckets: [bucket],
      planLabel: null,
      observedAt: moment.toISOString(),
      extractorSchemaVersion: CONTRACT.schemaVersion,
      sourceLayoutVersion: CONTRACT.sourceLayoutVersion,
    };
    // The SPA may navigate while extraction runs.
    if (!exactUsageURL(locationLike) || hasLoginForm(documentLike)) return null;
    return validateObservation(observation) ? observation : null;
  }

  function extractResult(documentLike, locationLike, now) {
    if (signInRoute(locationLike) || (exactUsageURL(locationLike) && hasLoginForm(documentLike))) {
      return { status: "signInRequired", reasonCode: FAILURE_REASONS.providerSessionUnavailable };
    }
    if (!exactUsageURL(locationLike)) {
      return { status: "routeRejected", reasonCode: FAILURE_REASONS.routeNotReady };
    }
    const observation = extract(documentLike, locationLike, now);
    if (observation) return { status: "success", observation };
    if (!exactUsageURL(locationLike)) {
      return { status: "routeRejected", reasonCode: FAILURE_REASONS.routeNotReady };
    }
    return {
      status: "usageUnavailable",
      reasonCode: cards(documentLike).length > 0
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

  root.UMAGrokUsageExtractor = Object.freeze({
    CONTRACT,
    FAILURE_REASONS,
    BUCKET_IDS,
    exactUsageURL,
    usageViewURL: exactUsageURL,
    usageRouteState,
    normalizedTimestamp,
    validateObservation,
    extract,
    extractResult,
    stableProjection,
  });
})(globalThis);
