/// On-device OCR service (ML Kit, flag-gated) with image quality gating,
/// preprocessing and smart caching.

import 'package:clock/clock.dart';
import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:crypto/crypto.dart';
import 'package:image/image.dart' as img;
import 'package:butlery/core/base/base_service.dart';
import 'package:butlery/core/cache/lru_map.dart';
import 'package:butlery/core/constants/upload_constants.dart';
import 'package:butlery/core/l10n/app_locale.dart';
import 'package:butlery/core/utils/image_format_utils.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/ocr/device_text_recognizer.dart';
// Compile-time platform select: google_mlkit_text_recognition has no web
// implementation, so it must never reach the web compile path (a runtime
// kIsWeb guard can't help — imports resolve at compile time).
import 'package:butlery/services/ocr/device_text_recognizer_stub.dart'
    if (dart.library.io) 'package:butlery/services/ocr/device_text_recognizer_mlkit.dart';
import 'package:butlery/services/ocr/ocr_usage_tracker.dart';
import 'package:butlery/services/ocr/struck_ingredient.dart';
import 'package:butlery/services/parsing/recipe_text_heuristic.dart';
import 'package:butlery/services/parsing/sanitizers/html_sanitizer.dart';
import 'package:butlery/services/ocr/text_layout.dart';

/// OCR processing result with comprehensive metadata and quality metrics
class OCRResult {
  final String text;
  final double confidence;
  final String processingMethod;
  final Map<String, dynamic> metadata;
  final DateTime timestamp;
  final bool isSuccessful;
  final String? errorMessage;

  /// Where the words sat on the page, when the reader measured them.
  ///
  /// Null when `enable_layout_recipe_split` is off — the reader then returns
  /// characters only, and a consumer must fall back to the text rules rather
  /// than guess.
  ///
  /// A TYPED field, deliberately not a key in [metadata]: that map is dumped
  /// wholesale into debugging output, and per-line geometry would blow up every
  /// such dump. It also has to live on this object rather than beside it,
  /// because the cache stores an `OCRResult` whole under one image-hash key —
  /// which is exactly what `DocumentLayout.matchesLineCountOf` says must be
  /// true before a line index can be trusted. Split them and a cached entry
  /// from before a flag flip would hand back one provider's text with the
  /// other's geometry, and the row-count check cannot see that.
  ///
  /// One [OCRResult] is one page. The caller wraps N of them in a
  /// `DocumentLayout`, in capture order.
  final PageLayout? layout;

  /// Indices of the lines of [text] that look crossed out on the page. The
  /// lines are still in [text]. Kept here for the same reason as [layout]: an
  /// index only means something beside the text it was counted in.
  final Set<int> struckLines;

  const OCRResult({
    required this.text,
    required this.confidence,
    required this.processingMethod,
    required this.metadata,
    required this.timestamp,
    this.isSuccessful = true,
    this.errorMessage,
    this.layout,
    this.struckLines = const {},
  });

  factory OCRResult.failure({
    required String method,
    required String error,
    Map<String, dynamic>? metadata,
  }) {
    return OCRResult(
      text: '',
      confidence: 0.0,
      processingMethod: method,
      metadata: metadata ?? {},
      timestamp: clock.now(),
      isSuccessful: false,
      errorMessage: error,
    );
  }
}

/// Image quality assessment results for OCR optimization
class ImageQualityAssessment {
  final bool isGoodQuality;
  final double qualityScore; // 0.0 - 1.0
  final List<String> issues;
  final List<String> recommendations;

  /// BUT-660: hard-reject signal — OCR will not be attempted when this is
  /// true. The caller must surface [rejectionReason] to the user instead of
  /// spending OCR budget on an image that effectively cannot yield text.
  final bool isRejected;

  /// Localized actionable message shown to the user when [isRejected] is true.
  final String? rejectionReason;

  const ImageQualityAssessment({
    required this.isGoodQuality,
    required this.qualityScore,
    required this.issues,
    required this.recommendations,
    this.isRejected = false,
    this.rejectionReason,
  });
}

/// Circuit breaker state for OCR service resilience
enum CircuitBreakerState { closed, open, halfOpen }

class CircuitBreaker {
  final int failureThreshold;
  final Duration timeout;
  final Duration retryTimeout;
  final DateTime Function()? _timeProvider;

  int _failureCount = 0;
  DateTime? _lastFailureTime;
  CircuitBreakerState _state = CircuitBreakerState.closed;

