(function () {
  "use strict";

  // Each provider's page loads only its own extractor; the page's own origin
  // picks it, so a Claude page can never run another
  // provider's extractor, or the reverse.
  const pageOrigin = globalThis.location?.origin;
  const extractor = [
    globalThis.UMAGeminiUsageExtractor, globalThis.UMAWorkBuddyUsageExtractor, globalThis.UMALibTVUsageExtractor,
    globalThis.UMAGrokUsageExtractor, globalThis.UMAJimengUsageExtractor,
  ]
    .find((candidate) => candidate && pageOrigin === candidate.CONTRACT.origin)
    || globalThis.UMAClaudeUsageExtractor;
  const pageProvider = extractor?.CONTRACT?.provider || "claude";
  const ownership = globalThis.UMAProviderOwnershipV2;
  const runtime = globalThis.browser?.runtime || globalThis.chrome?.runtime;
  if (!extractor || !ownership || !runtime) return;

  const rawNonce = ownership.parseProviderMarker(globalThis.location);
  const safariOwnedChannel = runtime.getManifest?.().manifest_version === 2;
  const recoveryCandidate = safariOwnedChannel && !rawNonce
    && extractor.exactUsageURL(globalThis.location);
  if (!rawNonce) {
    // Chromium's user-initiated toolbar read remains a separate, non-owned,
    // exact-active-tab path. Safari production never sends this message.
    watchForSignedIn();
    if (!extractor.exactUsageURL(globalThis.location)) return;
    runtime.onMessage.addListener((message) => {
      if (!message || Object.keys(message).length !== 1
          || message.type !== "umaClaudeExtractUsage") return undefined;
      const result = extractor.extractResult(document, location, new Date());
      const reply = result.status === "success"
        ? { type: "umaClaudeUsageResult", status: result.status, observation: result.observation }
        : { type: "umaClaudeUsageResult", status: result.status };
      runtime.sendMessage(reply).catch?.(() => {});
      return undefined;
    });
    if (!recoveryCandidate) return;
  }

  const readinessTimeoutMilliseconds = 20_000;
  // A tab that is not on screen runs no animation frames, so the second read
  // that confirms a stable result would otherwise wait for the page to change
  // again, or for the deadline.
  const renderTurnFallbackMilliseconds = 1_000;
  const readinessReasons = Object.freeze({
    routeNotReady: "ROUTE_NOT_READY",
    routeReadinessTimeout: "ROUTE_READINESS_TIMEOUT",
    providerDocumentNotReady: "PROVIDER_DOCUMENT_NOT_READY",
    targetDataNotReady: "TARGET_DATA_NOT_READY",
    targetDataTimeout: "TARGET_DATA_TIMEOUT",
    providerStructureUnsupported: "PROVIDER_STRUCTURE_UNSUPPORTED",
    providerSessionUnavailable: "PROVIDER_SESSION_UNAVAILABLE",
    sitePermissionMissing: "SITE_PERMISSION_MISSING",
    extractionValidationFailed: "EXTRACTION_VALIDATION_FAILED",
    requestCancelled: "REQUEST_CANCELLED",
    providerTabClosed: "PROVIDER_TAB_CLOSED",
  });
  const stateKey = "__umaClaudeOwnedProviderTabV2";
  const portName = rawNonce
    ? "umaClaudeOwnedProviderV2" : "umaClaudeOwnedProviderRecoveryV2";
  const exactKeys = (value, expected) => Boolean(value)
    && typeof value === "object"
    && Object.keys(value).sort().join(",") === expected.slice().sort().join(",");

  // Keep the provider's real hash route valid from document_start onward.
  // Waiting for the asynchronous native ownership acknowledgement left the
  // temporary nonce inside the provider-controlled hash long enough for the
  // SPA router to normalize it away. The isolated content-script world keeps
  // the one-shot nonce in memory for the ownership Port, while history state is
  // sanitized synchronously before provider routing can observe an invalid
  // `settings/usage?...` route. A later full document reload recovers only by
  // the durable request/tab/generation challenge; it never trusts URL state.
  if (rawNonce && !ownership.finalizeProviderRoute(globalThis.history, rawNonce)) return;

  if (globalThis[stateKey]) return;
  const state = {
    rawNonce,
    requestID: null,
    runtimeGenerationID: null,
    port: null,
    ownershipAccepted: false,
    extractionInFlight: false,
    extractionStarted: false,
    resultDelivered: false,
    resultAcknowledged: false,
    resultTransmissionCount: 0,
    pendingResult: null,
    readinessObserver: null,
    readinessTimeoutID: null,
    readinessResolve: null,
    readinessEvaluationScheduled: false,
    readinessEvaluationCount: 0,
    renderTurnConfirmationID: null,
    renderTurnFallbackID: null,
    evaluationSource: "mutation",
    reportedProgress: new Set(),
    lastSuccessProjection: null,
    signInConfirmationCount: 0,
    lastReadinessReason: null,
    routeListenersInstalled: false,
    reconnectsRemaining: safariOwnedChannel ? 3 : 1,
    askedOnPort: false,
    helloRepeatsRemaining: 25,
    terminal: false,
  };
  Object.defineProperty(globalThis, stateKey, { value: state, configurable: false });

  // Content-free steps for the read's diagnostic trace. Each is sent once; the
  // background page drops anything that is not one of these names.
  function noteProgress(step) {
    if (state.reportedProgress.has(step) || !state.port || !state.requestID) return;
    state.reportedProgress.add(step);
    try {
      state.port.postMessage({
        type: "umaClaudeProviderProgressV2",
        requestID: state.requestID,
        runtimeGenerationID: state.runtimeGenerationID,
        step,
      });
    } catch (_) {}
  }

  function providerResultMessage(result) {
    return result.status === "success"
      ? {
          type: "umaClaudeProviderResultV2",
          requestID: state.requestID,
          runtimeGenerationID: state.runtimeGenerationID,
          status: result.status,
          observation: result.observation,
        }
      : {
          type: "umaClaudeProviderResultV2",
          requestID: state.requestID,
          runtimeGenerationID: state.runtimeGenerationID,
          status: result.status,
          providerFailureReason: result.providerFailureReason,
        };
  }

  function flushPendingResult() {
    if (!state.pendingResult || !state.port || !state.ownershipAccepted
        || state.resultAcknowledged || state.resultDelivered
        || state.resultTransmissionCount >= 2) return;
    try {
      state.port.postMessage(providerResultMessage(state.pendingResult));
      state.resultDelivered = true;
      state.resultTransmissionCount += 1;
      noteProgress(state.resultTransmissionCount === 1
        ? `resultPostedBy-${state.evaluationSource}` : "resultResent");
    } catch (_) {}
  }

  function removeReadinessListeners() {
    if (state.readinessTimeoutID !== null) clearTimeout(state.readinessTimeoutID);
    state.readinessTimeoutID = null;
    state.readinessObserver?.disconnect();
    state.readinessObserver = null;
    cancelRenderTurnConfirmation();
    if (state.routeListenersInstalled) {
      globalThis.removeEventListener("hashchange", routeReadinessChanged);
      globalThis.removeEventListener("popstate", routeReadinessChanged);
      globalThis.removeEventListener("pageshow", routeReadinessChanged);
      globalThis.navigation?.removeEventListener?.("navigatesuccess", routeReadinessChanged);
      document.removeEventListener("DOMContentLoaded", scheduleReadinessEvaluation);
      state.routeListenersInstalled = false;
    }
  }

  function completeReadiness(result) {
    if (state.pendingResult) return;
    removeReadinessListeners();
    state.pendingResult = result.status === "success" ? result : {
      status: result.status,
      providerFailureReason: result.providerFailureReason || state.lastReadinessReason
        || readinessReasons.extractionValidationFailed,
    };
    flushPendingResult();
    const resolve = state.readinessResolve;
    state.readinessResolve = null;
    resolve?.();
  }

  function noteReadiness(reason) {
    if (Object.values(readinessReasons).includes(reason)) state.lastReadinessReason = reason;
  }

  function cancelRenderTurnConfirmation() {
    if (state.renderTurnFallbackID !== null) {
      clearTimeout(state.renderTurnFallbackID);
      state.renderTurnFallbackID = null;
    }
    if (state.renderTurnConfirmationID === null) return;
    globalThis.cancelAnimationFrame?.(state.renderTurnConfirmationID);
    state.renderTurnConfirmationID = null;
  }

  function scheduleRenderTurnConfirmation() {
    if (state.renderTurnConfirmationID !== null
        || typeof globalThis.requestAnimationFrame !== "function") return;
    const confirm = (source) => {
      cancelRenderTurnConfirmation();
      state.evaluationSource = source;
      scheduleReadinessEvaluation();
    };
    state.renderTurnConfirmationID = globalThis.requestAnimationFrame(() => confirm("frame"));
    state.renderTurnFallbackID = setTimeout(() => confirm("timer"), renderTurnFallbackMilliseconds);
  }

  function stableProjection(observation) {
    if (typeof extractor.stableProjection === "function") {
      return extractor.stableProjection(observation);
    }
    if (!observation) return null;
    // observedAt is the extraction time, not provider data. Stability is
    // proven from two equivalent sanitized quota/reset projections.
    return JSON.stringify({
      fiveHour: observation.fiveHour,
      weeklyAllModels: observation.weeklyAllModels,
      modelSpecificWeekly: observation.modelSpecificWeekly,
      planLabel: observation.planLabel === undefined ? null : observation.planLabel,
      extractorSchemaVersion: observation.extractorSchemaVersion,
      sourceLayoutVersion: observation.sourceLayoutVersion,
    });
  }

  function armReadinessObserver() {
    if (state.readinessObserver || !document.documentElement) return;
    state.readinessObserver = new MutationObserver(scheduleReadinessEvaluation);
    state.readinessObserver.observe(document.documentElement, {
      childList: true,
      subtree: true,
      characterData: true,
      attributes: true,
      attributeFilter: ["aria-valuenow", "data-used-percentage", "data-reset-at", "datetime"],
    });
  }

  function evaluateProviderReadiness(deadlineReached = false) {
    if (state.pendingResult || state.resultDelivered || !state.ownershipAccepted) return;
    const routeState = extractor.usageRouteState(globalThis.location);
    if (routeState !== "exact") {
      cancelRenderTurnConfirmation();
      state.readinessObserver?.disconnect();
      state.readinessObserver = null;
      state.lastSuccessProjection = null;
      // Signed out, some sites move the page within their own site.
      if (routeState === "signIn" || extractor.showsSignedOut?.(document, globalThis.location)) {
        noteReadiness(readinessReasons.providerSessionUnavailable);
        state.signInConfirmationCount += 1;
        if (state.signInConfirmationCount >= 2 || deadlineReached) {
          completeReadiness({
            status: "signInRequired",
            providerFailureReason: readinessReasons.providerSessionUnavailable,
          });
        } else {
          scheduleRenderTurnConfirmation();
        }
        return;
      }
      state.signInConfirmationCount = 0;
      noteReadiness(readinessReasons.routeNotReady);
      if (deadlineReached) {
        noteReadiness(readinessReasons.routeReadinessTimeout);
        completeReadiness({ status: "routeRejected" });
      }
      return;
    }
    if (document.readyState === "loading") {
      noteReadiness(readinessReasons.providerDocumentNotReady);
      if (deadlineReached) {
        completeReadiness({
          status: "usageUnavailable",
          providerFailureReason: readinessReasons.providerDocumentNotReady,
        });
      }
      return;
    }

    armReadinessObserver();
    state.readinessEvaluationCount += 1;
    const result = extractor.extractResult(document, location, new Date());
    if (result.status === "success") {
      noteProgress("dataSeen");
      const projection = stableProjection(result.observation);
      if (projection === state.lastSuccessProjection) {
        completeReadiness(result);
      } else {
        state.lastSuccessProjection = projection;
        noteReadiness(readinessReasons.targetDataNotReady);
        if (deadlineReached) {
          noteReadiness(readinessReasons.targetDataTimeout);
          completeReadiness({ status: "usageUnavailable" });
        } else {
          scheduleRenderTurnConfirmation();
        }
      }
      return;
    }
    state.lastSuccessProjection = null;
    if (result.status === "signInRequired") {
      noteReadiness(readinessReasons.providerSessionUnavailable);
      state.signInConfirmationCount += 1;
      if (state.signInConfirmationCount >= 2) completeReadiness(result);
      else if (deadlineReached) {
        completeReadiness({
          status: "signInRequired",
          providerFailureReason: readinessReasons.providerSessionUnavailable,
        });
      } else {
        scheduleRenderTurnConfirmation();
      }
      return;
    }
    state.signInConfirmationCount = 0;
    if (result.status === "routeRejected") {
      // The extractor revalidates the route after its bounded DOM read. Treat
      // an in-read SPA transition as pending until the event-driven deadline.
      noteReadiness(readinessReasons.routeNotReady);
      if (deadlineReached) {
        noteReadiness(readinessReasons.routeReadinessTimeout);
        completeReadiness({ status: "routeRejected" });
      }
      return;
    }
    const providerFailureReason = result.reasonCode
      === extractor.FAILURE_REASONS?.providerStructureUnsupported
      ? readinessReasons.providerStructureUnsupported
      : readinessReasons.targetDataNotReady;
    noteReadiness(providerFailureReason);
    if (deadlineReached) {
      completeReadiness({
        status: "usageUnavailable",
        providerFailureReason: providerFailureReason === readinessReasons.targetDataNotReady
          ? readinessReasons.targetDataTimeout : providerFailureReason,
      });
    }
  }

  // An exception would otherwise end the evaluation, and at the deadline leave
  // the read with no answer at all.
  function evaluateGuarded(deadlineReached) {
    try {
      evaluateProviderReadiness(deadlineReached);
    } catch (_) {
      noteProgress("extractorThrew");
      if (deadlineReached) {
        completeReadiness({
          status: "usageUnavailable",
          providerFailureReason: readinessReasons.targetDataTimeout,
        });
      }
    }
    // Only the evaluation a confirmation asked for is credited to it. Anything
    // after this one comes from the mutation observer unless it says otherwise.
    state.evaluationSource = "mutation";
  }

  function scheduleReadinessEvaluation() {
    if (state.readinessEvaluationScheduled || state.pendingResult || state.resultDelivered) return;
    state.readinessEvaluationScheduled = true;
    queueMicrotask(() => {
      state.readinessEvaluationScheduled = false;
      evaluateGuarded(false);
    });
  }

  function routeReadinessChanged() {
    if (extractor.usageRouteState(globalThis.location) !== "exact") {
      state.readinessObserver?.disconnect();
      state.readinessObserver = null;
    }
    scheduleReadinessEvaluation();
  }

  function extractAfterUsageLandmarksRender() {
    if (!state.ownershipAccepted || state.extractionStarted) return Promise.resolve();
    state.extractionStarted = true;
    return new Promise((resolve) => {
      state.readinessResolve = resolve;
      globalThis.addEventListener("hashchange", routeReadinessChanged);
      globalThis.addEventListener("popstate", routeReadinessChanged);
      globalThis.addEventListener("pageshow", routeReadinessChanged);
      globalThis.navigation?.addEventListener?.("navigatesuccess", routeReadinessChanged);
      document.addEventListener("DOMContentLoaded", scheduleReadinessEvaluation);
      state.routeListenersInstalled = true;
      state.readinessTimeoutID = setTimeout(() => {
        noteProgress("deadlineFired");
        try { if (extractor.failureShape) noteProgress(extractor.failureShape(document)); } catch (_) {}
        state.evaluationSource = "deadline";
        evaluateGuarded(true);
      }, readinessTimeoutMilliseconds);
      scheduleReadinessEvaluation();
    });
  }

  // Safari numbers ports separately in each page's process, so pages opened
  // together can have ports with the same number, and each then gets the
  // others' messages too. The messages that tell a page its request name the
  // provider, which has one read at a time; the rest carry that request.
  function handleBackgroundMessage(message) {
    if (state.ownershipAccepted && message?.requestID === state.requestID
        && message.type !== "umaClaudeProviderOwnershipAcceptedV2") state.askedOnPort = true;
    if (exactKeys(message, ["requestID", "runtimeGenerationID", "type"])
        && message.type === "umaClaudeProviderResultAcceptedV2"
        && message.requestID === state.requestID
        && message.runtimeGenerationID === state.runtimeGenerationID) {
      state.resultAcknowledged = true;
      state.pendingResult = null;
      return;
    }

    if (recoveryCandidate
        && exactKeys(message, ["challengeID", "provider", "requestID", "runtimeGenerationID", "type"])
        && message.type === "umaClaudeProviderRecoveryChallengeV2"
        && message.provider === pageProvider) {
      try { state.port?.postMessage({
        type: "umaClaudeProviderRecoveryResponseV2",
        challengeID: message.challengeID,
        requestID: message.requestID,
        runtimeGenerationID: message.runtimeGenerationID,
      }); } catch (_) {}
      return;
    }

    if (recoveryCandidate
        && exactKeys(message, ["provider", "requestID", "runtimeGenerationID", "type"])
        && message.type === "umaClaudeProviderRecoveryAcceptedV2"
        && message.provider === pageProvider) {
      state.requestID = message.requestID;
      state.runtimeGenerationID = message.runtimeGenerationID;
      const routeAccepted = state.rawNonce
        ? ownership.finalizeProviderRoute(globalThis.history, state.rawNonce)
        : extractor.exactUsageURL(globalThis.location);
      if (!routeAccepted) {
        state.terminal = true;
        try { state.port?.postMessage({
          type: "umaClaudeProviderMarkerRemovalFailedV2",
          requestID: state.requestID,
          runtimeGenerationID: state.runtimeGenerationID,
        }); } catch (_) {}
        return;
      }
      state.ownershipAccepted = true;
      flushPendingResult();
      return;
    }

    if (exactKeys(message, ["provider", "requestID", "runtimeGenerationID", "type"])
        && message.type === "umaClaudeProviderOwnershipAcceptedV2"
        && message.provider === pageProvider) {
      if (state.ownershipAccepted
          && (message.requestID !== state.requestID
            || message.runtimeGenerationID !== state.runtimeGenerationID)) {
        state.terminal = true;
        try { state.port?.disconnect(); } catch (_) {}
        return;
      }
      state.requestID = message.requestID;
      state.runtimeGenerationID = message.runtimeGenerationID;
      state.ownershipAccepted = true;
      flushPendingResult();
      try { state.port?.postMessage({
        type: "umaClaudeProviderReadyV2",
        requestID: state.requestID,
        runtimeGenerationID: state.runtimeGenerationID,
      }); } catch (_) {}
      return;
    }

    if (exactKeys(message, ["requestID", "runtimeGenerationID", "type"])
        && message.type === "umaClaudeProviderRouteEventV2"
        && state.ownershipAccepted
        && message.requestID === state.requestID
        && message.runtimeGenerationID === state.runtimeGenerationID) {
      // A running page answers. Safari can suspend a background tab's process,
      // and a suspended page can't answer, or do anything else.
      try {
        state.port?.postMessage({
          type: "umaClaudeProviderAliveV2",
          requestID: state.requestID,
          runtimeGenerationID: state.runtimeGenerationID,
        });
      } catch (_) {}
      state.evaluationSource = "routeEvent";
      scheduleReadinessEvaluation();
      return;
    }

    // The background page asks for this until a result is accepted, so a result
    // lost on the way costs a second rather than the whole read.
    if (exactKeys(message, ["requestID", "runtimeGenerationID", "type"])
        && message.type === "umaClaudeProviderResendResultV2"
        && state.ownershipAccepted
        && message.requestID === state.requestID
        && message.runtimeGenerationID === state.runtimeGenerationID
        && state.pendingResult
        && state.resultDelivered
        && !state.resultAcknowledged) {
      state.resultDelivered = false;
      flushPendingResult();
      return;
    }

    if (exactKeys(message, ["requestID", "runtimeGenerationID", "type"])
        && message.type === "umaClaudeExtractProviderUsageV2"
        && state.ownershipAccepted
        && message.requestID === state.requestID
        && message.runtimeGenerationID === state.runtimeGenerationID
        && !state.extractionStarted
        && !state.resultDelivered) {
      noteProgress("extractReceived");
      state.extractionInFlight = true;
      void extractAfterUsageLandmarksRender().finally(() => {
        state.extractionInFlight = false;
      });
    }
  }

  // The person's own page, once it shows that they are signed in, says so and
  // nothing more. The background passes it on only for a site whose last read
  // failed, so AUV can read it then instead of trying again and again.
  function watchForSignedIn() {
    if (typeof globalThis.setTimeout !== "function") return;
    let looksLeft = 600;
    const look = () => {
      let signedIn = false;
      try {
        signedIn = pageProvider === "claude"
          // Signed out, claude.ai leaves this address at once.
          ? document.readyState === "complete" && extractor.usageRouteState(globalThis.location) !== "rejected"
          : extractor.extractResult(document, globalThis.location, new Date()).status === "success";
      } catch (_) {}
      if (signedIn) {
        try { runtime.sendMessage(Object.freeze({ type: "umaProviderSignedInPageV1" }))?.catch?.(() => {}); } catch (_) {}
        return;
      }
      looksLeft -= 1;
      if (looksLeft > 0) globalThis.setTimeout(look, 1_000);
    };
    globalThis.setTimeout(look, 1_500);
  }

  // The hello, its answer or the page's "ready" can be lost when Safari gives
  // several pages' ports the same number, so in Safari the hello is repeated
  // until the background asks this page for its figures.
  function sayHello(port) {
    if (state.port !== port || state.terminal || state.askedOnPort) return;
    try {
      port.postMessage({
        type: "umaClaudeProviderDocumentDiscoveredV2",
        ownershipNonce: state.rawNonce,
      });
    } catch (_) {}
    if (!safariOwnedChannel || state.helloRepeatsRemaining <= 0) return;
    state.helloRepeatsRemaining -= 1;
    globalThis.setTimeout?.(() => sayHello(port), 1_000);
  }

  function connect() {
    if (state.terminal || (!state.rawNonce && !recoveryCandidate)) return;
    let port;
    try { port = runtime.connect({ name: portName }); } catch (_) { return; }
    if (!port?.onMessage?.addListener || !port?.onDisconnect?.addListener) return;
    state.port = port;
    port.onMessage.addListener(handleBackgroundMessage);
    port.onDisconnect.addListener(() => {
      if (state.port !== port) return;
      state.port = null;
      // Keep the sanitized terminal result in isolated memory until the owned
      // tab is closed. A background reload can therefore recover and receive
      // the same correlated projection once; native lifecycle CAS makes that
      // retransmission idempotent.
      if (state.pendingResult && !state.resultAcknowledged
          && state.resultTransmissionCount < 2) state.resultDelivered = false;
      // One event-driven reconnect covers a background reload; two more cover
      // Safari closing this port because another read's tab closed. A reloaded
      // provider document without the marker fails closed.
      if (!state.terminal && state.reconnectsRemaining > 0) {
        state.reconnectsRemaining -= 1;
        queueMicrotask(connect);
      }
    });
    try {
      if (rawNonce) {
        state.askedOnPort = false;
        sayHello(port);
      } else {
        port.postMessage({ type: "umaClaudeProviderRecoveryCandidateV2" });
      }
    } catch (_) {}
  }

  connect();
})();
