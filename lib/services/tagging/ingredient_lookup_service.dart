import 'package:butlery/constants/grocery_brands.dart';
import 'package:butlery/core/base/base_service.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/tagging/ingredient_allergen_impact.dart';
import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/models/tagging/ingredient_line.dart';
import 'package:butlery/models/tagging/ingredient_lookup_result.dart';
import 'package:butlery/repositories/interfaces/ingredient_freshness.dart';
import 'package:butlery/repositories/interfaces/ingredient_repository.dart';
import 'package:butlery/services/parsing/ingredient_registry_service.dart';
import 'package:butlery/services/tagging/certified_lookup.dart';
import 'package:butlery/services/tagging/config/compound_suffixes.dart';
import 'package:butlery/services/tagging/config/dietary_config.dart';
import 'package:butlery/services/tagging/ingredient_line_parts.dart';
import 'package:butlery/services/tagging/rival_name.dart';
import 'package:butlery/services/tagging/unshown_food.dart';
import 'package:butlery/utils/text/compound_splitter.dart';
import 'package:butlery/utils/text/lone_description.dart';
import 'package:butlery/utils/text/swedish_character_normalizer.dart';

/// Service for looking up ingredients from the database.
///
/// Searches both the global ingredient database and user-defined ingredients.
/// Returns coverage statistics and unknown ingredients list.
/// M3: Includes LRU cache to avoid repeated lookups in batch operations.
///
/// CRIT-3: Concurrency model - This service is designed for single-isolate use.
/// Cache operations are synchronous and atomic within Dart's event loop.
/// Do NOT use across isolates without additional synchronization.
class IngredientLookupService extends BaseService {
  final IngredientRepository _ingredientRepository;
  final UserIngredientRepository _userIngredientRepository;

  /// M3/CRIT-4: LRU cache for ingredient lookups (max 500 entries).
  /// Key format: "g\x00cleanedName" (global) or "u\x00userId\x00cleanedName" (user).
  /// Uses null character separator to prevent key collision attacks.
  /// Null values are cached to avoid repeated failed lookups.
  static const int _cacheMaxSize = 500;

  // HIGH-11: Compound suffix lists moved to CompoundSuffixes shared config

  /// CRIT-3: Cache version incremented on clear to detect stale operations.
  int _cacheVersion = 0;
  final Map<String, IngredientData?> _lookupCache = {};

  IngredientLookupService({
    required IngredientRepository ingredientRepository,
    required UserIngredientRepository userIngredientRepository,
    IngredientRegistryService? Function()? registry,
  }) : _ingredientRepository = ingredientRepository,
       _userIngredientRepository = userIngredientRepository,
       _registry = registry ?? (() => null);

  // A closure because the registry is registered after this service.
  final IngredientRegistryService? Function() _registry;

  @override
  String get serviceName => 'IngredientLookupService';

  /// Null when the registry does not say how new it is.
  IngredientFreshness? get freshness => switch (_ingredientRepository) {
    final IngredientFreshness registry => registry,
    _ => null,
  };

  @override
  Future<void> onInitialize() async {
    freshness?.addCacheInvalidationListener(clearLookupCache);
  }

  @override
  Future<void> onDispose() async {
    freshness?.removeCacheInvalidationListener(clearLookupCache);
  }

  /// M3: Clears the ingredient lookup cache.
  /// CRIT-3: Increments cache version to invalidate any in-flight lookups.
  void clearLookupCache() {
    _cacheVersion++; // CRIT-3: Invalidate in-flight lookups
    _lookupCache.clear();
    AppLogger.debug(
      'M3: Ingredient lookup cache cleared (version=$_cacheVersion)',
    );
  }

  /// M3: Current cache size for debugging.
  /// MED-3: This is a snapshot value; may change during concurrent operations.
  /// For Dart, this is acceptable since Map.length is atomic and this is
  /// only used for debugging/monitoring, not cache logic.
  int get cacheSize => _lookupCache.length;

  /// Looks up ingredients from a list of normalized names.
  ///
  /// Returns matched ingredients with their properties and any unknowns.
  Future<IngredientLookupResult> lookupIngredients(
    List<String> normalizedNames, {
    String? userId,
  }) async {
    final reads = <IngredientLineRead>[
      for (final name in normalizedNames)
        (raw: name, names: [(parsed: name, normalized: name)], choice: null),
    ];
    final found = await _lookupNames(normalizedNames, userId: userId);
    return certifiedLookup(
      found,
      reads,
      _registry()?.allIngredients,
      owners: await _ownersOf(reads),
      unshown: await _unshownOn(reads, found),
    );
  }