  CircuitBreaker({
    this.failureThreshold = 5,
    this.timeout = const Duration(seconds: 30),
    this.retryTimeout = const Duration(minutes: 2),
    DateTime Function()? timeProvider,
  }) : _timeProvider = timeProvider;

  DateTime get _now => _timeProvider?.call() ?? clock.now();

  bool get canExecute {
    switch (_state) {
      case CircuitBreakerState.closed:
        return true;
      case CircuitBreakerState.open:
        final now = _now;
        if (_lastFailureTime != null &&
            now.difference(_lastFailureTime!) > retryTimeout) {
          _state = CircuitBreakerState.halfOpen;
          return true;
        }
        return false;
      case CircuitBreakerState.halfOpen:
        return true;
    }
  }

  void recordSuccess() {
    _failureCount = 0;
    _state = CircuitBreakerState.closed;
  }

  void recordFailure() {
    _failureCount++;
    _lastFailureTime = _now;

    if (_failureCount >= failureThreshold) {
      _state = CircuitBreakerState.open;
    }
  }

  CircuitBreakerState get state => _state;
  int get failures => _failureCount;
}

/// Comprehensive OCR extraction service with universal device compatibility
class OCRExtractionService extends BaseService {
  static OCRExtractionService? _instance;
  static OCRExtractionService get instance =>
      _instance ??= OCRExtractionService._();

  // Test dependencies (injected for testing only)
  final DateTime Function()? _testTimeProvider;
  final DeviceTextRecognizer? _testDeviceRecognizer;
  final bool Function()? _testOnDeviceEnabled;
  final bool Function()? _testLayoutEnabled;
  final FeatureFlagService? Function()? _testFeatureFlags;

  /// The singleton is built lazily with no DI constructor, so the app-scope
  /// flag service reaches it through this source, bound once at registration.
  static FeatureFlagService? Function() _featureFlagSource = _noFeatureFlags;

  static FeatureFlagService? _noFeatureFlags() => null;

  static void bindFeatureFlags(FeatureFlagService? Function() source) {
    _featureFlagSource = source;
  }

  FeatureFlagService? get _featureFlags =>
      (_testFeatureFlags ?? _featureFlagSource)();

  OCRExtractionService._({
    DateTime Function()? testTimeProvider,
    DeviceTextRecognizer? testDeviceRecognizer,
    bool Function()? testOnDeviceEnabled,
    bool Function()? testLayoutEnabled,
    FeatureFlagService? Function()? testFeatureFlags,
  }) : _testTimeProvider = testTimeProvider,
       _testDeviceRecognizer = testDeviceRecognizer,
       _testOnDeviceEnabled = testOnDeviceEnabled,
       _testLayoutEnabled = testLayoutEnabled,
       _testFeatureFlags = testFeatureFlags {
    _onDeviceCircuitBreaker = CircuitBreaker(timeProvider: testTimeProvider);
    _usageTracker = OCRUsageTracker();
  }

  /// Create OCR service for testing with injectable dependencies.
  ///
  /// When [registerAsInstance] is true the created service is also installed
  /// as the static singleton, so static test hooks that operate on `instance`
  /// (e.g. [clearCacheForTesting]) act on this mock-driven service rather than
  /// a separate default singleton.
  @visibleForTesting
  static OCRExtractionService createForTesting({
    DateTime Function()? testTimeProvider,
    DeviceTextRecognizer? testDeviceRecognizer,
    bool Function()? testOnDeviceEnabled,
    bool Function()? testLayoutEnabled,
    FeatureFlagService? Function()? testFeatureFlags,
    bool registerAsInstance = false,
  }) {
    final service = OCRExtractionService._(
      testTimeProvider: testTimeProvider,
      testDeviceRecognizer: testDeviceRecognizer,
      testOnDeviceEnabled: testOnDeviceEnabled,
      testLayoutEnabled: testLayoutEnabled,
      testFeatureFlags: testFeatureFlags,
    );
    if (registerAsInstance) {
      _instance = service;
    }
    return service;
  }

  /// Reset singleton for testing (clears instance state)
  @visibleForTesting
  static void resetForTesting() {
    _instance?.dispose();
    _instance = null;
    _featureFlagSource = _noFeatureFlags;
  }

  @override
  String get serviceName => 'OCRExtractionService';

