/*
 * AUV LibTV credits extraction core.
 *
 * LibTV spends the credits of the person's LiblibAI account, whose official
 * "积分明细" (credit details) page is https://www.liblib.art/calculation.
 * Like the other extractors, this file has no browser API dependency. It
 * reads only that exact route, and only:
 *   - the account balance and the four credit kinds (subscription, recharge,
 *     model card, free), with the subscription's next reset;
 *   - the plan name on the VIP badge, as a fixed word;
 *   - on the "已消耗" (spent) tab, each visible row's time, project name and
 *     credits, and the "共 N 笔 合计消耗 X 积分" line under the table.
 * Task details (prompts), task IDs, task types and models never leave this
 * function. The project names do: the person asked for spending by project.
 * A message to AUV holds at most 4 KB, so the ten projects that spent the
 * most go by name, each cut to 32 characters; the rest are only counted.
 *
 * Layout (signed-in page, zh-CN, 2026-12-21). Class names carry a build
 * hash after "__", so every lookup matches the stable prefix:
 *   div.PowerDetail_container__…
 *     section > div.PowerDetail_titleRow__… h2 积分明细, badges 个人账户 / 高级版VIP
 *     div.PowerDetail_balanceRow__… span.PowerDetail_balanceNumber__… 4,353
 *     div.PowerDetail_cards__… four div.PowerDetail_card__…
 *       span.PowerDetail_cardLabel__… 会员订阅积分
 *       div.PowerDetail_cardValueRow__… span.PowerDetail_cardValue__… 4,353
 *         and, for the subscription, "2027/01/21 12:00 重置"
 *     section > div.PowerDetail_tabs__… button.PowerDetail_tabActive__… 已消耗
 *       div.PowerDetail_tableInner__… div.PowerDetail_tableHeader__… seven
 *         div.PowerDetail_th__… (消耗时间 任务类型 模型 项目名称 任务详情 任务 ID
 *         消耗积分), then one row per record with seven cells in that order
 *       div.PowerDetail_paginationRow__… "共 240 笔 合计消耗 9,028 积分"
 * Signed out, the same page shows zeros and the top bar's
 * Topbar_loginButton__… "登录/注册": that is "sign in", never "0 credits".
 */