  /// The food each row of [reads] names that nothing in [found] holds, by the
  /// row; see [UnshownFood].
  Future<Map<String, String>> _unshownOn(
    List<IngredientLineRead> reads,
    IngredientLookupResult found,
  ) async {
    final byName = {for (final line in found.lines) line.names.single: line};
    Future<List<IngredientData>> foodsOf(Set<String> ids) async => [
      for (final id in ids) ?await _ingredientRepository.getById(id),
    ];
    final unshown = <String, String>{};
    for (final read in reads) {
      final hits = [
        for (final part in read.names) ...?byName[part.normalized]?.ingredients,
      ];
      if (hits.isEmpty) continue;
      final word = await UnshownFood.on(
        line: read.raw,
        hits: hits,
        named: (name) async =>
            foodsOf(await _ingredientRepository.idsForKey(name)),
        near: (name) async =>
            foodsOf(await _ingredientRepository.idsNear(name)),
      );
      if (word != null) unshown[read.raw] = word;
    }
    return unshown;
  }

  /// The registry foods each phrase of [reads] is a name of, from memory.
  Future<Map<String, List<IngredientData>>> _ownersOf(
    List<IngredientLineRead> reads,
  ) async {
    final owners = <String, List<IngredientData>>{};
    for (final phrase in {
      for (final read in reads)
        for (final part in read.names)
          ...RivalName.phrases(read.raw, part.parsed, part.normalized),
    }) {
      final ids = await _ingredientRepository.idsForKey(phrase);
      if (ids.isEmpty) continue;
      owners[phrase] = [
        for (final id in ids) ?await _ingredientRepository.getById(id),
      ];
    }
    return owners;
  }

  Future<IngredientLookupResult> _lookupNames(
    List<String> normalizedNames, {
    String? userId,
  }) async {
    if (normalizedNames.isEmpty) {
      return IngredientLookupResult.empty();
    }

    final matched = <IngredientData>[];
    final unmatched = <String>[];

    final results = await Future.wait(
      normalizedNames.map((name) => _findIngredient(name, userId: userId)),
    );
    for (var i = 0; i < normalizedNames.length; i++) {
      if (results[i] != null) {
        matched.add(results[i]!);
      } else {
        unmatched.add(normalizedNames[i]);
      }
    }

    // BUT-2234: an unmatched dish compound ("räksallad") still names the
    // ingredient it is made of. That row adds what it CONTAINS, but the dish
    // stays unmatched and coverage is counted without it, so the rest of the
    // dish (the mayonnaise in a bought räksallad) can never read as FREE.
    final dishRows = await Future.wait(
      unmatched.map((name) {
        final base = CompoundSplitter.dishIngredient(name, null);
        return base == null
            ? Future<IngredientData?>.value()
            : _findIngredient(base, userId: userId);
      }),
    );
    final dishRowFor = {
      for (var i = 0; i < unmatched.length; i++)
        if (dishRows[i] != null) unmatched[i]: dishRows[i]!,
    };
    final total = matched.length + unmatched.length;
    final result = IngredientLookupResult(
      matched: [...matched, ...dishRows.whereType<IngredientData>()],
      unmatched: unmatched,
      coverage: total == 0 ? 0.0 : matched.length / total,
      lines: [
        for (var i = 0; i < normalizedNames.length; i++)
          IngredientLine(
            names: [normalizedNames[i]],
            ingredients: [?results[i] ?? dishRowFor[normalizedNames[i]]],
            known: results[i] != null,
          ),
      ],
    );

    if (result.hasUnknowns) {
      AppLogger.debug(
        'Ingredient lookup: ${result.matchedCount}/${result.totalCount} matched, '
        'unknowns: ${result.unmatched.join(", ")}',
      );
    }

    return result;
  }