  @override
  Future<void> onDispose() async {
    await _deviceRecognizer?.dispose();
    _deviceRecognizer = null;
    await super.onDispose();
  }

  // Circuit breakers (late initialized with time provider)
  late final CircuitBreaker _onDeviceCircuitBreaker;
  late final OCRUsageTracker _usageTracker;

  static const int _maxCacheSize = 100;

  /// Primary cache: keyed by SHA-256 of *preprocessed* bytes (BUT-666 — same
  /// logical image with different EXIF/quality collapses to one entry).
  /// BUT-817: migrated from timestamp-sort eviction (O(n log n) per evict) to
  /// LRU (O(1) per evict + recency awareness).
  late final LruMap<String, OCRResult> _cache = LruMap(
    maxSize: _maxCacheSize,
    onEvict: (key, _) => AppLogger.info(
      'cache_eviction service=OCRExtractionService cache=preprocessed key=$key bound=$_maxCacheSize',
    ),
  );

  /// Fast-path index: SHA-256 of *raw* bytes → preprocessed-bytes hash. Lets
  /// repeat-of-same-bytes (the common case) skip the preprocess pipeline and
  /// jump straight to `_cache`. Bounded the same way as `_cache`.
  late final LruMap<String, String> _rawHashToPreprocessedHash = LruMap(
    maxSize: _maxCacheSize,
    onEvict: (key, _) => AppLogger.info(
      'cache_eviction service=OCRExtractionService cache=raw_index key=$key bound=$_maxCacheSize',
    ),
  );
  static const Duration _cacheExpiry = Duration(hours: 24);
  static const int _maxImageSize = UploadConstants.maxOcrImageBytes;
  static const double _minConfidenceThreshold = 0.6;

  /// Upper bound on the on-device recognizer. Measured cost is ~400 ms/page, so this only ever fires on a
  /// genuinely stuck platform channel.
  static const Duration _onDeviceTimeout = Duration(seconds: 15);

  /// Tier 0: the platform's own recognizer. Free, offline, and the image
  /// never leaves the device. Created lazily so the web build (which gets the
  /// stub) and unit tests never touch a platform channel unless the tier runs.
  DeviceTextRecognizer? _deviceRecognizer;
  DeviceTextRecognizer get _onDeviceRecognizer =>
      _testDeviceRecognizer ??
      (_deviceRecognizer ??= createDeviceTextRecognizer());

  /// Remote Config gate. Defaults to OFF when the flag service isn't
  /// registered (unit tests, early startup) so the tier can never sneak on.
  bool get _onDeviceEnabled {
    if (_testOnDeviceEnabled != null) return _testOnDeviceEnabled();
    final flags = _featureFlags;
    return flags?.isEnabled(FeatureFlags.enableOnDeviceOcr) ?? false;
  }

  /// Whether the GEOMETRY the on-device recognizer produces decides the text
  /// and the split. Crossed-out lines are looked for either way: that only adds
  /// [OCRResult.struckLines] and never changes the text.
  ///
  /// Separate from [_onDeviceEnabled] so the rollback is real. Widening the
  /// seam changed which of two strings the parser sees for every on-device
  /// photo — not just cookbook spreads — and that is the one part of this work
  /// that can regress a path already working. Gated here, turning it off
  /// returns the exact bytes that shipped before, while the free tier keeps
  /// running.
  ///
  /// **The rollback does not reach an image already in this session's cache.**
  /// This getter is read per call, but a cache hit returns the pair that was
  /// stored — so a photo read while the flag was on keeps its layout string
  /// and its geometry, and keeps splitting by type size, until the process
  /// restarts or the 24 h TTL expires. In-memory only, so a restart clears it.
  ///
  /// Stripping the geometry on the way out would be WORSE, not a fix: the
  /// stored text is already the layout-derived string, so the result would be
  /// text from one assembly with no geometry beside it — the mismatched pair
  /// [OCRResult.layout] exists to make impossible. Pinned in
  /// `ocr_extraction_service_test`, which flips the flag between two reads of
  /// one image rather than asserting this in prose.
  bool get _layoutEnabled {
    if (_testLayoutEnabled != null) return _testLayoutEnabled();
    final flags = _featureFlags;
    return flags?.isEnabled(FeatureFlags.enableLayoutRecipeSplit) ?? false;
  }

  DateTime get _now => _testTimeProvider?.call() ?? clock.now();