(function (root) {
  "use strict";

  const CONTRACT = Object.freeze({
    provider: "libtv",
    schemaVersion: 1,
    sourceLayoutVersion: 1,
    origin: "https://www.liblib.art",
    path: "/calculation",
    href: "https://www.liblib.art/calculation",
    maximumCredits: 100000000,
    maximumRows: 50,
    maximumProjects: 10,
    maximumProjectNameLength: 32,
  });

  const FAILURE_REASONS = Object.freeze({
    routeNotReady: "ROUTE_NOT_READY",
    providerStructureUnsupported: "PROVIDER_STRUCTURE_UNSUPPORTED",
    providerSessionUnavailable: "PROVIDER_SESSION_UNAVAILABLE",
    targetDataNotReady: "TARGET_DATA_NOT_READY",
    extractionValidationFailed: "EXTRACTION_VALIDATION_FAILED",
  });

  const KIND_LABELS = Object.freeze({
    "会员订阅积分": "subscription",
    "通用充值积分": "recharge",
    "模型卡积分": "modelCard",
    "免费积分": "free",
  });

  const PLAN_WORDS = Object.freeze({
    "标准版": "standard",
    "进阶版": "plus",
    "高级版": "advanced",
    "豪华版": "deluxe",
    "至尊版": "supreme",
    "团队版": "team",
  });
  const PLAN_VALUES = Object.freeze(Object.values(PLAN_WORDS));

  const COLUMNS = Object.freeze(["消耗时间", "任务类型", "模型", "项目名称", "任务详情", "任务 ID", "消耗积分"]);

  // A subscription refresh can be no further ahead than a month and a day.
  const MONTHLY_RESET_HORIZON_MINUTES = 32 * 24 * 60;
  // The page shows China wall-clock time, whatever the viewer's zone.
  const CHINA_OFFSET_MINUTES = 8 * 60;

  function exactUsageURL(locationLike) {
    if (!locationLike || locationLike.protocol !== "https:"
        || locationLike.origin !== CONTRACT.origin) return false;
    return (locationLike.pathname === CONTRACT.path
        || locationLike.pathname === `${CONTRACT.path}/`)
      && !locationLike.search
      && !locationLike.hash;
  }

  // LiblibAI has no sign-in route of its own: the page asks in place.
  function usageRouteState(locationLike) {
    return exactUsageURL(locationLike) ? "exact" : "rejected";
  }

  function byPrefix(scope, prefix) {
    return Array.from(scope.querySelectorAll(`[class*="${prefix}"]`))
      .filter((element) => String(element.className || "").split(/\s+/)
        .some((name) => name.startsWith(prefix)));
  }

  function one(scope, prefix) {
    const found = byPrefix(scope, prefix).slice(0, 2);
    return found.length === 1 ? found[0] : null;
  }

  function text(element, maximum) {
    if (!element) return null;
    const value = String(element.textContent || "").replace(/\s+/g, " ").trim();
    return value && value.length <= maximum ? value : null;
  }

  function isSignedOut(documentLike) {
    return byPrefix(documentLike, "Topbar_loginButton__").length > 0
      || Boolean(documentLike.querySelector('input[type="password"]'));
  }

  const CREDIT_UNITS = Object.freeze({ "万": 10000, "亿": 100000000 });

  // "4,353", "4353" or "12.5", or shortened as "1.2万" (12000). Anything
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

  function chinaDate(year, month, day, hour, minute) {
    const wall = new Date(Date.UTC(year, month - 1, day, hour, minute, 0));
    if (!Number.isFinite(wall.getTime()) || hour > 23 || minute > 59
        || wall.getUTCFullYear() !== year || wall.getUTCMonth() !== month - 1 || wall.getUTCDate() !== day) {
      return null;
    }
    return new Date(wall.getTime() - CHINA_OFFSET_MINUTES * 60000);
  }

  // "2027/01/21 12:00 重置"
  function resetDate(raw, now) {
    const match = String(raw || "").match(/(\d{4})\/(\d{1,2})\/(\d{1,2})\s+(\d{1,2}):(\d{2})\s*重置/);
    if (!match) return null;
    const date = chinaDate(...match.slice(1).map(Number));
    if (!date) return null;
    const ahead = (date.getTime() - now.getTime()) / 60000;
    if (ahead < -1 || ahead > MONTHLY_RESET_HORIZON_MINUTES) return null;
    return date.toISOString();
  }

  // "2026/12/21 17:48", not in the future.
  function rowDate(raw, now) {
    const match = String(raw || "").match(/^(\d{4})\/(\d{1,2})\/(\d{1,2})\s+(\d{1,2}):(\d{2})(?::\d{2})?$/);
    if (!match) return null;
    const date = chinaDate(...match.slice(1).map(Number));
    if (!date || date.getTime() > now.getTime() + 5 * 60000) return null;
    return date.toISOString();
  }

  function balance(documentLike, now) {
    const container = one(documentLike, "PowerDetail_container__");
    if (!container) return { found: false, value: null };
    const total = creditCount(text(one(container, "PowerDetail_balanceNumber__"), 24) || "");
    const cards = byPrefix(container, "PowerDetail_card__");
    if (total === null || cards.length !== 4) return { found: true, value: null };
    const kinds = {};
    let resetAt = null;
    for (const card of cards) {
      const kind = KIND_LABELS[text(one(card, "PowerDetail_cardLabel__"), 16) || ""];
      const credits = creditCount(text(one(card, "PowerDetail_cardValue__"), 24) || "");
      if (!kind || credits === null || kind in kinds) return { found: true, value: null };
      kinds[kind] = credits;
      if (kind === "subscription") {
        // Wherever the card puts it: "2027/01/21 12:00 重置".
        resetAt = resetDate(text(card, 160), now);
      }
    }
    return {
      found: true,
      value: {
        totalCredits: total,
        subscriptionCredits: kinds.subscription,
        subscriptionResetAt: resetAt,
        rechargeCredits: kinds.recharge,
        modelCardCredits: kinds.modelCard,
        freeCredits: kinds.free,
      },
    };
  }

  // "高级版VIP" on a badge beside the title, as a fixed word.
  function planLabel(documentLike) {
    const row = one(documentLike, "PowerDetail_titleRow__");
    if (!row) return null;
    const found = new Set();
    for (const node of Array.from(row.querySelectorAll("span, div")).slice(0, 16)) {
      if (node.childElementCount > 0) continue;
      const value = text(node, 12) || "";
      for (const [word, label] of Object.entries(PLAN_WORDS)) {
        if (value.startsWith(word)) found.add(label);
      }
    }
    return found.size === 1 ? Array.from(found)[0] : null;
  }

  // The spent tab's visible rows, added up by project. Null when another tab
  // is open, the table is empty, or its shape is not the one above.
  function spending(documentLike, now) {
    const active = byPrefix(documentLike, "PowerDetail_tabActive__").slice(0, 2);
    if (active.length !== 1 || text(active[0], 8) !== "已消耗") return null;
    const inner = one(documentLike, "PowerDetail_tableInner__");
    const header = inner && one(inner, "PowerDetail_tableHeader__");
    if (!header) return null;
    const heads = Array.from(header.children).map((cell) => text(cell, 8));
    if (heads.join("|") !== COLUMNS.join("|")) return null;
    // Rows sit beside the header, or inside a body of their own: any block
    // under the table, outside the header, with exactly one cell per column.
    const rows = Array.from(inner.querySelectorAll("div")).slice(0, 2000).filter((row) => row !== header
      && !header.contains(row)
      && row.children.length === COLUMNS.length
      && !Array.from(row.children).some((cell) => cell.children.length === COLUMNS.length));
    if (rows.length === 0 || rows.length > CONTRACT.maximumRows) return null;
    const projects = new Map();
    let credits = 0;
    let first = null;
    let last = null;
    for (const row of rows) {
      const cells = Array.from(row.children);
      if (cells.length !== COLUMNS.length) return null;
      const at = rowDate(text(cells[0], 24), now);
      const spent = String(text(cells[6], 24) || "").match(/^-\s*([\d,.]+\s*[万亿]?)$/);
      const amount = spent ? creditCount(spent[1]) : null;
      if (!at || amount === null) return null;
      const name = Array.from(text(cells[3], 400) || "").slice(0, CONTRACT.maximumProjectNameLength).join("");
      const entry = projects.get(name) || { name, credits: 0, rowCount: 0 };
      entry.credits = Math.round((entry.credits + amount) * 100) / 100;
      entry.rowCount += 1;
      projects.set(name, entry);
      credits = Math.round((credits + amount) * 100) / 100;
      if (!first || at < first) first = at;
      if (!last || at > last) last = at;
    }
    const footer = text(one(documentLike, "PowerDetail_paginationRow__"), 400) || "";
    const all = footer.match(/共\s*([\d,]+)\s*笔\s*合计消耗\s*([\d,.]+\s*[万亿]?)\s*积分/);
    return {
      rowCount: rows.length,
      credits,
      firstAt: first,
      lastAt: last,
      allRowCount: all ? creditCount(all[1]) : null,
      allCredits: all ? creditCount(all[2]) : null,
      projectCount: projects.size,
      projects: Array.from(projects.values())
        .sort((a, b) => b.credits - a.credits || a.name.localeCompare(b.name))
        .slice(0, CONTRACT.maximumProjects),
    };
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

  function plainObject(value, keys) {
    return Boolean(value) && Object.getPrototypeOf(value) === Object.prototype
      && Object.keys(value).sort().join(",") === keys.slice().sort().join(",");
  }

  function validateSpending(value) {
    if (value === null) return true;
    if (!plainObject(value, ["rowCount", "credits", "firstAt", "lastAt", "allRowCount", "allCredits", "projectCount", "projects"])) return false;
    if (!Number.isInteger(value.rowCount) || value.rowCount < 1 || value.rowCount > CONTRACT.maximumRows) return false;
    if (!validCredits(value.credits) || !normalizedTimestamp(value.firstAt) || !normalizedTimestamp(value.lastAt)) return false;
    if (value.allRowCount !== null && !(Number.isInteger(value.allRowCount) && value.allRowCount >= value.rowCount)) return false;
    if (value.allCredits !== null && !validCredits(value.allCredits)) return false;
    if (!Number.isInteger(value.projectCount) || value.projectCount < 1
        || value.projectCount > value.rowCount) return false;
    if (!Array.isArray(value.projects)
        || value.projects.length !== Math.min(value.projectCount, CONTRACT.maximumProjects)) return false;
    let rows = 0;
    for (const project of value.projects) {
      if (!plainObject(project, ["name", "credits", "rowCount"])) return false;
      if (typeof project.name !== "string"
          || Array.from(project.name).length > CONTRACT.maximumProjectNameLength) return false;
      if (!validCredits(project.credits) || !Number.isInteger(project.rowCount) || project.rowCount < 1) return false;
      rows += project.rowCount;
    }
    return value.projects.length === value.projectCount ? rows === value.rowCount : rows < value.rowCount;
  }

  function validateObservation(value) {
    if (!plainObject(value, [
      "totalCredits", "subscriptionCredits", "subscriptionResetAt", "rechargeCredits",
      "modelCardCredits", "freeCredits", "planLabel", "spending", "observedAt",
      "extractorSchemaVersion", "sourceLayoutVersion",
    ])) return false;
    if (value.planLabel !== null && !PLAN_VALUES.includes(value.planLabel)) return false;
    if (value.extractorSchemaVersion !== CONTRACT.schemaVersion) return false;
    if (value.sourceLayoutVersion !== CONTRACT.sourceLayoutVersion) return false;
    if (!normalizedTimestamp(value.observedAt)) return false;
    for (const key of ["totalCredits", "subscriptionCredits", "rechargeCredits", "modelCardCredits", "freeCredits"]) {
      if (!validCredits(value[key])) return false;
    }
    if (value.subscriptionResetAt !== null && !normalizedTimestamp(value.subscriptionResetAt)) return false;
    return validateSpending(value.spending);
  }

  // The page draws its cards with zeros and an empty list first and fills
  // them in as the account's figures and its records arrive, in either
  // order. The records bring the total line under the table ("共 240 笔 …");
  // the figures replace the zeros. Until both are there it is not a reading.
  // An account with no credits of any kind at all reads as not ready: every
  // signed-in account gets free credits each day, so all zeros are the
  // page's placeholders.
  function hasLoaded(documentLike, value) {
    const footer = text(one(documentLike, "PowerDetail_paginationRow__"), 400) || "";
    if (!/共\s*[\d,]+\s*笔/.test(footer)) return false;
    if (!["totalCredits", "subscriptionCredits", "rechargeCredits", "modelCardCredits", "freeCredits"]
      .some((key) => value[key] > 0)) return false;
    // Membership details (the plan badge and the reset line) come last.
    // Subscription credits mean a membership, so wait for both.
    return value.subscriptionCredits === 0
      || (value.subscriptionResetAt !== null && planLabel(documentLike) !== null);
  }

  function extract(documentLike, locationLike, now) {
    if (!exactUsageURL(locationLike) || isSignedOut(documentLike)) return null;
    const moment = now || new Date();
    const read = balance(documentLike, moment);
    if (!read.value || !hasLoaded(documentLike, read.value)) return null;
    const observation = {
      ...read.value,
      planLabel: planLabel(documentLike),
      spending: spending(documentLike, moment),
      observedAt: moment.toISOString(),
      extractorSchemaVersion: CONTRACT.schemaVersion,
      sourceLayoutVersion: CONTRACT.sourceLayoutVersion,
    };
    // The SPA may navigate while extraction runs.
    if (!exactUsageURL(locationLike) || isSignedOut(documentLike)) return null;
    return validateObservation(observation) ? observation : null;
  }

  function extractResult(documentLike, locationLike, now) {
    if (!exactUsageURL(locationLike)) {
      return { status: "routeRejected", reasonCode: FAILURE_REASONS.routeNotReady };
    }
    if (isSignedOut(documentLike)) {
      return { status: "signInRequired", reasonCode: FAILURE_REASONS.providerSessionUnavailable };
    }
    const observation = extract(documentLike, locationLike, now);
    if (observation) return { status: "success", observation };
    const { found, value } = balance(documentLike, now || new Date());
    const loading = !found || (value !== null && !hasLoaded(documentLike, value));
    return {
      status: "usageUnavailable",
      reasonCode: loading ? FAILURE_REASONS.targetDataNotReady : FAILURE_REASONS.providerStructureUnsupported,
    };
  }

  // Two equal readings, apart from the extraction time, confirm a result.
  function stableProjection(observation) {
    if (!observation) return null;
    const { observedAt, ...rest } = observation;
    return JSON.stringify(rest);
  }

  root.UMALibTVUsageExtractor = Object.freeze({
    CONTRACT,
    FAILURE_REASONS,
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