  /// Looks up a single ingredient by normalized name.
  ///
  /// Search order:
  /// 1. M3: Check cache first
  /// 2. User-defined ingredients (M2: checked first to allow override)
  /// 3. Global database by exact name
  /// 4. Global database by alias
  /// 5. Fuzzy match (compound words, common variations)
  /// 6. The same steps without a grocery brand ([GroceryBrands])
  ///
  /// CRIT-3: Captures cache version before async lookup to detect invalidation.
  Future<IngredientData?> _findIngredient(
    String normalizedName, {
    String? userId,
  }) async {
    if (normalizedName.isEmpty) return null;

    // Clean the name further
    final cleanName = cleanForLookup(normalizedName);

    // CRIT-13: Empty name after cleaning means no valid ingredient
    // This prevents cache key collisions for whitespace-only inputs
    if (cleanName.isEmpty) {
      AppLogger.debug(
        'CRIT-13: Ingredient name empty after cleaning: "$normalizedName"',
        'IngredientLookupService',
      );
      return null;
    }

    // CRIT-3/HIGH-3: Create cache key using null character separator
    // Null character (\x00) cannot appear in user input, preventing collisions
    final cacheKey = userId != null
        ? 'u\x00$userId\x00$cleanName'
        : 'g\x00$cleanName';

    // M3: Check cache first (null means "not found" was cached)
    if (_lookupCache.containsKey(cacheKey)) {
      // Move to end of insertion order for LRU (O(1) amortized)
      final value = _lookupCache.remove(cacheKey);
      _lookupCache[cacheKey] = value;
      return value;
    }

    // CRIT-3: Capture cache version before async operation
    final versionBeforeLookup = _cacheVersion;

    // Perform the actual lookup (async - may yield)
    final result = await _performLookup(cleanName, userId: userId);

    // CRIT-3: Only cache if version hasn't changed (cache wasn't cleared)
    if (_cacheVersion == versionBeforeLookup) {
      _cacheResult(cacheKey, result);
    } else {
      // MED-3: Log at INFO level for production visibility
      AppLogger.info(
        'Cache invalidated during lookup for "$cleanName" - result not cached (normal under high load)',
        'IngredientLookupService',
      );
    }

    return result;
  }

  /// M3: Performs the actual database lookup without caching.
  /// M2 fix: User-defined ingredients are checked FIRST to allow overrides.
  Future<IngredientData?> _performLookup(
    String cleanName, {
    String? userId,
  }) async {
    // 1. Try user-defined ingredients FIRST (allows override of global entries)
    // M2: This lets users customize properties for their own ingredients
    if (userId != null) {
      final userResult = await _userIngredientRepository.findByName(
        userId,
        cleanName,
      );
      if (userResult != null) return userResult;
    }

    // 2. Try global database by exact name
    var result = await _ingredientRepository.findByName(cleanName);
    if (result != null) return result;

    // 3. Try global database by alias
    final byAlias = await _ingredientRepository.findByAlias(cleanName);
    if (byAlias.isNotEmpty) return byAlias.first;

    // 4. Try variations (for compound words and common patterns)
    final variations = _generateLookupVariations(cleanName);
    for (final variation in variations) {
      result = await _ingredientRepository.findByName(variation);
      if (result != null && !_joinedByChance(cleanName, variation, result)) {
        return result;
      }

      final aliasResults = await _ingredientRepository.findByAlias(variation);
      if (aliasResults.isNotEmpty) return aliasResults.first;
    }

    // 5. Last, the same name without a brand ("arla mellanmjolk"). Only
    // after every form of the whole name, so a registry entry that carries
    // the brand ("felix mos") still wins.
    final unbranded = GroceryBrands.strip(cleanName);
    if (unbranded != null) {
      return _performLookup(unbranded, userId: userId);
    }

    return null;
  }

  /// Whether [variation] is [name] without its spaces and [found] is no name
  /// written that way. Joined, "chopped hazelnut milk" has lost where its
  /// words begin, so any match inside it ("milk") hides the food before it.
  static bool _joinedByChance(
    String name,
    String variation,
    IngredientData found,
  ) {
    if (!name.contains(' ') || variation != name.replaceAll(' ', '')) {
      return false;
    }
    return ![
      found.swedish,
      found.english,
      ...found.aliasesSv,
      ...found.aliasesEn,
      ...found.searchTerms,
      ...found.learnedAliasesSv,
    ].any((n) {
      final joined = cleanForLookup(n).replaceAll(' ', '');
      return joined.length > 3 &&
          (joined.startsWith(variation) || variation.startsWith(joined)) &&
          (joined.length - variation.length).abs() <= 3;
    });
  }