  /// Initialize OCR service
  @override
  Future<void> initialize() async {
    // OCR service ready - provider: on-device ML Kit (free, flag-gated)
  }

  /// Record OCR usage - delegates to usage tracker
  void _recordUsage(String provider) => _usageTracker.recordUsage(provider);

  /// Get usage statistics (for monitoring dashboard)
  Map<String, dynamic> getUsageStats() => _usageTracker.getUsageStats();

  /// Extract text from an image with the on-device recognizer.
  ///
  /// Two-level cache:
  /// 1. Fast path: SHA-256 of raw bytes → preprocessed-bytes hash. Repeat
  ///    of the exact same input skips preprocessing entirely.
  /// 2. Slow path: preprocess → SHA-256 of preprocessed bytes. Same logical
  ///    image with different EXIF/quality/container collapses to one cache
  ///    entry (BUT-666 — old raw-bytes-only hash spent OCR budget on
  ///    visually identical images).
  Future<OCRResult> extractText(Uint8List imageBytes) async {
    final rawHash = _generateImageHash(imageBytes);

    final knownPreprocessedHash = _rawHashToPreprocessedHash[rawHash];
    if (knownPreprocessedHash != null) {
      final cached = _getCachedResult(knownPreprocessedHash);
      if (cached != null) {
        _recordUsage('cache_hits');
        return cached;
      }
      _rawHashToPreprocessedHash.remove(rawHash);
    }

    final qualityAssessment = await assessImageQuality(imageBytes);

    // BUT-660: hard-reject before any preprocessing or OCR call, on inputs
    // that cannot yield usable text (resolution below [_minOcrShortEdgePx],
    // or undecodable and very few bytes).
    if (qualityAssessment.isRejected) {
      return OCRResult.failure(
        method: 'pre_ocr_quality_gate',
        error:
            qualityAssessment.rejectionReason ??
            'Image rejected by quality gate before OCR',
        metadata: {
          'quality_assessment': qualityAssessment.qualityScore,
          'recommendations': qualityAssessment.recommendations,
          'rejected_by_gate': true,
        },
      );
    }

    final (preprocessedImage, page) = _preprocessImage(imageBytes);

    final imageHash = _generateImageHash(preprocessedImage);
    final cachedResult = _getCachedResult(imageHash);
    if (cachedResult != null) {
      _rawHashToPreprocessedHash[rawHash] = imageHash;
      _recordUsage('cache_hits');
      return cachedResult;
    }
    OCRResult result;
    // BUT-963: capture each provider's last exception so the failure path
    // can classify the cause (rate limit / timeout / network / generic)
    // instead of collapsing every failure to "try better lighting."
    final providerErrors = <String, String>{};

    // Tier 0 unusable (flag off, web stub, or recognizer unavailable): nothing
    // can be attempted, so providerErrors stays empty and the failure path
    // would classify as "generic" — surfacing the misleading "try better
    // lighting" copy for what is really an unavailable service. The breaker
    // is reported `open` so the message builder's "services unavailable"
    // branch produces accurate copy.
    final onDeviceUsable = _onDeviceEnabled && _onDeviceRecognizer.isAvailable;
    if (!onDeviceUsable) {
      return OCRResult.failure(
        method: 'no_provider_configured',
        error: 'OCR unavailable: on-device recognition is not enabled',
        metadata: {
          'quality_assessment': qualityAssessment.qualityScore,
          'recommendations': qualityAssessment.recommendations,
          'circuit_breakers': {'on_device_state': 'open'},
          'failure_classification': 'unavailable',
          'provider_errors': const <String, String>{},
        },
      );
    }

    // Tier 0 — the platform's own recognizer. Free, offline, private. TWO
    // independent gates, and each catches what the other cannot:
    // RecipeTextHeuristic rejects non-recipes (a receipt scores high on text
    // quality), and the confidence threshold below rejects thin or partial
    // reads (a half-read page is recipe-SHAPED but poor). Dropping either one
    // has a live test that reddens; do not "simplify" them into one.
    if (_onDeviceCircuitBreaker.canExecute) {
      try {
        // Sanitize BEFORE the heuristic gate, so the gate judges the text that
        // will actually be stored. This service is the only sanitization
        // boundary on the path — `photo_import_strategy` and
        // `photo_import_viewmodel` consume `ocrResult.text` directly, persist
        // it to the draft, and it later lands in a GDPR export.
        //
        // The call is bounded, because without it a stalled platform channel
        // hangs the import forever: the recognizer's contract is "never
        // throw", so nothing else would trip the breaker. Generous against the
        // ~400 ms/page measured on a Pixel 9a.
        final raw = await _onDeviceRecognizer
            .recognize(preprocessedImage)
            .timeout(_onDeviceTimeout);
        // The CALLER picks which string ships, from the flag — the recognizer
        // hands over both. Off, this is byte-identical to what shipped before
        // the seam widened, which is what makes the rollback real.
        final useLayout = _layoutEnabled;
        final rawText = raw == null
            ? null
            : (useLayout
                  ? (raw.layoutText ?? raw.providerText)
                  : raw.providerText);
        // Sanitizing the WHOLE string is safe here, and that is not obvious.
        // `sanitizeText` removes null bytes, substitutes 18 single-character
        // homoglyphs, and strips a control-character class that deliberately
        // EXCLUDES tab, line feed and carriage return. Every operation is a
        // single-character replace, so it distributes over concatenation and
        // can never add, remove or merge a ROW - which is what keeps the
        // layout's line indices addressing the right rows of this sanitized
        // text. Pinned by `html_sanitizer_test`; if that law ever fails, this
        // call has to move to per-line. (The class is described rather than
        // quoted: a comment spelling non-printing characters is how one got
        // written into this file as real bytes.)
        final text = rawText == null
            ? null
            : HtmlSanitizer.instance.sanitizeText(rawText);
        final onDeviceConfidence = text == null
            ? 0.0
            : _calculateConfidenceFromText(text);
        if (text != null &&
            text.isNotEmpty &&
            onDeviceConfidence >= _minConfidenceThreshold &&
            RecipeTextHeuristic.looksLikeRecipe(text)) {
          _onDeviceCircuitBreaker.recordSuccess();
          _recordUsage('on_device');
          result = OCRResult(
            text: text,
            // Scored from the text, never a constant: this value is rendered
            // as the confidence badge and drives the import viewmodel's
            // warnings, so a fabricated 0.6 would paint every free read as
            // "medium quality" and emit bogus better-lighting tips.
            confidence: onDeviceConfidence,
            processingMethod: 'on_device',
            metadata: const {'provider': 'mlkit', 'cost_usd': 0},
            timestamp: _now,
            // Gated on the flag, because with it off `text` is the
            // provider's assembly, and geometry measured against a DIFFERENT
            // string is the one thing worse than no geometry —
            // `matchesLineCountOf` would often let it through, since the two
            // strings often share a row count. (Less often since 2026-08-08 —
            // `edge_crop.dart` removes rows from the layout string only — but
            // "often" is still too often to rely on, which is why this is
            // gated rather than trusted.)
            //
            // The flag arm alone does not make the pair safe; the invariant
            // does. `RecognitionResult.layoutText` IS `layout?.text`, so the
            // `??` fallback above fires exactly when there is no geometry to
            // store. There is no state where this ships the provider's string
            // beside a real layout. Keep them one getter apart, or that
            // guarantee turns back into a coincidence.
            //
            // This travels with `text` into the cache as one object, which is
            // what makes a flag flip safe: the pair is always consistent, even
            // for an entry written before the flip.
            layout: useLayout ? raw?.layout : null,
            struckLines: struckLinesOf(text, raw?.layout, page),
          );
          _cacheResult(imageHash, result, rawHash: rawHash);
          return result;
        }
        if (raw != null) {
          // Gate rejection is a real outcome, not a non-event: recording it is
          // what makes the field accept-rate measurable outside the corpus.
          // Kept separate from the null case below — folding them together
          // would file a broken recognizer as a heuristic rejection and make
          // the accept rate unreadable.
          _recordUsage('on_device_rejected');
        } else {
          _recordUsage('on_device_error');
          // The recognizer's contract is "never throw", so this null is the
          // ONLY failure signal it can emit. Without recording it the breaker
          // could never open, and a device with permanently broken ML Kit
          // would pay a file write plus a platform round-trip on every import,
          // forever, with no backoff.
          _onDeviceCircuitBreaker.recordFailure();
        }
      } catch (e) {
        _onDeviceCircuitBreaker.recordFailure();
        // This catch is the ONLY branch the on-device timeout can reach, so a
        // stuck platform channel — the exact event the timeout exists for —
        // was invisible to the tracker whose accept-rate split the flag
        // decision rests on.
        _recordUsage('on_device_error');
        providerErrors['on_device'] = e.toString();
      }
    }

    // BUT-963: aggregate the captured provider exceptions into one of a
    // small enum of failure causes. The viewmodel picks user-facing copy
    // from this classification rather than mapping raw exception strings.
    final classification = _classifyProviderErrors(providerErrors);
    final failureResult = OCRResult.failure(
      method: 'user_recovery',
      error: 'OCR failed. Try: better lighting, clearer image, or manual input',
      metadata: {
        'quality_assessment': qualityAssessment.qualityScore,
        'recommendations': qualityAssessment.recommendations,
        'circuit_breakers': {
          'on_device_state': _onDeviceCircuitBreaker.state.name,
        },
        'failure_classification': classification,
        'provider_errors': providerErrors,
      },
    );

    // Don't cache failures — they may be transient and caching them for 24h
    // would prevent successful retries.
    return failureResult;
  }

