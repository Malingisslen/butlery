import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart'
    show compute, kIsWeb, visibleForTesting;
import 'package:path_provider/path_provider.dart';

import 'package:butlery/services/tagging/describing_words.dart';
import 'package:butlery/utils/text/compound_head.dart';
import 'package:butlery/utils/text/ingredient_alternatives.dart';
import 'package:butlery/utils/text/one_slip.dart';
import 'package:butlery/core/mixins/error_handling_mixin.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/tagging/ingredient_allergen_impact.dart';
import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/repositories/interfaces/ingredient_freshness.dart';
import 'package:butlery/repositories/interfaces/ingredient_repository.dart';
import 'package:butlery/core/constants/firestore_collections.dart';

/// Firebase implementation of the ingredient repository.
///
/// Read-only access to the global ingredients collection. The cache uses a
/// TTL with stale-while-revalidate semantics: cold-cache reads await a
/// fetch; stale reads serve immediately and refresh in the background.
/// A one-shot `.get()` (not `.snapshots()`) is used because the collection
/// is admin-managed and a permanent listener streamed the full set on
/// every Firestore reconnect.
class FirebaseIngredientRepository
    with ErrorHandlingMixin
    implements IngredientRepository, IngredientFreshness {
  final FirebaseFirestore _firestore;

  final Map<String, IngredientData> _cache = {};
  final Map<String, String> _swedishNameIndex = {};
  final Map<String, String> _englishNameIndex = {};
  final Map<String, String> _aliasIndex = {};

  // Every id a name or alias key was indexed for, across all three indexes,
  // because each index keeps only one id per key ([idsForKey]).
  final Map<String, Set<String>> _idsByKey = {};
  final Set<String> _compoundNames = {};

  // The keys of [_idsByKey] whose food an allergen or diet verdict can read,
  // without spaces and by length ([idsNear]).
  Map<int, Map<String, Set<String>>>? _riskNames;

  /// When the cache was last populated. `null` means uninitialized.
  DateTime? _cacheLoadedAt;

  /// BUT-1475: highest server `updatedAt` seen across the loaded ingredients.
  /// The delta-refresh baseline — a background refresh only re-fetches docs
  /// changed since this timestamp (server-sourced on both sides, so it is
  /// immune to client clock skew). `null` when no loaded doc carried an
  /// `updatedAt` (legacy docs), which forces a full reload instead.
  Timestamp? _maxUpdatedAt;

  /// See [readAt]. Never goes back: a full load lacks an ingredient that has
  /// been removed, whose change these foods still are newer than.
  DateTime? _readAt;

  /// How soon a registry read from the device's own cache is asked for again.
  static const _offlineRetry = Duration(minutes: 5);

  static const _deletedStatus = 'deleted';
  static const _diskCacheFileName = 'ingredients_cache_v1.json';
  static const _diskCacheSchemaVersion = 1;

  /// Check structural rejection before disk recovery catches decoding errors.
  @visibleForTesting
  static bool hasValidSnapshotShape(String raw) =>
      _decodeIngredientDiskCache(raw) != null;

  /// Optional injected disk-cache hooks (primarily for unit tests).
  final Future<String?> Function()? _readDiskCache;
  final Future<void> Function(String json)? _writeDiskCache;
  final Future<void> Function()? _deleteDiskCache;

  /// Monotonically bumped on [clearCache] so an in-flight background
  /// [_persistToDisk] never resurrects stale cache after a clear.
  int _diskEpoch = 0;

  /// In-flight refresh so concurrent callers coalesce to one fetch.
  Future<void>? _inFlightLoad;

  /// Whether [_inFlightLoad] is a FULL reload (true) vs a delta/TTL refresh
  /// (false). A [forceRefresh] may coalesce onto an in-flight full load, but
  /// must never settle for an in-flight delta — it guarantees a complete
  /// re-fetch (BUT-1475). Only meaningful while [_inFlightLoad] is non-null.
  bool _inFlightIsFull = false;

  final DateTime Function() _now;

  /// How long the cache is considered fresh before a background refresh.
  final Duration cacheTtl;

  /// Callbacks to notify when cache is invalidated.
  final List<void Function()> _onCacheInvalidatedListeners = [];

  FirebaseIngredientRepository({
    FirebaseFirestore? firestore,
    Duration? cacheTtl,
    DateTime Function()? now,
    Future<String?> Function()? readDiskCache,
    Future<void> Function(String json)? writeDiskCache,
    Future<void> Function()? deleteDiskCache,
  }) : _firestore = firestore ?? FirebaseFirestore.instance,
       cacheTtl = cacheTtl ?? const Duration(hours: 1),
       _now = now ?? DateTime.now,
       _readDiskCache = readDiskCache,
       _writeDiskCache = writeDiskCache,
       _deleteDiskCache = deleteDiskCache;

  /// Adds a listener to be notified when the ingredient cache is invalidated.
  ///
  /// Useful for triggering re-tagging of recipes after ingredient sync.
  @override
  void addCacheInvalidationListener(void Function() listener) {
    _onCacheInvalidatedListeners.add(listener);
  }

  /// Removes a cache invalidation listener.
  @override
  void removeCacheInvalidationListener(void Function() listener) {
    _onCacheInvalidatedListeners.remove(listener);
  }

  /// Notifies all listeners that the cache was invalidated.
  /// MED-8: Wraps each listener call in try-catch to prevent one failing
  /// listener from blocking others.
  void _notifyCacheInvalidated() {
    for (final listener in _onCacheInvalidatedListeners) {
      try {
        listener();
      } catch (e, stack) {
        AppLogger.error(
          'MED-8: Cache invalidation listener failed',
          e,
          'FirebaseIngredientRepository',
          stack,
        );
        // Continue notifying other listeners even if one fails
      }
    }
  }

  /// Initializes the repository with a one-time cache load.
  ///
  /// Uses a single fetch instead of a permanent Firestore listener.
  /// The ingredients collection is admin-managed and changes rarely,
  /// so a one-time load per app session is sufficient. Call [forceRefresh]
  /// if a mid-session reload is needed.
  Future<void> initialize() async {
    await loadCache();
  }

  /// Forces a full cache reload from Firestore.
  ///
  /// Use when admin has updated the ingredients collection mid-session.
  Future<void> forceRefresh() async {
    final loaded = _cacheLoaded;
    final before = _serverReads;
    await loadCache(forceReload: true);
    // A reload the server answered has told them itself, a first load has not.
    if (!loaded || _serverReads == before) _notifyCacheInvalidated();
  }

  @override
  Future<DateTime?> readAt() async {
    await _ensureCacheLoaded();
    return _readAt;
  }

  @override
  Future<bool> refreshTo(DateTime time) async {
    // One already on its way may have been answered before the change.
    try {
      await _inFlightLoad;
    } catch (_) {}
    final before = _serverReads;
    await _refreshCacheInBackground();
    if (_serverReads == before) return false;
    _raiseReadAt(time);
    return true;
  }

  /// How many times the server, not the device's cache, has answered.
  int _serverReads = 0;

  void _raiseReadAt(DateTime? time) {
    if (time == null) return;
    final current = _readAt;
    if (current == null || time.isAfter(current)) _readAt = time;
  }

  /// Collection reference.
  CollectionReference<Map<String, dynamic>> get _collection =>
      _firestore.collection(FirestoreCollections.ingredients);

  bool get _cacheLoaded => _cacheLoadedAt != null;

  bool get _isCacheStale {
    final loadedAt = _cacheLoadedAt;
    if (loadedAt == null) return false;
    return _now().difference(loadedAt) >= cacheTtl;
  }

  /// Cold-cache reads await a fetch; stale reads return immediately and
  /// kick off a background refresh.
  Future<void> _ensureCacheLoaded() async {
    if (!_cacheLoaded) {
      await loadCache();
      return;
    }
    if (_isCacheStale) {
      // ignore: unawaited_futures
      _refreshCacheInBackground();
    }
  }

  /// BUT-1475: the TTL-driven background refresh fetches ONLY the ingredients
  /// changed since the last load (a delta query on `updatedAt`), instead of
  /// re-downloading the whole ~5.6k-doc collection every hour. In steady state
  /// (an admin-managed collection that changes rarely) the delta query returns
  /// zero docs, collapsing the hourly refresh from thousands of reads to one
  /// empty query. Coalesced through [_inFlightLoad] so concurrent stale reads
  /// fire a single refresh.
  Future<void> _refreshCacheInBackground() async {
    if (_inFlightLoad != null) return;
    final future = _deltaRefreshOrFull();
    _inFlightLoad = future;
    _inFlightIsFull = false;
    try {
      await future;
    } catch (_) {
      // _deltaRefreshOrFull already logged. Stale data continues to serve.
    } finally {
      _inFlightLoad = null;
    }
  }

  /// Re-fetches only ingredients with `updatedAt` newer than [_maxUpdatedAt]
  /// and merges them into the cache. Falls back to a full reload when there is
  /// no server-timestamp baseline, so a collection of legacy docs without
  /// `updatedAt` never silently stops refreshing. On any error the existing
  /// (stale) cache keeps serving — the same degrade-not-crash contract as the
  /// full load (BUT-1331).
  ///
  /// A removed ingredient comes through as one with status `deleted`, 30 days
  /// before its document goes; a delta cannot see a document that is gone.
  Future<void> _deltaRefreshOrFull({bool fromColdHydration = false}) async {
    final baseline = _maxUpdatedAt;
    if (baseline == null) {
      await _doFullLoadFromFirestore();
      return;
    }
    try {
      final snapshot = await _collection
          .where('updatedAt', isGreaterThan: baseline)
          .get();
      if (snapshot.metadata.isFromCache) {
        if (fromColdHydration) {
          _cacheLoadedAt = _now().subtract(cacheTtl - _offlineRetry);
        }
        return;
      }
      _serverReads++;
      if (snapshot.docs.isEmpty) {
        // Nothing changed since the last load — restamp freshness so the TTL
        // window resets without another delta query until it lapses again.
        _cacheLoadedAt = _now();
        return;
      }
      var maxTs = baseline;
      for (final doc in snapshot.docs) {
        final ingredient = IngredientData.fromFirestore(doc);
        if (ingredient.status == _deletedStatus) {
          _cache.remove(ingredient.id);
        } else {
          _cache[ingredient.id] = ingredient;
        }
        final ts = _readUpdatedAt(doc.data());
        if (ts != null && ts.compareTo(maxTs) > 0) maxTs = ts;
      }
      // Rebuild the lookup indexes from the merged cache: an edited doc's old
      // name/alias keys must not linger, and index rebuild off the in-memory
      // map costs no extra reads.
      _rebuildIndexes();
      _maxUpdatedAt = maxTs;
      _raiseReadAt(maxTs.toDate());
      _cacheLoadedAt = _now();
      AppLogger.info(
        'Ingredient cache delta refresh: ${snapshot.docs.length} changed doc(s)',
      );
      unawaited(_persistToDisk());
      _notifyCacheInvalidated();
    } catch (e, stack) {
      if (fromColdHydration) {
        _cacheLoadedAt = _now().subtract(cacheTtl - _offlineRetry);
      }
      AppLogger.error(
        'Ingredient delta refresh failed; serving stale cache: $e',
        stack,
      );
    }
  }

  /// Reads a doc's server `updatedAt` timestamp, or `null` when absent/typed
  /// otherwise (a not-yet-resolved `serverTimestamp` sentinel included).
  Timestamp? _readUpdatedAt(Map<String, dynamic>? data) {
    final value = data?['updatedAt'];
    return value is Timestamp ? value : null;
  }

  /// Clears and repopulates every lookup index from the current [_cache]. Used
  /// after a delta merge so edited docs don't leave stale index entries.
  void _rebuildIndexes() {
    _swedishNameIndex.clear();
    _englishNameIndex.clear();
    _aliasIndex.clear();
    _compoundNames.clear();
    _idsByKey.clear();
    _riskNames = null;
    for (final ingredient in _cache.values) {
      _addToCache(ingredient);
    }
  }

  /// Loads all ingredients into memory.
  ///
  /// [forceReload] re-fetches even if already loaded (used by TTL refresh
  /// and [forceRefresh]).
  Future<void> loadCache({bool forceReload = false}) async {
    if (_cacheLoaded && !forceReload) return;
    final inFlight = _inFlightLoad;
    // A plain (non-forced) load coalesces onto ANY in-flight fetch. A
    // forceReload coalesces only onto an in-flight FULL load; if a delta
    // refresh is in flight it waits for that to drain, then runs its own full
    // load — it must never return a partial delta to a caller that asked for a
    // complete re-fetch (BUT-1475).
    if (inFlight != null && (!forceReload || _inFlightIsFull)) return inFlight;
    if (inFlight != null) {
      try {
        await inFlight;
      } catch (_) {
        // The in-flight fetch logged its own failure; proceed to a full load.
      }
    }

    final future = _doLoadCache(allowDiskCache: !forceReload);
    _inFlightLoad = future;
    _inFlightIsFull = true;
    try {
      await future;
    } finally {
      _inFlightLoad = null;
      _inFlightIsFull = false;
    }
  }

  Future<void> _doLoadCache({bool allowDiskCache = true}) async {
    if (allowDiskCache) {
      _maxUpdatedAt = await _hydrateFromDisk();
      if (_maxUpdatedAt != null) {
        await _deltaRefreshOrFull(fromColdHydration: true);
        return;
      }
    }
    await _doFullLoadFromFirestore();
  }

  Future<void> _doFullLoadFromFirestore() async {
    AppLogger.info('Loading ingredient cache...');
    final stopwatch = Stopwatch()..start();
    try {
      final snapshot = await _collection.get();
      _cache.clear();
      _swedishNameIndex.clear();
      _englishNameIndex.clear();
      _aliasIndex.clear();
      _compoundNames.clear();
      _idsByKey.clear();
      _riskNames = null;
      Timestamp? maxTs;
      for (final doc in snapshot.docs) {
        final ingredient = IngredientData.fromFirestore(doc);
        if (ingredient.status != _deletedStatus) _addToCache(ingredient);
        final ts = _readUpdatedAt(doc.data());
        if (ts != null && (maxTs == null || ts.compareTo(maxTs) > 0)) {
          maxTs = ts;
        }
      }
      final reloaded = _cacheLoaded;
      if (snapshot.metadata.isFromCache) {
        // One document read by itself can be newer than the rest of the
        // device's cache, so its time says nothing about them: no baseline,
        // and the whole registry again as soon as there is a connection.
        _maxUpdatedAt = null;
        _cacheLoadedAt = _now().subtract(cacheTtl - _offlineRetry);
      } else {
        // BUT-1475: record the delta baseline for the next background refresh.
        _serverReads++;
        _maxUpdatedAt = maxTs;
        _raiseReadAt(maxTs?.toDate());
        _cacheLoadedAt = _now();
        unawaited(_persistToDisk());
        if (reloaded) _notifyCacheInvalidated();
      }
      stopwatch.stop();
      AppLogger.info(
        'Ingredient cache loaded: ${_cache.length} ingredients in ${stopwatch.elapsedMilliseconds}ms',
      );
    } catch (e, stack) {
      // BUT-1331: degrade to an empty/stale cache instead of rethrowing.
      // The global ingredients collection can be absent from Firestore's
      // persistence cache on a cold offline start, where `.get()` throws
      // `unavailable`. Rethrowing crashed every caller (cooking-mode
      // substitution, tagging, import, auto-categorize). `_cacheLoadedAt`
      // stays null here (it is set only after a successful fetch), so a later
      // online call retries; any existing stale cache is preserved because
      // `_cache.clear()` runs only after `.get()` succeeds. Lookups degrade to
      // empty results rather than throwing.
      AppLogger.error('Failed to load ingredient cache: $e', stack);
    }
  }

  /// Returns the delta baseline only after the whole cache is validated.
  /// A missing or unreadable cache requires a full server read.
  Future<Timestamp?> _hydrateFromDisk() async {
    try {
      final raw = await _readDiskCacheRaw();
      if (raw == null || raw.isEmpty) return null;
      final decoded = await compute(_decodeIngredientDiskCache, raw);
      if (decoded == null) return null;

      final baseline = Timestamp(
        decoded.maxUpdatedAtSeconds,
        decoded.maxUpdatedAtNanoseconds,
      );
      final readAt = decoded.readAtMs;
      final lastRead = readAt == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(readAt, isUtc: true);
      // Parse every item into a local list BEFORE mutating _cache so a corrupt
      // entry never leaves the repository half-hydrated on offline fallback.
      final parsed = <IngredientData>[];
      for (final map in decoded.items) {
        final ingredient = IngredientData.fromMap(map);
        if (ingredient.status != _deletedStatus) {
          parsed.add(ingredient);
        }
      }

      _cache.clear();
      _swedishNameIndex.clear();
      _englishNameIndex.clear();
      _aliasIndex.clear();
      _compoundNames.clear();
      _idsByKey.clear();
      _riskNames = null;
      for (final ingredient in parsed) {
        _addToCache(ingredient);
      }
      _raiseReadAt(lastRead);
      AppLogger.info(
        'Ingredient cache hydrated from disk: ${_cache.length} ingredients',
      );
      return baseline;
    } catch (e) {
      AppLogger.warning(
        'Ingredient disk cache unavailable or corrupt; falling back to Firestore: $e',
      );
      return null;
    }
  }

  Future<void> _persistToDisk() async {
    final maxTs = _maxUpdatedAt;
    if (maxTs == null || _cache.isEmpty) return;
    final epoch = _diskEpoch;
    try {
      final items = _cache.values.map(_ingredientToDiskJson).toList();
      final payload = _IngredientDiskPayload(
        maxUpdatedAtSeconds: maxTs.seconds,
        maxUpdatedAtNanoseconds: maxTs.nanoseconds,
        readAtMs: _readAt?.toUtc().millisecondsSinceEpoch,
        items: items,
      );
      final encoded = await compute(_encodeIngredientDiskCache, payload);
      // Skip writing if clearCache() ran while encoding in the isolate.
      if (epoch != _diskEpoch) return;
      await _writeDiskCacheRaw(encoded);
    } catch (e) {
      AppLogger.warning('Failed to persist ingredient disk cache: $e');
    }
  }

  Future<String?> _readDiskCacheRaw() async {
    final injected = _readDiskCache;
    if (injected != null) return injected();
    if (kIsWeb) return null;
    final dir = await getApplicationSupportDirectory();
    final file = File('${dir.path}/$_diskCacheFileName');
    if (!await file.exists()) return null;
    return file.readAsString();
  }

  Future<void> _writeDiskCacheRaw(String json) async {
    final injected = _writeDiskCache;
    if (injected != null) {
      await injected(json);
      return;
    }
    if (kIsWeb) return;
    final dir = await getApplicationSupportDirectory();
    final target = File('${dir.path}/$_diskCacheFileName');
    final tmp = File('${dir.path}/$_diskCacheFileName.tmp');
    await tmp.writeAsString(json, flush: true);
    await tmp.rename(target.path);
  }

  Future<void> _clearDiskCache() async {
    try {
      final injected = _deleteDiskCache;
      if (injected != null) {
        await injected();
        return;
      }
      if (kIsWeb) return;
      final dir = await getApplicationSupportDirectory();
      final file = File('${dir.path}/$_diskCacheFileName');
      if (await file.exists()) await file.delete();
    } catch (e) {
      AppLogger.warning('Failed to delete ingredient disk cache: $e');
    }
  }

  /// BUT-1498: Writes a normalized key→ingredientId mapping into [index],
  /// logging when it silently overrides a DIFFERENT ingredient. A name/alias
  /// shared by two ingredient docs resolves to whichever the cache-load loop
  /// reached last — i.e. Firestore doc-ID order — which is invisible and can
  /// swing an allergen lookup to the wrong ingredient. Surface it so the
  /// duplicate gets deduplicated in the Sheet; the last-writer-wins behaviour
  /// itself is unchanged. Same-id re-indexing (an alias equal to the doc's own
  /// name, etc.) is not a collision and is not logged.
  void _indexIngredientKey(
    Map<String, String> index,
    String key,
    IngredientData ingredient,
    String indexName,
  ) {
    final existingId = index[key];
    if (existingId != null && existingId != ingredient.id) {
      AppLogger.warning(
        'Ingredient $indexName collision on "$key": doc "${ingredient.id}" '
            'overrides "$existingId" (doc-ID order decides the winner; '
            'deduplicate the name/alias in the ingredient Sheet)',
        'FirebaseIngredientRepository',
      );
    }
    index[key] = ingredient.id;
    _idsByKey.putIfAbsent(key, () => {}).add(ingredient.id);
    _riskNames = null;
  }

  /// Registry aliases and search terms that name no food on their own: read
  /// as one, "unsweetened almond milk" was evaporated milk, "styckfrysta" a
  /// falafel and "bollar" a chicken thigh ("lår") (BUT-2608).
  static const _noNames = {
    'unsweetened', 'mix', 'färdig', 'fardig', 'klyftor', 'lar', //
    'glutenfri', 'glutenfritt', 'glutenfria', 'kind', //
    'alternative', 'substitute', 'beverage', 'alternativ', 'ersättning',
  };

  static bool _describesOnly(String alias) {
    final lower = alias.toLowerCase().trim();
    return _noNames.contains(lower) ||
        IngredientAlternatives.describesOnly(lower);
  }

  /// Adds an ingredient to all cache indexes.
  void _addToCache(IngredientData ingredient) {
    _cache[ingredient.id] = ingredient;

    // Index Swedish name
    final swedishNorm = _normalize(ingredient.swedish);
    if (swedishNorm.isNotEmpty) {
      _indexIngredientKey(_swedishNameIndex, swedishNorm, ingredient, 'name');
    }

    // Index English name
    final englishNorm = _normalize(ingredient.english);
    if (englishNorm.isNotEmpty) {
      _indexIngredientKey(
        _englishNameIndex,
        englishNorm,
        ingredient,
        'English name',
      );
    }

    // Index Swedish aliases
    for (final alias in ingredient.aliasesSv) {
      final aliasNorm = _normalize(alias);
      if (aliasNorm.isNotEmpty && !_describesOnly(alias)) {
        _indexIngredientKey(_aliasIndex, aliasNorm, ingredient, 'alias');
      }
    }

    // Index English aliases
    for (final alias in ingredient.aliasesEn) {
      final aliasNorm = _normalize(alias);
      if (aliasNorm.isNotEmpty && !_describesOnly(alias)) {
        _indexIngredientKey(_aliasIndex, aliasNorm, ingredient, 'alias');
      }
    }

    // Index search terms
    for (final term in ingredient.searchTerms) {
      final termNorm = _normalize(term);
      if (termNorm.isNotEmpty && !_describesOnly(term)) {
        _indexIngredientKey(_aliasIndex, termNorm, ingredient, 'search term');
      }
    }

    // Index learned aliases (from user corrections, Cloud Function-managed)
    for (final alias in ingredient.learnedAliasesSv) {
      final aliasNorm = _normalize(alias);
      if (aliasNorm.isNotEmpty) {
        _indexIngredientKey(
          _aliasIndex,
          aliasNorm,
          ingredient,
          'learned alias',
        );
      }
    }

    // Index compound names
    if (ingredient.isCompoundName) {
      _compoundNames.add(ingredient.swedish.toLowerCase());
      for (final alias in ingredient.aliasesSv) {
        _compoundNames.add(alias.toLowerCase());
      }
    }
  }

  /// Normalizes text for lookup (lowercase, trimmed, diacritics simplified).
  String _normalize(String text) {
    return text
        .toLowerCase()
        .trim()
        .replaceAll('å', 'a')
        .replaceAll('ä', 'a')
        .replaceAll('ö', 'o')
        .replaceAll('é', 'e')
        .replaceAll('è', 'e')
        .replaceAll('ê', 'e')
        .replaceAll('ü', 'u')
        .replaceAll('ñ', 'n');
  }

  @override
  Future<IngredientData?> getById(String id) async {
    await _ensureCacheLoaded();
    return _cache[id];
  }

  @override
  Future<IngredientData?> getByIdFromServer(String id) async {
    final doc = await _collection
        .doc(id)
        .get(
          const GetOptions(source: Source.server),
        );
    return doc.exists ? IngredientData.fromFirestore(doc) : null;
  }

  @override
  Future<IngredientData?> findByName(
    String name, {
    String language = 'sv',
  }) async {
    await _ensureCacheLoaded();

    final normalized = _normalize(name);
    if (normalized.isEmpty) return null;

    // Try exact match in primary index
    String? ingredientId;
    if (language == 'sv') {
      ingredientId = _swedishNameIndex[normalized];
    } else {
      ingredientId = _englishNameIndex[normalized];
    }

    if (ingredientId != null) {
      return _cache[ingredientId];
    }

    // Try the other language
    ingredientId = language == 'sv'
        ? _englishNameIndex[normalized]
        : _swedishNameIndex[normalized];

    if (ingredientId != null) {
      return _cache[ingredientId];
    }

    // Try aliases
    ingredientId = _aliasIndex[normalized];
    if (ingredientId != null) {
      return _cache[ingredientId];
    }

    // "unsweetened almond milk" is the registry's "almond milk", before the
    // fuzzy match settles for a longer name that only shares its last word.
    for (final ending in CompoundHead.endings(normalized)) {
      final id =
          _swedishNameIndex[ending.name] ??
          _englishNameIndex[ending.name] ??
          _aliasIndex[ending.name];
      if (id == null) continue;
      if (_earlierFoodAddsTo(normalized, ending.start, id)) return null;
      return _cache[id];
    }

    // Try fuzzy matching for compound ingredients
    return _fuzzyMatch(normalized);
  }

  /// Properties a first part can add without changing any allergen or diet
  /// verdict.
  static const _verdictNeutral = {
    'plant-based',
    'vegan-friendly',
    'needs-cooking',
    'doesnt-freeze-well',
    'processed',
  };

  /// Whether a food named before the head carries something the head does
  /// not ("valnöts" in "valnötsrågbröd", "jordnöts" in "jordnötsglaserad
  /// kyckling"): the head alone would then read FREE of what the row holds,
  /// so the row is left unmatched instead (BUT-2573).
  bool _earlierFoodAddsTo(String input, int headStart, String headId) {
    if (headStart <= 0) return false;
    final head = _cache[headId]?.properties ?? const <String>{};
    for (final form in CompoundHead.leadingFoodForms(input, headStart)) {
      // "egg-free pasta" has no egg to add.
      if (input.contains(RegExp('${RegExp.escape(form)}[- ]free'))) continue;
      final id =
          _swedishNameIndex[form] ??
          _englishNameIndex[form] ??
          _aliasIndex[form] ??
          // "hazelnut milk": the registry holds the English plural.
          _englishNameIndex['${form}s'];
      if (id == null || id == headId) continue;
      final extra = _cache[id]?.properties
          .difference(head)
          .difference(_verdictNeutral);
      if (extra != null && extra.isNotEmpty) return true;
    }
    return false;
  }

  /// Whether [key] ends a word that is itself another registry name: "sake" in
  /// "grönsaker" (BUT-2692).
  bool _isInsideAFood(String key, String input, String id) {
    final word = CompoundHead.wordAround(key, input);
    final own = _swedishNameIndex[word] ?? _aliasIndex[word];
    return own != null && own != id;
  }

  bool _stemAddsToHead(String key, String input, String headId) =>
      _earlierFoodAddsTo(
        input,
        CompoundHead.headStart(key, input),
        headId,
      );

  /// M1/H1: Attempts fuzzy matching for compound ingredient names using scoring.
  ///
  /// Returns the best match based on a scoring algorithm:
  /// - Exact match: highest priority (return immediately)
  /// - Prefix match: high priority (0.9 - length penalty)
  /// - Suffix match: medium-high priority (0.8 - length penalty)
  /// - Substring match: medium priority (0.5 or 0.4), requires min 3 chars
  ///
  /// A partial match counts only where `CompoundHead` finds the registry name
  /// as the head of the word, and not when the word's first part is a food
  /// that carries more than that head.
  ///
  /// H1: Requires minimum 3 characters for substring matching to prevent
  /// false positives like "ris" matching "rädisor".
  IngredientData? _fuzzyMatch(String normalized) {
    // "glutenfri", cut out of "glutenfri mjölk", and describing words like
    // "mer" or "extra" would match unrelated entries (e.g. "loup de mer").
    if (_describesOnly(normalized) ||
        DescribingWords.all.contains(normalized)) {
      return null;
    }

    // Try removing common prefixes/suffixes first
    final variations = _generateVariations(normalized);

    for (final variation in variations) {
      final id =
          _swedishNameIndex[variation] ??
          _englishNameIndex[variation] ??
          _aliasIndex[variation];
      if (id != null) {
        return _cache[id];
      }
    }

    // M1: Use scored matching instead of returning first partial match
    final candidates = <MapEntry<String, double>>[];

    for (final entry in _swedishNameIndex.entries) {
      double score = 0;
      final indexKey = entry.key;

      // Exact match (highest priority) - return immediately
      if (indexKey == normalized) {
        return _cache[entry.value];
      }

      // Prefix match (high priority): "oliv" matches "oliver"
      if (indexKey.startsWith(normalized)) {
        if (!CompoundHead.inputNamesKeyHead(normalized, indexKey)) continue;
        // Score decreases slightly with length difference
        score = 0.9 - (indexKey.length - normalized.length) * 0.01;
      }
      // Reverse prefix: "vindruvor gröna" matches "vindruvor"
      else if (normalized.startsWith(indexKey)) {
        if (!CompoundHead.keyIsHeadOfInput(indexKey, normalized)) continue;
        score = 0.8 - (normalized.length - indexKey.length) * 0.01;
      }
      // Substring match: input contains ingredient name
      // H1: Require minimum 3 characters to avoid false positives
      else if (indexKey.length >= 3 && normalized.contains(indexKey)) {
        if (!CompoundHead.keyIsHeadOfInput(indexKey, normalized)) continue;
        if (_isInsideAFood(indexKey, normalized, entry.value)) continue;
        if (_stemAddsToHead(indexKey, normalized, entry.value)) continue;
        // Longer ingredient names get higher scores when found as substring
        score = 0.4 + (indexKey.length * 0.01).clamp(0.0, 0.1);
      }
      // Reverse substring: ingredient contains input
      // H1: Require minimum 3 characters to avoid false positives
      else if (normalized.length >= 3 && indexKey.contains(normalized)) {
        if (!CompoundHead.inputNamesKeyHead(normalized, indexKey)) continue;
        score = 0.5;
      }

      if (score > 0) {
        candidates.add(MapEntry(entry.value, score));
      }
    }

    // Also check alias index for partial matches
    for (final entry in _aliasIndex.entries) {
      double score = 0;
      final indexKey = entry.key;

      if (indexKey.startsWith(normalized)) {
        if (!CompoundHead.inputNamesKeyHead(normalized, indexKey)) continue;
        score = 0.85 - (indexKey.length - normalized.length) * 0.01;
      } else if (normalized.startsWith(indexKey)) {
        if (!CompoundHead.keyIsHeadOfInput(indexKey, normalized)) continue;
        score = 0.75 - (normalized.length - indexKey.length) * 0.01;
      } else if (indexKey.length >= 3 && normalized.contains(indexKey)) {
        // H1: Require minimum 3 characters
        if (!CompoundHead.keyIsHeadOfInput(indexKey, normalized)) continue;
        if (_isInsideAFood(indexKey, normalized, entry.value)) continue;
        if (_stemAddsToHead(indexKey, normalized, entry.value)) continue;
        score = 0.35 + (indexKey.length * 0.01).clamp(0.0, 0.1);
      } else if (normalized.length >= 3 && indexKey.contains(normalized)) {
        // H1: Require minimum 3 characters
        if (!CompoundHead.inputNamesKeyHead(normalized, indexKey)) continue;
        score = 0.45;
      }

      if (score > 0) {
        candidates.add(MapEntry(entry.value, score));
      }
    }

    if (candidates.isEmpty) {
      // Words before the food describe it ("nymald svartpepp"), so the last
      // word is tried on its own before giving up.
      final lastWord = CompoundHead.lastWord(normalized);
      if (lastWord == null ||
          _describesOnly(lastWord) ||
          DescribingWords.all.contains(lastWord)) {
        return null;
      }
      // Its own entry first: "melted butter" is butter, not cookie butter.
      final own =
          _swedishNameIndex[lastWord] ??
          _englishNameIndex[lastWord] ??
          _aliasIndex[lastWord];
      final found = own != null ? _cache[own] : _fuzzyMatch(lastWord);
      if (found == null) return null;
      final start = normalized.lastIndexOf(lastWord);
      return _earlierFoodAddsTo(normalized, start, found.id) ? null : found;
    }

    // Sort by score descending and return best match
    candidates.sort((a, b) => b.value.compareTo(a.value));
    return _cache[candidates.first.key];
  }

  /// Generates variations of a name for fuzzy matching.
  List<String> _generateVariations(String normalized) {
    final variations = <String>[];

    // Remove common Swedish suffixes
    if (normalized.endsWith('n')) {
      variations.add(normalized.substring(0, normalized.length - 1));
    }
    if (normalized.endsWith('en')) {
      variations.add(normalized.substring(0, normalized.length - 2));
    }
    if (normalized.endsWith('ar')) {
      variations.add(normalized.substring(0, normalized.length - 2));
    }
    if (normalized.endsWith('or')) {
      variations.add(normalized.substring(0, normalized.length - 2));
    }
    if (normalized.endsWith('er')) {
      variations.add(normalized.substring(0, normalized.length - 2));
    }

    // Remove common prefixes
    if (normalized.startsWith('farsk ')) {
      variations.add(normalized.substring(6));
    }
    if (normalized.startsWith('torkad ')) {
      variations.add(normalized.substring(7));
    }
    if (normalized.startsWith('rokt ')) {
      variations.add(normalized.substring(5));
    }

    return variations;
  }

  @override
  Future<List<IngredientData>> findByAlias(String alias) async {
    await _ensureCacheLoaded();

    final normalized = _normalize(alias);
    if (normalized.isEmpty) return [];

    final ingredientId = _aliasIndex[normalized];
    if (ingredientId != null) {
      final ingredient = _cache[ingredientId];
      if (ingredient != null) {
        return [ingredient];
      }
    }

    return [];
  }

  @override
  Future<Set<String>> idsForKey(String name) async {
    await _ensureCacheLoaded();
    return {...?_idsByKey[_normalize(name)]};
  }

  @override
  Future<Set<String>> idsNear(String name) async {
    await _ensureCacheLoaded();
    final word = _normalize(name).replaceAll(' ', '');
    final byLength = _riskNames ??= _buildRiskNames();
    return {
      for (var length = word.length - 1; length <= word.length + 1; length++)
        for (final MapEntry(key: known, value: ids)
            in (byLength[length] ?? const <String, Set<String>>{}).entries)
          if (known == word || isOneSlip(word, known)) ...ids,
    };
  }

  Map<int, Map<String, Set<String>>> _buildRiskNames() {
    final byLength = <int, Map<String, Set<String>>>{};
    for (final MapEntry(:key, value: ids) in _idsByKey.entries) {
      final risky = ids.where(
        (id) =>
            _cache[id]?.properties.any(
              (p) =>
                  p == 'animal-product' ||
                  kAllergenRelevantProperties.contains(p),
            ) ??
            false,
      );
      if (risky.isEmpty) continue;
      final name = key.replaceAll(' ', '');
      byLength
          .putIfAbsent(name.length, () => {})
          .putIfAbsent(name, () => {})
          .addAll(risky);
    }
    return byLength;
  }

  @override
  Future<List<IngredientData>> getByGroup(String groupPath) async {
    await _ensureCacheLoaded();

    return _cache.values.where((i) => i.isInGroup(groupPath)).toList();
  }

  @override
  Future<List<IngredientData>> getByProperty(String property) async {
    await _ensureCacheLoaded();

    return _cache.values.where((i) => i.hasProperty(property)).toList();
  }

  @override
  Future<List<IngredientData>> searchIngredients(
    String query, {
    int limit = 20,
  }) async {
    await _ensureCacheLoaded();

    final normalized = _normalize(query);
    if (normalized.isEmpty) return [];

    final results = <IngredientData>[];
    final scores = <String, int>{};

    for (final ingredient in _cache.values) {
      int score = 0;

      // The word the user typed comes first, whatever another entry's
      // aliases add up to.
      if (_normalize(ingredient.swedish) == normalized) {
        score += 1000;
      } else if (_normalize(ingredient.swedish).startsWith(normalized)) {
        score += 50;
      } else if (_normalize(ingredient.swedish).contains(normalized)) {
        score += 25;
      }

      // Exact match in English name
      if (_normalize(ingredient.english) == normalized) {
        score += 80;
      } else if (_normalize(ingredient.english).startsWith(normalized)) {
        score += 40;
      } else if (_normalize(ingredient.english).contains(normalized)) {
        score += 20;
      }

      // The best alias counts once: summed, an entry with many aliases
      // outranked the exact word ("kycklingbuljong" above "kyckling").
      var aliasScore = 0;
      for (final alias in [...ingredient.aliasesSv, ...ingredient.aliasesEn]) {
        final aliasNorm = _normalize(alias);
        final s = aliasNorm == normalized
            ? 60
            : aliasNorm.startsWith(normalized)
            ? 30
            : aliasNorm.contains(normalized)
            ? 15
            : 0;
        if (s > aliasScore) aliasScore = s;
      }
      score += aliasScore;

      if (score > 0) {
        results.add(ingredient);
        scores[ingredient.id] = score;
      }
    }

    // Sort by score descending
    results.sort((a, b) => (scores[b.id] ?? 0).compareTo(scores[a.id] ?? 0));

    return results.take(limit).toList();
  }

  @override
  Stream<List<IngredientData>> watchAll() async* {
    // ingredients collection — it streamed ~2230 docs on every reconnect.
    // Instead, emit the cached snapshot once. The TTL-driven background
    // refresh in _ensureCacheLoaded keeps the cache fresh across calls.
    await _ensureCacheLoaded();
    yield _cache.values.toList();
  }

  @override
  Future<List<IngredientData>> getAll() async {
    await _ensureCacheLoaded();
    return _cache.values.toList();
  }

  @override
  Future<bool> exists(String id) async {
    await _ensureCacheLoaded();
    return _cache.containsKey(id);
  }

  @override
  Future<int> count() async {
    await _ensureCacheLoaded();
    return _cache.length;
  }

  /// Clears the cache (for testing or forced refresh).
  void clearCache() {
    _cache.clear();
    _swedishNameIndex.clear();
    _englishNameIndex.clear();
    _aliasIndex.clear();
    _compoundNames.clear();
    _idsByKey.clear();
    _riskNames = null;
    _cacheLoadedAt = null;
    _maxUpdatedAt = null;
    _readAt = null;
    _diskEpoch++;
    unawaited(_clearDiskCache());
  }

  /// Disposes resources.
  void dispose() {
    _onCacheInvalidatedListeners.clear();
  }
}