  /// M3/CRIT-4: Caches a lookup result with proper LRU eviction.
  ///
  /// CRIT-3: This method is synchronous and atomic within Dart's event loop.
  /// Uses LinkedHashMap insertion order for LRU tracking (no separate list).
  void _cacheResult(String key, IngredientData? result) {
    // Remove existing entry so re-insert moves it to end
    _lookupCache.remove(key);

    // Evict least-recently-used entries (first keys in insertion order)
    while (_lookupCache.length >= _cacheMaxSize) {
      _lookupCache.remove(_lookupCache.keys.first);
    }

    _lookupCache[key] = result;
  }

  /// Cleans a normalized name for database lookup.
  ///
  /// CRIT-14: Uses SwedishCharacterNormalizer for consistent handling of
  /// å→a, ä→a, ö→o. This ensures "köttfärs" matches "kottfars" in the database
  /// regardless of whether the input contains Swedish diacritics.
  static String cleanForLookup(String name) {
    // CRIT-14: Apply Swedish character normalization (includes toLowerCase)
    return SwedishCharacterNormalizer.normalize(name)
        .trim()
        // Remove common Swedish articles
        .replaceAll(RegExp(r'^(en|ett|den|det|de)\s+'), '')
        // Remove trailing quantities left over
        .replaceAll(RegExp(r'\s+\d+\s*$'), '')
        .trim();
  }