  /// BUT-963: classify a map of {provider → error string} into one of
  /// {rate_limit, timeout, network, unavailable, generic}. The viewmodel
  /// uses the result to pick localized copy. We pick the FIRST matching
  /// category in priority order — rate_limit wins over timeout wins over
  /// network — because the user-facing remedy differs (wait-then-retry vs
  /// check-connection).
  ///
  /// `unavailable` is reserved for "no provider could even be attempted"
  /// (caller decides via circuit-breaker states); this helper only sees
  /// providers that actually threw.
  /// BUT-1022: testing seam — the metadata-string contract between this
  /// classifier and `PhotoImportViewModel._buildEnhancedErrorMessage` is
  /// load-bearing. Direct unit coverage avoids the heavy HTTP-mocking dance
  /// that integration tests would require.
  @visibleForTesting
  static String classifyProviderErrorsForTesting(Map<String, String> errors) =>
      _classifyProviderErrors(errors);

  static String _classifyProviderErrors(Map<String, String> errors) {
    if (errors.isEmpty) return 'generic';
    final joined = errors.values.join(' | ').toLowerCase();
    if (joined.contains('429') ||
        joined.contains('rate limit') ||
        joined.contains('rate-limit') ||
        joined.contains('too many requests') ||
        joined.contains('quota')) {
      return 'rate_limit';
    }
    if (joined.contains('timeout') || joined.contains('timed out')) {
      return 'timeout';
    }
    if (joined.contains('socketexception') ||
        joined.contains('connection') ||
        joined.contains('network') ||
        joined.contains('unreachable') ||
        joined.contains('failed host lookup')) {
      return 'network';
    }
    return 'generic';
  }

