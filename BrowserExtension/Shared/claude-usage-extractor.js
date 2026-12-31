/*
 * UMA Claude Browser Companion extraction core.
 *
 * This file intentionally has no browser API dependency. It may inspect only
 * the exact official personal Usage route and emits a small normalized quota
 * object. Page source, broad page text, URL data, private identity fields, and spending data never
 * leave this function.
 */
(function (root) {
  "use strict";

  const CONTRACT = Object.freeze({
    schemaVersion: 2,
    sourceLayoutVersion: 1,
    origin: "https://claude.ai",
    path: "/new",
    hash: "#settings/usage",
    href: "https://claude.ai/new#settings/usage",
    maximumLabelElementCount: 4096,
    maximumCandidateCount: 64,
  });

  const FAILURE_REASONS = Object.freeze({
    routeNotReady: "ROUTE_NOT_READY",
    providerStructureUnsupported: "PROVIDER_STRUCTURE_UNSUPPORTED",
    providerSessionUnavailable: "PROVIDER_SESSION_UNAVAILABLE",
    targetDataNotReady: "TARGET_DATA_NOT_READY",
    extractionValidationFailed: "EXTRACTION_VALIDATION_FAILED",
  });

  const CARD_SELECTORS = Object.freeze({
    fiveHour: [
      '[data-testid="usage-current-session"]',
      '[data-testid="five-hour-limit"]',
      '[data-testid="five-hour-usage"]',
    ],
    weeklyAllModels: [
      '[data-testid="usage-weekly-all-models"]',
      '[data-testid="weekly-all-models"]',
      '[data-testid="weekly-limit"]',
    ],
    sonnet: ['[data-testid="usage-weekly-sonnet"]', '[data-testid="weekly-sonnet-limit"]'],
    opus: ['[data-testid="usage-weekly-opus"]', '[data-testid="weekly-opus-limit"]'],
    haiku: ['[data-testid="usage-weekly-haiku"]', '[data-testid="weekly-haiku-limit"]'],
  });

  const HEADING_PATTERNS = Object.freeze({
    fiveHour: [/^current session$/i, /^5[- ]hour limit$/i, /^five[- ]hour limit$/i, /^(?:当前|本次)会话$/, /^5 ?小时(?:限额|额度)$/,
      /^(?:目前|當前|本次)(?:的)?(?:工作階段|對話|會話)$/, /^5 ?小時(?:限額|額度|上限)$/,
      /^session (?:actuelle|en cours)$/i, /^limite de 5 (?:heures|h)$/i,
      /^aktuelle (?:sitzung|session)$/i, /^5-stunden-limit$/i,
      /^現在のセッション$/, /^5 ?時間(?:の)?(?:制限|上限)$/, /^현재 세션$/, /^5시간 (?:한도|제한)$/],
    weeklyAllModels: [/^all models$/i, /^weekly limit(?:s)?$/i, /^7[- ]day limit$/i, /^this week$/i, /^本周$/, /^每周(?:限额|额度)$/, /^所有模型$/,
      /^本週$/, /^這(?:一)?週$/, /^每週(?:限額|額度|上限)$/,
      /^cette semaine$/i, /^tous les modèles$/i, /^limites? hebdomadaires?$/i,
      /^diese woche$/i, /^alle modelle$/i, /^wochenlimits?$/i, /^wöchentliche(?:s)? limits?$/i,
      /^今週$/, /^(?:すべて|全て)のモデル$/, /^全モデル$/, /^週(?:間|次)?(?:の)?(?:制限|上限)$/,
      /^이번 ?주$/, /^모든 모델$/, /^주간 (?:한도|제한)$/],
  });

  // Labels that mark a different quota row. They are never read as quota; they
  // only bound a row so a neighbouring row's percentage cannot be claimed.
  const BOUNDARY_PATTERNS = Object.freeze({
    modelSpecific: [/^(?:sonnet|opus|haiku)(?: only)?$/i],
    extraUsage: [/^extra usage$/i],
  });

  const MAXIMUM_ROW_DEPTH = 8;

  function exactUsageURL(locationLike) {
    if (!locationLike || locationLike.protocol !== "https:" || locationLike.origin !== CONTRACT.origin) {
      return false;
    }
    return locationLike.pathname === CONTRACT.path &&
      !locationLike.search &&
      locationLike.hash === CONTRACT.hash;
  }

  function usageRouteState(locationLike) {
    if (exactUsageURL(locationLike)) return "exact";
    if (locationLike?.protocol === "https:"
        && locationLike.origin === CONTRACT.origin
        && locationLike.pathname === CONTRACT.path
        && !locationLike.search) return "providerRoutePending";
    return "rejected";
  }

  function boundedOwnText(element, maximum) {
    if (!element) return null;
    const value = String(element.textContent || "").replace(/\s+/g, " ").trim();
    return value && value.length <= maximum ? value : null;
  }

  function hasLoginForm(documentLike) {
    return Boolean(documentLike.querySelector(
      'input[type="password"], input[autocomplete="current-password"], form[action*="login"], form[action*="signin"]'
    ));
  }

  function matchingExplicitCards(documentLike, selectors) {
    const matches = [];
    for (const selector of selectors) {
      for (const element of documentLike.querySelectorAll(selector)) {
        if (!matches.includes(element)) matches.push(element);
      }
    }
    return matches;
  }

  function cardForHeading(heading) {
    return heading.closest('article, section, [data-testid*="usage"], [data-testid*="limit"], [role="group"]');
  }

  // An offer Claude hangs on a row, such as "2x usage", is not part of its name.
  const OFFER_SUFFIX = /[\s·•|:(（–—-]*(?:\d+(?:\.\d+)?\s?[x×](?![a-z])|[x×]\s?\d|\d+(?:[.,]\d+)?\s?(?:倍|배|fois\b|-?fach\b)|双倍|雙倍|double\b|doublée?|doppelte?|두 ?배).*$/i;
  // Words that make a row about something narrower than the whole quota.
  const NARROWER_ROW = /\b(?:sonnet|opus|haiku|fable|mythos|claude|models?|code|cowork|design|routines?|modèles?|modelle?)\b|模型|モデル|모델/i;
  const MAXIMUM_BADGE_LENGTH = 40;

  function withoutOffer(text) {
    return text.replace(OFFER_SUFFIX, "").trim();
  }

  // Claude renders "This week" as the text of a toggle button that also holds
  // an icon-font glyph in an aria-hidden span, an empty span and, at times, a
  // badge such as "2x usage". The label is the element's own text. A badge may
  // sit beside it, whatever it says, as long as it is short and does not name a
  // model or a product: "This week" with "Sonnet" in it is a different row.
  function iconLabelText(element) {
    for (const child of Array.from(element.children || [])) {
      if (child.getAttribute("aria-hidden") === "true") continue;
      const badge = String(child.textContent || "").replace(/\s+/g, " ").trim();
      if (badge.length > MAXIMUM_BADGE_LENGTH || NARROWER_ROW.test(badge)) return null;
    }
    let own = "";
    for (const node of Array.from(element.childNodes || [])) {
      if (node.nodeType === 3) own += node.nodeValue;
    }
    const value = own.replace(/\s+/g, " ").trim();
    return value && value.length <= 80 ? value : null;
  }

  function labelText(element) {
    if (!element) return null;
    const text = element.childElementCount > 0 ? iconLabelText(element) : boundedOwnText(element, 80);
    return text ? withoutOffer(text) || null : null;
  }

  function labelKind(element) {
    const text = labelText(element);
    if (!text) return null;
    for (const [kind, patterns] of Object.entries(HEADING_PATTERNS)) {
      if (patterns.some((pattern) => pattern.test(text))) return kind;
    }
    for (const [kind, patterns] of Object.entries(BOUNDARY_PATTERNS)) {
      if (patterns.some((pattern) => pattern.test(text))) return kind;
    }
    return null;
  }

  function labelKindsWithin(scope) {
    const kinds = [];
    const leaves = Array.from(scope.querySelectorAll('h1, h2, h3, h4, h5, h6, [role="heading"], div, p, span, button'))
      .slice(0, CONTRACT.maximumLabelElementCount);
    for (const leaf of leaves) {
      const kind = labelKind(leaf);
      if (kind) kinds.push(kind);
    }
    return kinds;
  }

  // The usage page may put several quota rows inside one section. Walk up from
  // the label and keep the widest ancestor that still holds exactly one
  // percentage and no other quota label. Two percentages, or a second label,
  // before any single-value ancestor means the row cannot be isolated: fail
  // closed rather than pick one.
  function rowForLabel(label, kind) {
    const card = cardForHeading(label);
    if (card && percentageIn(card).state === "one"
        && labelKindsWithin(card).every((other) => other === kind)) {
      return card;
    }
    let row = null;
    let node = label.parentElement;
    for (let depth = 0; node && depth < MAXIMUM_ROW_DEPTH; depth += 1) {
      if (labelKindsWithin(node).length > 1) break;
      const { state } = percentageIn(node);
      if (state === "several") break;
      if (state === "one") row = node;
      node = node.parentElement;
    }
    return row;
  }

  function matchingLabelCards(documentLike, patterns, kind) {
    const labels = documentLike.querySelectorAll(
      'h1, h2, h3, h4, h5, h6, [role="heading"], div, p, span, button'
    );
    const cards = [];
    // The settings SPA contains many structural div/span nodes before its
    // Usage cards. Keep the search bounded without truncating it to the first
    // few page nodes, which can exclude every allowlisted Usage landmark.
    const upperBound = Math.min(labels.length, CONTRACT.maximumLabelElementCount);
    for (let index = 0; index < upperBound; index += 1) {
      const label = labels[index];
      // Claude renders "Current session" as a leaf label and "This week" as a
      // toggle's own text, not as semantic headings. Match only exact
      // allowlisted text; no unrelated page copy is retained or allowed
      // across the boundary.
      const text = labelText(label);
      if (!text || !patterns.some((pattern) => pattern.test(text))) continue;
      // A label whose row cannot be isolated, such as a section heading above
      // several rows, has no percentage of its own and is not a candidate.
      const card = rowForLabel(label, kind);
      if (card && !cards.includes(card)) cards.push(card);
      if (cards.length > 1) return cards;
    }
    return cards;
  }

  function uniqueCard(documentLike, kind) {
    const explicit = matchingExplicitCards(documentLike, CARD_SELECTORS[kind]);
    if (explicit.length === 1) return explicit[0];
    if (explicit.length > 1) return null;
    const labelled = matchingLabelCards(documentLike, HEADING_PATTERNS[kind], kind);
    if (labelled.length > 0) return labelled.length === 1 ? labelled[0] : null;
    return cardByPlace(documentLike, kind);
  }

  // With a name this reader does not know, the page's own marking still tells
  // the rows apart: the weekly row carries `pace-week`, and the session's meter
  // is the only other one in its section and comes before it.
  function cardByPlace(documentLike, kind) {
    const weeks = Array.from(documentLike.querySelectorAll('[data-testid="pace-week"]'));
    if (weeks.length !== 1 || metersWithin(weeks[0]).length !== 1) return null;
    const week = weeks[0];
    const section = week.closest("section");
    const meters = section ? metersWithin(section) : [];
    // Rows after the week, such as one model's own limit, change nothing here;
    // a second meter before it would leave open which one is the session's.
    if (meters.length < 2 || !week.contains(meters[1])) return null;
    if (kind === "weeklyAllModels") return labelKindsWithin(week).includes("modelSpecific") ? null : week;
    if (kind !== "fiveHour") return null;
    let row = null;
    for (let node = meters[0].parentElement; node && !node.contains(week); node = node.parentElement) {
      const { state } = percentageIn(node);
      if (state === "several") break;
      if (state === "one") row = node;
    }
    return row && labelKindsWithin(row).every((other) => other === "fiveHour") ? row : null;
  }

  function metersWithin(scope) {
    return Array.from(scope.querySelectorAll('[role="meter"], [role="progressbar"], [aria-valuenow]'));
  }

  // How each language the page is shown in says that a share is used. Only
  // these words are taken off, whole: with anything else beside the figure, such
  // as "8% left", "8 % restants" or "残り8%", it is not read, so a remaining
  // share is never taken as used.
  const USED_BEFORE = /^(?:已(?:使)?用(?:了)?|使用(?:済み|量|率)|사용(?:됨|량|률)|utilisée?s?|consommée?s?|genutzt|verwendet|verbraucht)\s*:?\s*/i;
  const USED_AFTER = /(?:\s+used|\s*已(?:使)?用|\s*(?:を|が)?使用(?:済み?|中|しました|されました)?|\s*(?:가\s*|를\s*)?사용(?:됨|함|\s?중|했습니다|했어요|되었습니다|됐습니다)?|\s*(?:d['’])?(?:utilisée?s?|consommée?s?|utilisation)|\s*(?:genutzt|verwendet|verbraucht|aufgebraucht))\.?$/i;
  const MAXIMUM_SHARE_LENGTH = 24;

  // The figure in a text such as "8%", "8,5 % genutzt" or "已使用 8%", and
  // whether the text itself says "used".
  function shareIn(raw) {
    if (typeof raw !== "string" || raw.length > MAXIMUM_SHARE_LENGTH) return null;
    const text = raw.normalize("NFKC").trim();
    let figure = text.replace(USED_BEFORE, "");
    if (figure === text) figure = text.replace(USED_AFTER, "");
    const used = figure !== text;
    const match = figure.match(/^(100(?:[.,]0+)?|\d{1,2}(?:[.,]\d+)?)\s*(%)?$/);
    if (!match || (used && !match[2])) return null;
    const value = Number(match[1].replace(",", "."));
    return Number.isFinite(value) && value >= 0 && value <= 100 ? { value, used } : null;
  }

  function finitePercentage(raw) {
    if (typeof raw === "number") {
      return Number.isFinite(raw) && raw >= 0 && raw <= 100 ? raw : null;
    }
    return shareIn(raw)?.value ?? null;
  }

  function showsPercentSign(text) { return /[%％]/.test(text || ""); }

  function readPercentage(card) {
    const reading = percentageIn(card);
    return reading.state === "one" ? reading.value : null;
  }

  // A meter's share of its own scale: with a doubled limit the scale may run
  // to 200.
  function meterValue(meter) {
    const spoken = finitePercentage(meter.getAttribute("aria-valuetext") || "");
    if (spoken !== null && showsPercentSign(meter.getAttribute("aria-valuetext"))) return spoken;
    const number = (name, missing) => {
      const raw = meter.getAttribute(name);
      return raw === null || raw.trim() === "" ? missing : Number(raw);
    };
    const low = number("aria-valuemin", 0), high = number("aria-valuemax", 100), now = number("aria-valuenow", NaN);
    return high > low ? finitePercentage((now - low) / (high - low) * 100) : null;
  }

  // The one used share a row shows: "one" with its value, "none", or "several"
  // when it cannot be told which is meant. The figure on the page comes first;
  // a second one, as an offer may bring, is told apart by the row's meter.
  function percentageIn(card) {
    const several = { state: "several", value: null };
    const one = (value) => ({ state: "one", value });
    const shown = [];
    const used = new Set();
    const candidates = Array.from(card.querySelectorAll(
      '[data-used-percentage], [data-testid="usage-percentage"], ' +
      '[data-testid="percentage-used"], [data-testid="limit-percentage"], span, strong, p'
    )).slice(0, CONTRACT.maximumCandidateCount);
    for (const candidate of candidates) {
      const data = finitePercentage(candidate.getAttribute("data-used-percentage"));
      if (data !== null) shown.push(data);
      // Visible copy must include the percent sign. This keeps promotional
      // multipliers, Credit counts, dates, and other plain numbers from ever
      // becoming quota merely because they sit inside a Usage card.
      const text = boundedOwnText(candidate, MAXIMUM_SHARE_LENGTH);
      const share = showsPercentSign(text) ? shareIn(text) : null;
      if (share === null) continue;
      shown.push(share.value);
      if (share.used) used.add(share.value);
    }
    const values = Array.from(new Set(shown));
    const meters = metersWithin(card);
    const metered = Array.from(new Set(meters.map(meterValue).filter((value) => value !== null)));
    if (values.length === 0) {
      if (metered.length === 0) return { state: "none", value: null };
      return metered.length === 1 ? one(metered[0]) : several;
    }
    if (values.length === 1) {
      // Two meters that disagree are two rows, one of them without a figure.
      return meters.length > 1 && metered.length > 1 ? several : one(values[0]);
    }
    if (meters.length > 1) return several;
    if (used.size === 1) return one(Array.from(used)[0]);
    const near = metered.length === 1 ? values.filter((value) => Math.abs(value - metered[0]) < 1) : [];
    return used.size === 0 && near.length === 1 ? one(near[0]) : several;
  }

  // What was missing when a read failed, as counts only, for AUV's log: it says
  // which part of the page changed without carrying any of it.
  function failureShape(documentLike) {
    const kinds = labelKindsWithin(documentLike);
    const count = (kind) => Math.min(kinds.filter((one) => one === kind).length, 99);
    const percentages = Array.from(documentLike.querySelectorAll("span, strong, p"))
      .slice(0, CONTRACT.maximumLabelElementCount)
      .filter((one) => one.childElementCount === 0 && showsPercentSign(boundedOwnText(one, MAXIMUM_SHARE_LENGTH))).length;
    const language = /^[a-z]{2}/i.exec(documentLike.documentElement?.lang || "")?.[0].toLowerCase() || "xx";
    return `shape-s${count("fiveHour")}w${count("weeklyAllModels")}p${Math.min(percentages, 99)}` +
      `m${Math.min(metersWithin(documentLike).length, 99)}t${Math.min(documentLike.querySelectorAll('[data-testid="pace-week"]').length, 99)}-${language}`;
  }

  function normalizedTimestamp(raw) {
    if (typeof raw !== "string" || raw.length > 64) return null;
    const value = raw.trim();
    if (!/^\d{4}-\d{2}-\d{2}T/.test(value)) return null;
    const milliseconds = Date.parse(value);
    return Number.isFinite(milliseconds) ? new Date(milliseconds).toISOString() : null;
  }

  // A reset read from text can be no further ahead than its window is long.
  // A time past that bound was misread, so it is left unknown.
  const RESET_HORIZON_MINUTES = Object.freeze({
    fiveHour: 5 * 60 + 10,
    weekly: 7 * 24 * 60 + 60,
  });
  const WEEKDAY_NAMES = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"];
  const MONTH_NAMES = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"];
  const ABSOLUTE_RESET = new RegExp(
    "^(?:on\\s+)?(?:(" + MONTH_NAMES.join("|") + ")[a-z]*\\.?\\s+(\\d{1,2})(?![\\d:])(?:st|nd|rd|th)?,?" +
    "|(today|tomorrow|(?:sun|mon|tue|wed|thu|fri|sat)[a-z]*))?\\s*(?:at\\s+)?(.+)$"
  );

  function clockTime(raw) {
    const value = raw.trim();
    if (value === "noon") return { hours: 12, minutes: 0 };
    if (value === "midnight") return { hours: 0, minutes: 0 };
    const twelve = value.match(/^(\d{1,2})(?::(\d{2}))?\s*([ap])\.?\s?m\.?$/);
    if (twelve) {
      const hour = Number(twelve[1]);
      const minutes = Number(twelve[2] || 0);
      if (hour < 1 || hour > 12 || minutes > 59) return null;
      return { hours: (hour % 12) + (twelve[3] === "p" ? 12 : 0), minutes };
    }
    const day = value.match(/^(\d{1,2}):(\d{2})$/);
    if (day && Number(day[1]) < 24 && Number(day[2]) < 60) {
      return { hours: Number(day[1]), minutes: Number(day[2]) };
    }
    return null;
  }

  function atClock(base, dayOffset, time) {
    return new Date(
      base.getFullYear(), base.getMonth(), base.getDate() + dayOffset, time.hours, time.minutes
    );
  }

  // The same in Chinese: "周三03:40 重置", "星期六 上午9:00 重置",
  // "明天 09:00 重置" or "12月26日 09:00 重置".
  const RESET_WORD = /^(?:nächste[rs]? )?resets?\b|重[置设設]|リセット|초기화|재설정|리셋|réinitialis|zurückgesetzt|zurücksetz|\szurück\b/i;
  const CHINESE_WEEKDAYS = "日一二三四五六";
  const CHINESE_RESET = new RegExp(
    "^(?:(?:\\d{4}年)?(\\d{1,2})月(\\d{1,2})日|(今[天日]|明[天日]))?" +
    "\\s*\\(?(?:(?:周|週|星期|礼拜|禮拜)([日天一二三四五六]))?\\)?" +
    "\\s*(凌晨|清晨|早上|上午|中午|下午|傍晚|晚上)?\\s*(\\d{1,2})(?:[:：](\\d{2})|[点點时時](?:(\\d{1,2})分)?)$"
  );

  function chineseReset(text) {
    const trimmed = text.normalize("NFKC").replace(/^重[置设設](?:时间|時間)?\s*[:：]?\s*|\s*(?:将|將)?重[置设設]。?$/g, "");
    if (trimmed === text.normalize("NFKC")) return null;
    const parts = trimmed.replace(/^(?:将于|將於|于|於|在)\s*/, "").match(CHINESE_RESET);
    if (!parts) return null;
    const [, month, monthDay, near, weekday, period, hour, colonMinutes, wordMinutes] = parts;
    let hours = Number(hour);
    const minutes = Number(colonMinutes || wordMinutes || 0);
    if (hours > 23 || minutes > 59) return null;
    if (period && /[凌清早上]/.test(period[0]) && hours === 12) hours = 0;
    if (/^(?:下午|傍晚|晚上)$/.test(period || "") || (period === "中午" && hours < 11)) {
      // Midnight or noon: which day it belongs to cannot be told.
      if (period === "晚上" && hours === 12) return null;
      if (hours < 12) hours += 12;
    }
    return {
      month: month ? Number(month) - 1 : null, monthDay: Number(monthDay),
      day: near ? (near[0] === "今" ? "today" : "tomorrow") : null,
      weekday: weekday ? CHINESE_WEEKDAYS.indexOf(weekday === "天" ? "日" : weekday) : null,
      time: { hours, minutes },
    };
  }

  // French, German, Japanese and Korean. Each takes its own words for a reset
  // off the text; what is left must be a day and a time and nothing else, so a
  // countdown ("dans 2 h 17 min", "2時間後") or an unknown wording is not read.
  // The names of days and months are the browser's own for that language.
  const DATE_NAMES = {};
  function dateNames(language) {
    if (DATE_NAMES[language]) return DATE_NAMES[language];
    const names = { weekdays: new Map(), months: new Map() };
    const clean = (value) => value.normalize("NFKC").toLowerCase().replace(/[.()]/g, "").trim();
    for (const style of ["short", "long"]) {
      const weekday = new Intl.DateTimeFormat(language, { weekday: style });
      const month = new Intl.DateTimeFormat(language, { month: style, day: "numeric" });
      // 2026-02-01 was a Sunday.
      for (let day = 0; day < 7; day += 1) names.weekdays.set(clean(weekday.format(new Date(2026, 1, 1 + day, 12))), day);
      for (let index = 0; index < 12; index += 1) {
        const part = month.formatToParts(new Date(2026, index, 5, 12)).find((one) => one.type === "month");
        if (part) names.months.set(clean(part.value), index);
      }
    }
    // Other common short forms.
    if (language === "de") for (const [name, index] of [["jän", 0], ["mär", 2], ["mrz", 2], ["jun", 5], ["jul", 6], ["sep", 8]]) names.months.set(name, index);
    if (language === "fr") for (const [name, index] of [["fév", 1], ["juil", 6], ["sep", 8]]) names.months.set(name, index);
    DATE_NAMES[language] = names;
    return names;
  }

  const RESET_LANGUAGES = Object.freeze([
    {
      language: "fr",
      strip: [/^(?:prochaine )?réinitialisation(?: prévue)?\s*:?\s*/, /^(?:se |sera |est )?réinitialis(?:e|era|ée?s?)\s*:?\s*/],
      shape: /^(?:le )?(?:(aujourd['’]hui|demain)|(?!à )(\p{L}+)\.?(?=[ ,]))?,? ?(?:le )?(?:(\d{1,2})(?:er)? (\p{L}+)\.?(?: \d{4})?)?,? ?(?:(?:à )?(\d{1,2})(?::| ?h ?)(\d{2})(?: ([ap])m)?|à (\d{1,2}) ?h)$/u,
      tomorrow: "demain",
    },
    {
      language: "de",
      strip: [/^(?:wird|werden) (?=.* zurückgesetzt\.?$)/, /\s*zurückgesetzt\.?$/, /^(?:setzt|setzen) sich (?=.* zurück\.?$)/,
        /\s+zurück\.?$/, /^(?:nächste )?(?:zurücksetzung|reset|resets)(?:-zeit)?\s*:?\s*/, /^(?:wird |werden )?zurückgesetzt\s*:?\s*/],
      shape: /^(?:am )?(?:(heute|morgen)|(?!um )(\p{L}+)\.?(?=[ ,]))?,? ?(?:(?:am|den|dem) )?(?:(\d{1,2})\. ?(\p{L}+|\d{1,2}(?=\.))\.?(?: ?\d{4})?)?,? ?(?:um )?(?:(\d{1,2}):(\d{2})(?: ([ap])m)?(?: uhr)?|(\d{1,2}) uhr)$/u,
      tomorrow: "morgen",
    },
  ]);

  function europeanReset(text) {
    const whole = text.normalize("NFKC").toLowerCase().replace(/\s+/g, " ").trim();
    for (const { language, strip, shape, tomorrow } of RESET_LANGUAGES) {
      let rest = whole;
      for (const words of strip) rest = rest.replace(words, "");
      if (rest === whole) continue;
      const match = rest.trim().match(shape);
      if (!match) continue;
      const [, near, dayName, monthDay, monthName, hour, minute, half, onlyHour] = match;
      const names = dateNames(language);
      const weekday = dayName === undefined ? null : names.weekdays.get(dayName);
      const month = monthName === undefined ? null
        : /^\d/.test(monthName) ? Number(monthName) - 1 : names.months.get(monthName);
      if (weekday === undefined || month === undefined || (month !== null && (month < 0 || month > 11))) return null;
      const time = clockTime(`${hour ?? onlyHour}:${minute ?? "00"}${half ? ` ${half}m` : ""}`);
      if (!time) return null;
      return { month, monthDay: Number(monthDay), day: near ? (near === tomorrow ? "tomorrow" : "today") : null, weekday, time };
    }
    return null;
  }

  const EAST_ASIAN_RESETS = Object.freeze([
    {
      strip: [/^(?:次回の)?リセット(?:日時|時刻|予定)?\s*:?\s*/, /\s*に?\s*リセット(?:されます|します|される|予定)?。?$/],
      shape: /^(?:(?:\d{4}年)?(\d{1,2})月(\d{1,2})日|\d{4}\/(\d{1,2})\/(\d{1,2})|(今日|本日|明日))?(?:の)?\s*\(?(?:([日月火水木金土])(?:曜日?)?)?\)?(?:の)?\s*(午前|午後)?\s*(\d{1,2})(?::(\d{2})|時(?!間)(?:(\d{1,2})分)?)$/,
      weekdays: "日月火水木金土", tomorrow: "明日", afternoon: "午後",
    },
    {
      strip: [/^(?:다음 )?(?:초기화|재설정|리셋)(?: ?(?:시각|시간|예정))?\s*:?\s*/, /\s*에?\s*(?:초기화|재설정|리셋)(?:됩니다|됨|돼요|되어요|해요| ?예정)?\.?$/],
      shape: /^(?:(?:\d{4}년 ?)?(\d{1,2})월 ?(\d{1,2})일|\d{4}\. ?(\d{1,2})\. ?(\d{1,2})\.?|(오늘|내일))?\s*\(?(?:([일월화수목금토])(?:요일)?)?\)?\s*(오전|오후)?\s*(\d{1,2})(?::(\d{2})|시(?!간)(?: ?(\d{1,2})분)?)$/,
      weekdays: "일월화수목금토", tomorrow: "내일", afternoon: "오후",
    },
  ]);

  function eastAsianReset(text) {
    const whole = text.normalize("NFKC").replace(/\s+/g, " ").trim();
    for (const { strip, shape, weekdays, tomorrow, afternoon } of EAST_ASIAN_RESETS) {
      let rest = whole;
      for (const words of strip) rest = rest.replace(words, "");
      if (rest === whole) continue;
      const match = rest.trim().match(shape);
      if (!match) continue;
      const month = match[1] ?? match[3], monthDay = match[2] ?? match[4];
      const [, , , , , near, dayName, half, hour, minute, wordMinute] = match;
      const minutes = Number(minute ?? wordMinute ?? 0);
      let hours = Number(hour);
      if (hours > 23 || minutes > 59 || (half && hours > 12)) return null;
      if (half) hours = (hours % 12) + (half === afternoon ? 12 : 0);
      if (month !== undefined && (Number(month) < 1 || Number(month) > 12)) return null;
      return {
        month: month === undefined ? null : Number(month) - 1, monthDay: Number(monthDay),
        day: near ? (near === tomorrow ? "tomorrow" : "today") : null,
        weekday: dayName ? weekdays.indexOf(dayName) : null,
        time: { hours, minutes },
      };
    }
    return null;
  }

  function englishReset(text) {
    const match = text.match(/^resets\s+(.+?)\.?$/i);
    if (!match) return null;
    const rest = match[1].trim().toLowerCase().replace(/\s+/g, " ");
    const parts = rest.match(ABSOLUTE_RESET);
    if (!parts) return null;
    const [, monthWord, monthDay, dayWord, timeText] = parts;
    const time = clockTime(timeText);
    if (!time) return null;
    const near = dayWord === "today" || dayWord === "tomorrow";
    const weekday = dayWord && !near ? WEEKDAY_NAMES.findIndex((name) => name.startsWith(dayWord)) : null;
    if (weekday === -1) return null;
    return {
      month: monthWord ? MONTH_NAMES.indexOf(monthWord) : null, monthDay: Number(monthDay),
      day: near ? dayWord : null, weekday, time,
    };
  }

  // Claude's redesigned Usage page shows a reset only as text in the viewer's
  // own time zone: "Resets at 6:40 PM", "Resets Saturday 9:00 AM",
  // "Resets tomorrow at 9:00 AM" or "Resets Nov 2, 9:00 AM", or the same in
  // Chinese. Only these shapes are read; any other wording leaves the reset
  // unknown rather than guessed. A countdown such as "Resets in 2 hr 5 min" or
  // "2 小时后重置" is not read: taken a minute apart it names a reset a minute
  // apart, which the app rightly treats as a different window.
  function textResetDate(text, now) {
    const reset = englishReset(text) || chineseReset(text) || europeanReset(text) || eastAsianReset(text);
    if (!reset) return null;
    const { month, monthDay, day, weekday, time } = reset;
    if (month !== null) {
      const date = new Date(now.getFullYear(), month, monthDay, time.hours, time.minutes);
      if (date.getMonth() !== month) return null;
      // A date already well behind is next year's, as near New Year.
      if (date.getTime() < now.getTime() - 86400000) date.setFullYear(date.getFullYear() + 1);
      // A date shown with its weekday must be that weekday.
      return weekday === null || weekday === undefined || date.getDay() === weekday ? date : null;
    }
    if (day === "tomorrow") return atClock(now, 1, time);
    if (weekday === null) {
      const today = atClock(now, 0, time);
      return today.getTime() > now.getTime() - 60000 ? today : atClock(now, 1, time);
    }
    let ahead = (weekday - now.getDay() + 7) % 7;
    if (ahead === 0 && atClock(now, 0, time).getTime() <= now.getTime()) ahead = 7;
    return atClock(now, ahead, time);
  }

  // Whether an element's text speaks of a reset at all, in any of the languages.
  function speaksOfReset(text) { return RESET_WORD.test(text); }

  // Two different reset texts in one row cannot both be its reset, so neither
  // is reported.
  function textReset(card, horizonMinutes, now) {
    const values = [];
    const candidates = Array.from(card.querySelectorAll("span, p, div, time"))
      .slice(0, CONTRACT.maximumCandidateCount);
    for (const candidate of candidates) {
      // Whole texts only, so one split over child elements is read as well.
      const text = boundedOwnText(candidate, 64);
      if (!text || !speaksOfReset(text)) continue;
      const date = textResetDate(text, now);
      if (!date || !Number.isFinite(date.getTime())) continue;
      const ahead = (date.getTime() - now.getTime()) / 60000;
      if (ahead < -1 || ahead > horizonMinutes) continue;
      values.push(date.toISOString());
    }
    const unique = Array.from(new Set(values));
    return unique.length === 1 ? unique[0] : null;
  }

  function readReset(card, horizonMinutes, now) {
    const values = [];
    const candidates = Array.from(card.querySelectorAll('time[datetime], [data-reset-at]'))
      .slice(0, 8);
    for (const candidate of candidates) {
      for (const raw of [
        candidate.getAttribute("datetime"),
        candidate.getAttribute("data-reset-at"),
      ]) {
        if (!raw) continue;
        const normalized = normalizedTimestamp(raw);
        if (!normalized) return { valid: false, value: null };
        values.push(normalized);
      }
    }
    const unique = Array.from(new Set(values));
    if (unique.length > 1) return { valid: false, value: null };
    if (unique.length === 1) return { valid: true, value: unique[0] };
    return { valid: true, value: textReset(card, horizonMinutes, now) };
  }

  function quotaWindow(card, horizonMinutes, now) {
    if (!card) return null;
    const usedPercentage = readPercentage(card);
    if (usedPercentage === null) return null;
    const reset = readReset(card, horizonMinutes, now || new Date());
    if (!reset.valid) return null;
    return { usedPercentage, resetAt: reset.value };
  }

  function modelSpecificWindow(documentLike, now) {
    const candidates = [];
    for (const modelFamily of ["sonnet", "opus", "haiku"]) {
      const cards = matchingExplicitCards(documentLike, CARD_SELECTORS[modelFamily]);
      if (cards.length > 1) return null;
      if (cards.length === 1) {
        const window = quotaWindow(cards[0], RESET_HORIZON_MINUTES.weekly, now);
        if (window) candidates.push({ modelFamily, window });
      }
    }
    return candidates.length === 1 ? candidates[0] : null;
  }

  // claude.ai shows the plan as a short badge beside the "Your usage" heading.
  // Only an allowlisted plan word leaves this function, lowercased; anything
  // else, or more than one candidate, reads as no plan.
  const PLAN_VALUES = Object.freeze(["free", "pro", "max", "team", "enterprise"]);
  const PLAN_BADGE_PATTERN = /^(free|pro|max|team|enterprise)(?: plan| \d{1,2}x)?$/i;
  const USAGE_HEADING_PATTERN = /^(?:your usage|[你您]的(?:用量|使用量)|votre utilisation|(?:ihre|deine) nutzung|(?:あなたの|ご)?(?:使用量|使用状況|利用状況)|(?:내 |나의 )?사용량)$/i;
  const PLAN_BADGE_MAXIMUM_DEPTH = 2;

  // In a language whose heading this reader does not know: the last heading
  // before the section that holds the weekly row.
  function headingAboveRows(documentLike) {
    const weeks = documentLike.querySelectorAll('[data-testid="pace-week"]');
    const section = weeks.length === 1 ? weeks[0].closest("section") : null;
    if (!section) return null;
    const above = Array.from(documentLike.querySelectorAll('h1, h2, h3, h4, h5, h6, [role="heading"]'))
      .slice(0, CONTRACT.maximumLabelElementCount)
      .filter((node) => !section.contains(node)
        && (section.compareDocumentPosition(node) & 2 /* preceding */) !== 0);
    return above[above.length - 1] || null;
  }

  function planBadge(documentLike) {
    const headings = Array.from(documentLike.querySelectorAll('h1, h2, h3, h4, h5, h6, [role="heading"]'))
      .slice(0, CONTRACT.maximumLabelElementCount)
      .filter((node) => USAGE_HEADING_PATTERN.test(boundedOwnText(node, 40) || ""));
    if (headings.length > 1) return null;
    const heading = headings[0] || headingAboveRows(documentLike);
    if (!heading) return null;
    let row = heading.parentElement;
    for (let depth = 0; row && depth < PLAN_BADGE_MAXIMUM_DEPTH; depth += 1) {
      const plans = new Set();
      for (const node of Array.from(row.querySelectorAll("span, div, p, small"))) {
        if (node === heading || node.contains(heading) || heading.contains(node)) continue;
        if (node.childElementCount > 0) continue;
        const match = PLAN_BADGE_PATTERN.exec(boundedOwnText(node, 24) || "");
        if (match) plans.add(match[1].toLowerCase());
      }
      if (plans.size > 1) return null;
      if (plans.size === 1) return Array.from(plans)[0];
      row = row.parentElement;
    }
    return null;
  }

  function validateWindow(windowValue) {
    if (windowValue === null) return true;
    if (!windowValue || Object.getPrototypeOf(windowValue) !== Object.prototype) return false;
    const keys = Object.keys(windowValue).sort().join(",");
    if (keys !== "resetAt,usedPercentage") return false;
    if (finitePercentage(windowValue.usedPercentage) === null) return false;
    return windowValue.resetAt === null || normalizedTimestamp(windowValue.resetAt) !== null;
  }

  function validateObservation(value) {
    if (!value || Object.getPrototypeOf(value) !== Object.prototype) return false;
    // planLabel is optional so observations without it, from an older
    // companion, still validate.
    const keys = Object.keys(value).filter((key) => key !== "planLabel").sort().join(",");
    if (keys !== "extractorSchemaVersion,fiveHour,modelSpecificWeekly,observedAt,sourceLayoutVersion,weeklyAllModels") return false;
    if ("planLabel" in value && value.planLabel !== null && !PLAN_VALUES.includes(value.planLabel)) return false;
    if (value.extractorSchemaVersion !== CONTRACT.schemaVersion) return false;
    if (value.sourceLayoutVersion !== CONTRACT.sourceLayoutVersion) return false;
    if (!normalizedTimestamp(value.observedAt)) return false;
    if (!validateWindow(value.fiveHour) || !validateWindow(value.weeklyAllModels)) return false;
    if (value.fiveHour === null && value.weeklyAllModels === null) return false;
    if (value.modelSpecificWeekly === null) return true;
    const model = value.modelSpecificWeekly;
    if (!model || Object.getPrototypeOf(model) !== Object.prototype) return false;
    if (Object.keys(model).sort().join(",") !== "modelFamily,window") return false;
    if (!["sonnet", "opus", "haiku"].includes(model.modelFamily)) return false;
    return validateWindow(model.window) && model.window !== null;
  }

  function extract(documentLike, locationLike, now) {
    if (!exactUsageURL(locationLike) || hasLoginForm(documentLike)) return null;
    const fiveHour = quotaWindow(
      uniqueCard(documentLike, "fiveHour"), RESET_HORIZON_MINUTES.fiveHour, now
    );
    const weeklyAllModels = quotaWindow(
      uniqueCard(documentLike, "weeklyAllModels"), RESET_HORIZON_MINUTES.weekly, now
    );
    if (!fiveHour && !weeklyAllModels) return null;
    const observation = {
      fiveHour,
      weeklyAllModels,
      modelSpecificWeekly: modelSpecificWindow(documentLike, now),
      planLabel: planBadge(documentLike),
      observedAt: (now || new Date()).toISOString(),
      extractorSchemaVersion: CONTRACT.schemaVersion,
      sourceLayoutVersion: CONTRACT.sourceLayoutVersion,
    };
    // The SPA may navigate while extraction is in progress. Revalidate both
    // route and login absence after reading the bounded landmarks so a click
    // cannot carry a result from a tab that changed underneath the extractor.
    if (!exactUsageURL(locationLike) || hasLoginForm(documentLike)) return null;
    return validateObservation(observation) ? observation : null;
  }

  function extractResult(documentLike, locationLike, now) {
    // The URL gate must run before the first DOM query. Persistent host access
    // covers /new*, but UMA is allowed to inspect only the exact Usage hash.
    if (!exactUsageURL(locationLike)) {
      return { status: "routeRejected", reasonCode: FAILURE_REASONS.routeNotReady };
    }
    // On the exact route, authentication uncertainty is classified using only
    // narrow form landmarks. No Usage labels or other page content are read.
    if (hasLoginForm(documentLike)) {
      return { status: "signInRequired", reasonCode: FAILURE_REASONS.providerSessionUnavailable };
    }

    const observation = extract(documentLike, locationLike, now);
    if (observation) return { status: "success", observation };

    // The SPA can navigate while extraction is running. Recheck the route and
    // login guard before reporting a content-free failure classification.
    if (!exactUsageURL(locationLike)) {
      return { status: "routeRejected", reasonCode: FAILURE_REASONS.routeNotReady };
    }
    if (hasLoginForm(documentLike)) {
      return { status: "signInRequired", reasonCode: FAILURE_REASONS.providerSessionUnavailable };
    }
    const hasRecognizedCard = Boolean(
      uniqueCard(documentLike, "fiveHour") || uniqueCard(documentLike, "weeklyAllModels")
    );
    return {
      status: "usageUnavailable",
      reasonCode: hasRecognizedCard
        ? FAILURE_REASONS.providerStructureUnsupported
        : FAILURE_REASONS.targetDataNotReady,
    };
  }

  root.UMAClaudeUsageExtractor = Object.freeze({
    CONTRACT,
    FAILURE_REASONS,
    exactUsageURL,
    usageRouteState,
    finitePercentage,
    shareIn,
    normalizedTimestamp,
    textResetDate,
    speaksOfReset,
    validateObservation,
    extract,
    extractResult,
    failureShape,
  });
})(globalThis);