  /// Generates variations of a name for fuzzy matching.
  List<String> _generateLookupVariations(String name) {
    // BUT-1496: defensive trim — variations built by substring surgery below
    // must never carry stray whitespace into repository lookups.
    name = name.trim();
    final variations = <String>[];

    // M6: Add space-removed variation ("kyckling brost" → "kycklingbrost")
    final noSpaces = name.replaceAll(' ', '');
    if (noSpaces != name && noSpaces.length > 2) {
      variations.add(noSpaces);
    }

    // M6: Add space-inserted variations for compound words
    // HIGH-11: Use centralized compound suffixes list (ASCII-normalized)
    // MED-6: Guard requires at least 3 chars before suffix (2 base + 1 for meaningful word)
    // Example: "ost" (3 chars) with suffix "ost" (3 chars) → 3 > 3+2 = false (no variation)
    // Example: "smorgasost" (10 chars) with suffix "ost" (3 chars) → 10 > 3+2 = true (creates "smorgas ost")
    const minBaseLength = 2; // Minimum meaningful base word length
    for (final suffix in CompoundSuffixes.primarySuffixes) {
      if (name.endsWith(suffix) &&
          name.length > suffix.length + minBaseLength) {
        final base = name.substring(0, name.length - suffix.length);
        if (base.isNotEmpty) {
          variations.add('$base $suffix');
        }
      }
    }

    // BUT-1496: definite plurals ("tomaterna", "gurkorna", "lökarna") matched
    // NO rule below — none of or/ar/er/n/en/et fires on an '-a' ending, so a
    // whole word class generated zero variations. Strip the definite-plural
    // suffix back to the singular candidates.
    if (name.endsWith('orna')) {
      // "gurkorna" → "gurka" (-or plurals take -a singular); keep the bare
      // base as fallback for irregulars.
      variations.add('${name.substring(0, name.length - 4)}a');
      variations.add(name.substring(0, name.length - 4));
    }
    if (name.endsWith('erna')) {
      // "tomaterna" → "tomat"
      variations.add(name.substring(0, name.length - 4));
    }
    if (name.endsWith('arna')) {
      // Same defect class: "applarna" → "apple" (mirrors the 'ar' rule's
      // correct-form-first ordering), then bare base "appl" as fallback.
      variations.add('${name.substring(0, name.length - 4)}e');
      variations.add(name.substring(0, name.length - 4));
    }

    // Singular/plural variations
    if (name.endsWith('a')) {
      // The normalizer saves "ärtor" as "ärta", the registry "ärtor".
      variations.add('${name.substring(0, name.length - 1)}or');
    }
    if (name.endsWith('or')) {
      // Swedish plural: tomator → tomat
      variations.add(name.substring(0, name.length - 2));
    }
    if (name.endsWith('ar')) {
      // L3 fix: Swedish plural "äpplar" → "äpple" (with 'e') is the correct form.
      // Check the correct form first, then fallback to without 'e'.
      variations.add(
        '${name.substring(0, name.length - 2)}e',
      ); // "äpple" - correct
      variations.add(name.substring(0, name.length - 2)); // "äppl" - fallback
    }
    if (name.endsWith('er')) {
      // Swedish plural: morötter → morot
      variations.add(name.substring(0, name.length - 2));
    }
    if (name.endsWith('n')) {
      // Definite form: löken → lök
      variations.add(name.substring(0, name.length - 1));
    }
    if (name.endsWith('en')) {
      // Definite form: smöret → smör
      variations.add(name.substring(0, name.length - 2));
    }
    if (name.endsWith('et')) {
      // Definite neuter: smöret → smör
      variations.add(name.substring(0, name.length - 2));
    }

    // Remove common adjectives (ASCII-normalized to match cleanForLookup output)
    final adjectives = [
      'farsk',
      'farska',
      'torkad',
      'torkade',
      'hackad',
      'hackade',
      'riven',
      'rivna',
      'strimlad',
      'strimlade',
      'skivad',
      'skivade',
      'mald',
      'malda',
      'rokt',
      'rokte',
      'stekt',
      'stekta',
      'kokt',
      'kokta',
      'ra',
      'raa',
      'gron',
      'grona',
      'rod',
      'roda',
      'vit',
      'vita',
      'gul',
      'gula',
      'stor',
      'stora',
      'liten',
      'lilla',
      'sma',
      // English modifiers & redundant diet prefixes (FreeOfClaim still guards
      // foods that actually carry the allergen, e.g. "gluten-free pasta").
      'fresh',
      'dried',
      'chopped',
      'diced',
      'sliced',
      'minced',
      'grated',
      'shredded',
      'large',
      'small',
      'medium',
      'gluten-free',
      'gluten free',
      'glutenfri',
      'glutenfritt',
      'glutenfria',
    ];

    for (final adj in adjectives) {
      if (name.startsWith('$adj ')) {
        variations.add(name.substring(adj.length + 1));
      }
      if (name.endsWith(' $adj')) {
        variations.add(name.substring(0, name.length - adj.length - 1));
      }
    }

    // Split compound words (e.g., "vitlöksklyftor" → "vitlök", "mangosås" → "mango")
    // L4 fix: This also handles cases where IngredientNormalizer._extractBaseIngredient
    // didn't extract the base because it wasn't in KnownIngredients. By trying the
    // extracted base as a variation here, we can still match unknown compounds.
    // HIGH-11: Use centralized compound endings list
    if (name.length > 6) {
      for (final ending in CompoundSuffixes.extendedEndings) {
        if (name.endsWith(ending) && name.length > ending.length + 2) {
          variations.add(name.substring(0, name.length - ending.length));
        }
      }
    }

    // BUT-1496: trim every variation (substring surgery on names with unusual
    // internal spacing can leave edge whitespace) and drop degenerate stubs.
    return variations.map((v) => v.trim()).where((v) => v.length > 2).toList();
  }

  /// Looks up ingredients from raw ingredient strings.
  ///
  /// M2: Parses raw strings to extract ingredient names, then normalizes.
  /// Handles strings like "2 dl mjölk" → parses to "mjölk" → normalizes.
  /// H2: Deduplicates ingredients before lookup to avoid skewed coverage.
  ///
  /// [meanings] is what the household says its unknown lines are
  /// (`HouseholdMeaningService`); only recipe tagging passes it.
  Future<IngredientLookupResult> lookupFromRaw(
    List<String> rawIngredients, {
    String? userId,
    Map<String, IngredientData> meanings = const {},
  }) async {
    final enrichedKnown = _registry()?.allIngredients;
    // A split name no food is found under stays apart, so that the row keeps
    // what its words contain: "pasta skålor" is still pasta (BUT-2692).
    final joins = {
      for (final name in {
        for (final raw in rawIngredients)
          ...IngredientLineParts.splitNames(
            raw,
            additionalKnown: enrichedKnown,
          ),
      })
        if (await _findIngredient(name, userId: userId) != null) name,
    };
    final described = <String, String>{};
    final reads = <IngredientLineRead>[];
    for (final raw in rawIngredients) {
      IngredientLineRead read(String text) => readIngredientLine(
        text,
        additionalKnown: enrichedKnown,
        joins: joins,
      );
      final whole = read(raw);
      final lone = LoneDescription.of(raw);
      if (lone != null) {
        final food = (raw: raw, names: read(lone.food).names, choice: null);
        if (await _isMisreadAs(
          lone,
          whole,
          food,
          enrichedKnown,
          userId: userId,
        )) {
          described[raw] = food.names.first.normalized;
          reads.add(food);
          continue;
        }
      }
      reads.add(whole);
    }
    return _judged(
      reads,
      enrichedKnown,
      described: described,
      userId: userId,
      meanings: meanings,
    );
  }