  /// Assess image quality for OCR optimization (Phase 2 Enhancement - Now public for ViewModel access).
  /// [imageBytes] Raw image data to assess for OCR suitability
  /// Evaluates image quality metrics including size, resolution, and format to determine
  /// OCR readiness and provide actionable recommendations for improving extraction success.
  /// **Quality Assessment Process:**
  /// - Size validation: too large (>10MB), or too few pixels to read
  /// - Format validation: Optimal JPEG/PNG format checking
  /// - Quality scoring: 0.0-1.0 score based on image characteristics
  /// - Recommendation generation: Specific suggestions for improvement
  /// **Returns**: ImageQualityAssessment with score, issues list, and recommendations
  /// **Usage**: Called by ViewModel before OCR to warn users about quality issues
  Future<ImageQualityAssessment> assessImageQuality(
    Uint8List imageBytes,
  ) async {
    final issues = <String>[], recommendations = <String>[];
    double qualityScore = 1.0;
    bool isRejected = false;
    String? rejectionReason;

    if (imageBytes.length > _maxImageSize) {
      issues.add(AppLocale.current.ocrImageTooLarge);
      recommendations.add(AppLocale.current.ocrCompressImage);
      qualityScore -= 0.2;
    }
    if (!ImageFormatUtils.isSupportedImage(imageBytes)) {
      issues.add(AppLocale.current.ocrImageFormatNotOptimal);
      recommendations.add(AppLocale.current.ocrUseJpegOrPng);
      qualityScore -= 0.1;
    }

    // Pixels decide whether OCR can read an image: a sharp screenshot can be
    // well under the byte floor. Bytes are judged only when the dimensions
    // cannot be decoded.
    final shortEdge = _shortEdgePixels(imageBytes);
    final String? tooSmallIssue;
    if (shortEdge != null) {
      tooSmallIssue = shortEdge < _minOcrShortEdgePx
          ? AppLocale.current.ocrImageResolutionTooLow
          : null;
    } else {
      tooSmallIssue = imageBytes.length < UploadConstants.minOcrImageBytes
          ? AppLocale.current.ocrImageTooSmall
          : null;
    }
    if (tooSmallIssue != null) {
      issues.add(tooSmallIssue);
      recommendations.add(AppLocale.current.ocrUseHigherResolution);
      qualityScore -= 0.3;
      isRejected = true;
      rejectionReason = AppLocale.current.ocrImageRejected;
    }

    return ImageQualityAssessment(
      isGoodQuality: qualityScore >= 0.6 && issues.isEmpty,
      qualityScore: math.max(0.0, qualityScore),
      issues: issues,
      recommendations: recommendations,
      isRejected: isRejected,
      rejectionReason: rejectionReason,
    );
  }