class _IngredientDiskPayload {
  final int maxUpdatedAtSeconds;
  final int maxUpdatedAtNanoseconds;
  final int? readAtMs;
  final List<Map<String, dynamic>> items;

  const _IngredientDiskPayload({
    required this.maxUpdatedAtSeconds,
    required this.maxUpdatedAtNanoseconds,
    required this.readAtMs,
    required this.items,
  });
}

Map<String, dynamic> _ingredientToDiskJson(IngredientData i) => {
  'id': i.id,
  'swedish': i.swedish,
  'english': i.english,
  'group': i.group,
  'properties': i.properties.toList(),
  'aliasesSv': i.aliasesSv,
  'aliasesEn': i.aliasesEn,
  'searchTerms': i.searchTerms,
  'status': i.status,
  if (i.createdAt != null) 'createdAt': i.createdAt!.toUtc().toIso8601String(),
  if (i.updatedAt != null) 'updatedAt': i.updatedAt!.toUtc().toIso8601String(),
  if (i.seasonAvailability.isNotEmpty)
    'seasonAvailability': i.seasonAvailability,
  if (i.priceCategory != null) 'priceCategory': i.priceCategory,
  if (i.carbonFootprintCategory != null)
    'carbonFootprintCategory': i.carbonFootprintCategory,
  if (i.notesSv != null) 'notesSv': i.notesSv,
  if (i.notesEn != null) 'notesEn': i.notesEn,
  if (i.typicalStorage != null) 'typicalStorage': i.typicalStorage,
  if (i.typicalUnit != null) 'typicalUnit': i.typicalUnit,
  if (i.avgPriceSek != null) 'avgPriceSek': i.avgPriceSek,
  'isCompoundName': i.isCompoundName,
  if (i.learnedAliasesSv.isNotEmpty) 'learnedAliasesSv': i.learnedAliasesSv,
};