  /// [reads] looked up and judged. A row in [described] is unknown, not free:
  /// only its warning is known to be wrong (BUT-2758).
  Future<IngredientLookupResult> _judged(
    List<IngredientLineRead> reads,
    Set<String>? enrichedKnown, {
    Map<String, String> described = const {},
    String? userId,
    Map<String, IngredientData> meanings = const {},
  }) async {
    // H2: Deduplicate before lookup, preserving order
    final names = {
      for (final read in reads)
        for (final part in read.names) part.normalized,
    };
    // One line per raw line, so a line's weight can be read beside it.
    final found = await _lookupNames(names.toList(), userId: userId);
    return certifiedLookup(
      found,
      reads,
      enrichedKnown,
      owners: await _ownersOf(reads),
      unshown: {...await _unshownOn(reads, found), ...described},
      meanings: meanings,
    );
  }

  /// What a match can hold that a user is warned for.
  static final _warnsFor = {
    ...kAllergenRelevantProperties,
    for (final diet in DietaryConfig.userVisible) ...diet.excludedProperties,
  };

  /// Whether [whole] warns for egg or milk only because its description was
  /// read as food, and warns for nothing else that [food], the row without the
  /// description, does not. Every name in [food] is the registry's own: "royal
  /// icing" is only read as an icing, so "royal icing (white)" still warns.
  Future<bool> _isMisreadAs(
    LoneRead lone,
    IngredientLineRead whole,
    IngredientLineRead food,
    Set<String>? enrichedKnown, {
    String? userId,
  }) async {
    for (final named in [
      ?lone.name,
      for (final part in food.names) part.normalized,
    ]) {
      final name = named
          .split(' ')
          .skipWhile(LoneDescription.isDescribing)
          .join(' ');
      if ((await _ingredientRepository.idsForKey(name)).isEmpty &&
          (!name.endsWith('s') ||
              (await _ingredientRepository.idsForKey(
                name.substring(0, name.length - 1),
              )).isEmpty)) {
        return false;
      }
    }
    final holdsByMistake = lone.kind.properties;
    final own = await _judged([food], enrichedKnown, userId: userId);
    final kept = {for (final hit in own.matched) ...hit.properties};
    if (own.matched.isEmpty || kept.any(holdsByMistake.contains)) return false;
    final today = await _judged([whole], enrichedKnown, userId: userId);
    var warns = false;
    for (final hit in today.matched) {
      final holds = hit.properties.any(holdsByMistake.contains);
      warns = warns || holds;
      final lost = hit.properties.intersection(_warnsFor).difference({
        ...kept,
        ...holdsByMistake,
        // Said of egg and milk themselves.
        if (holds) 'animal-product',
      });
      if (lost.isNotEmpty) return false;
    }
    return warns;
  }

  /// The ingredient names in one raw line; see [IngredientLineParts.of].
  static List<({String parsed, String normalized})> partsOf(
    String raw, {
    Set<String>? additionalKnown,
  }) => IngredientLineParts.of(raw, additionalKnown: additionalKnown);

  /// Searches for ingredients matching a query.
  ///
  /// Useful for autocomplete and ingredient selection.
  Future<List<IngredientData>> search(String query, {int limit = 20}) async {
    return _ingredientRepository.searchIngredients(query, limit: limit);
  }

  /// Gets an ingredient by ID.
  Future<IngredientData?> getById(String id) async {
    return _ingredientRepository.getById(id);
  }

  /// Gets all ingredients in a group.
  Future<List<IngredientData>> getByGroup(String groupPath) async {
    return _ingredientRepository.getByGroup(groupPath);
  }

  /// Gets all ingredients with a property.
  Future<List<IngredientData>> getByProperty(String property) async {
    return _ingredientRepository.getByProperty(property);
  }
}