  /// BUT-660: minimum short-edge resolution for OCR to have any chance of
  /// succeeding. Backends produce garbage below this — the gate prevents
  /// burning OCR budget on inputs guaranteed to fail.
  static const int _minOcrShortEdgePx = 600;

  /// Decode just enough of [imageBytes] to read pixel dimensions and return
  /// the short edge. Returns null on decode failure (format check above will
  /// catch the bad-format case separately). The decode is heavier than a
  /// header-only read but matches the existing preprocessing path.
  int? _shortEdgePixels(Uint8List imageBytes) {
    try {
      final decoded = img.decodeImage(imageBytes);
      if (decoded == null) return null;
      return math.min(decoded.width, decoded.height);
    } catch (_) {
      return null;
    }
  }

  /// Preprocess image for optimal OCR results.
  ///
  /// Pure-function pipeline (deterministic — same input bytes always produce
  /// identical output bytes, enabling stable cache keys):
  /// 1. EXIF-orientation correction via `bakeOrientation()` so phone photos
  ///    taken sideways are uprighted before OCR.
  /// 2. Downscale so the long edge is at most [_maxLongEdge]; larger inputs only
  ///    inflate latency.
  /// 3. Greyscale + mild contrast stretch — helps OCR on low-light and
  ///    low-contrast cookbook photos.
  /// 4. JPEG re-encode at quality [_jpegQuality] to cap size and give the
  ///    recognizer a consistent input format.
  ///
  /// On decode failure (corrupted bytes, unsupported format) the original
  /// bytes are returned so the recognizer still gets a chance — it may have
  /// format-specific handling we don't.
  ///
  /// The page comes back beside its bytes, null when it could not be decoded:
  /// the recognizer's boxes are measured on exactly these pixels.
  static (Uint8List, img.Image?) _preprocessImage(Uint8List imageBytes) {
    img.Image? decoded;
    try {
      decoded = img.decodeImage(imageBytes);
    } catch (_) {
      // Some malformed inputs (notably tiny garbage) can throw out-of-range
      // errors from individual decoders inside the `image` package's
      // detection loop. Treat any decode error the same as a null decode:
      // hand the original bytes through and let the OCR provider decide.
      return (imageBytes, null);
    }
    if (decoded == null) {
      // Couldn't decode — let the upstream provider try the raw bytes
      return (imageBytes, null);
    }

    // Step 1: bake EXIF orientation into pixels
    var image = img.bakeOrientation(decoded);

    // Step 2: downscale long edge to _maxLongEdge if larger
    final longEdge = math.max(image.width, image.height);
    if (longEdge > _maxLongEdge) {
      if (image.width >= image.height) {
        image = img.copyResize(
          image,
          width: _maxLongEdge,
          interpolation: img.Interpolation.linear,
        );
      } else {
        image = img.copyResize(
          image,
          height: _maxLongEdge,
          interpolation: img.Interpolation.linear,
        );
      }
    }

    // Step 3: greyscale + mild contrast stretch
    image = img.grayscale(image);
    image = img.contrast(image, contrast: 115); // ~1.15x contrast

    // Step 4: re-encode as JPEG q=85
    final jpegBytes = img.encodeJpg(image, quality: _jpegQuality);
    return (Uint8List.fromList(jpegBytes), image);
  }

  /// Maximum long-edge in pixels after downscale. OCR engines don't gain
  /// accuracy beyond ~2K and larger inputs only inflate cost/latency.
  static const int _maxLongEdge = 2048;