String _encodeIngredientDiskCache(_IngredientDiskPayload payload) =>
    jsonEncode({
      'version': FirebaseIngredientRepository._diskCacheSchemaVersion,
      'maxUpdatedAtSeconds': payload.maxUpdatedAtSeconds,
      'maxUpdatedAtNanoseconds': payload.maxUpdatedAtNanoseconds,
      if (payload.readAtMs != null) 'readAtMs': payload.readAtMs,
      'items': payload.items,
    });

_IngredientDiskPayload? _decodeIngredientDiskCache(String raw) {
  final decoded = jsonDecode(raw);
  if (decoded is! Map<String, dynamic>) return null;
  if (decoded['version'] !=
      FirebaseIngredientRepository._diskCacheSchemaVersion) {
    return null;
  }
  final seconds = decoded['maxUpdatedAtSeconds'];
  final nanos = decoded['maxUpdatedAtNanoseconds'];
  final itemsRaw = decoded['items'];
  if (seconds is! int || nanos is! int || itemsRaw is! List) return null;
  final items = <Map<String, dynamic>>[];
  for (final entry in itemsRaw) {
    if (entry is Map<String, dynamic>) {
      items.add(entry);
    } else {
      // Skipping a corrupt item while trusting the high-water mark could
      // hide an allergen until the ingredient is edited again.
      return null;
    }
  }
  if (items.isEmpty) return null;
  final readAtMs = decoded['readAtMs'];
  return _IngredientDiskPayload(
    maxUpdatedAtSeconds: seconds,
    maxUpdatedAtNanoseconds: nanos,
    readAtMs: readAtMs is int ? readAtMs : null,
    items: items,
  );
}