  /// JPEG quality for re-encode. 85 is the standard "visually lossless,
  /// half the file size" sweet spot.
  static const int _jpegQuality = 85;

  /// Pure-function preprocessing entry point — exposed for unit tests.
  ///
  /// Idempotent in the sense that running it on already-preprocessed bytes
  /// will produce a different (re-encoded) result, but for any single input
  /// the output is deterministic.
  @visibleForTesting
  static Uint8List preprocessImageForOcr(Uint8List imageBytes) =>
      _preprocessImage(imageBytes).$1;

  /// Calculate confidence score from extracted text (universal method)
  double _calculateConfidenceFromText(String text) {
    if (text.isEmpty) return 0.0;

    final textLength = text.trim().length;
    final lineCount = text
        .split('\n')
        .where((line) => line.trim().isNotEmpty)
        .length;

    if (textLength == 0) return 0.0;
    if (textLength < 10) return 0.3;
    if (textLength < 30) return 0.5;
    if (textLength < 100) return 0.7;

    const baseConfidence = 0.8;
    final structureBonus = math.min(0.2, lineCount * 0.03);

    const keywords = [
      'ingrediens',
      'tillsätt',
      'vispa',
      'stek',
      'portioner',
      'minut',
    ];
    final keywordMatches = keywords
        .where((k) => text.toLowerCase().contains(k))
        .length;
    final keywordBonus = math.min(0.15, keywordMatches * 0.03);
    return math.min(1.0, baseConfidence + structureBonus + keywordBonus);
  }

  /// Generate hash for image caching
  String _generateImageHash(Uint8List imageBytes) {
    final digest = sha256.convert(imageBytes);
    return digest.toString();
  }

  /// Get cached OCR result if available and not expired
  OCRResult? _getCachedResult(String imageHash) {
    final cached = _cache[imageHash];
    if (cached != null) {
      final age = _now.difference(cached.timestamp);
      if (age <= _cacheExpiry) {
        return cached;
      } else {
        _cache.remove(imageHash);
      }
    }
    return null;
  }

  /// Cache OCR result. When a [rawHash] is supplied, also populates the
  /// fast-path index so a repeat of the exact same input bytes can skip
  /// preprocessing. LruMap handles size-bound eviction per insertion.
  void _cacheResult(String imageHash, OCRResult result, {String? rawHash}) {
    _cache[imageHash] = result;
    if (rawHash != null) {
      _rawHashToPreprocessedHash[rawHash] = imageHash;
    }
  }

  /// Get comprehensive OCR service status
  Map<String, dynamic> getServiceStatus() {
    return {
      'timestamp': clock.now().toIso8601String(),
      'cache_size': _cache.length,
      'circuit_breakers': {
        'on_device': {
          'state': _onDeviceCircuitBreaker.state.name,
          'failures': _onDeviceCircuitBreaker.failures,
          'can_execute': _onDeviceCircuitBreaker.canExecute,
        },
      },
      'device_compatibility': 'universal_ios_android',
      'api_keys_configured': {
        // Tier 0 needs no key — it is reported here as "usable" so a reader of
        // this map can tell a device-only configuration from a broken one.
        'on_device': _onDeviceEnabled && _onDeviceRecognizer.isAvailable,
      },
      'configuration': {
        'max_image_size_mb': _maxImageSize / (1024 * 1024),
        'min_confidence_threshold': _minConfidenceThreshold,
        'cache_expiry_hours': _cacheExpiry.inHours,
        'max_cache_size': _maxCacheSize,
      },
    };
  }

  /// Clear the service's own in-memory caches. Shared by [dispose] and the
  /// test hook so a test can reset OCR state without tearing down the
  /// singleton. The BaseService cache is cleared separately via
  /// [clearAllCache] — these LruMaps are not part of it.
  void _clearLocalCaches() {
    _cache.clear();
    _rawHashToPreprocessedHash.clear();
  }

  /// Clear cache for testing. Clears both the BaseService cache and the
  /// service's own OCR-result / raw-hash-index LruMaps — otherwise a test
  /// would see stale cache hits from a prior test's extractions.
  @visibleForTesting
  static void clearCacheForTesting() {
    instance.clearAllCache();
    instance._clearLocalCaches();
  }

  @override
  Future<void> dispose() async {
    _clearLocalCaches();
    await super.dispose();
  }
}
