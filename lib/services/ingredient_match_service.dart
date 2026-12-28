import 'package:butlery/core/base/base_service.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/repositories/interfaces/ingredient_repository.dart';
import 'package:butlery/services/ingredients/free_from_marks.dart';
import 'package:butlery/services/ingredients/product_marks.dart';
import 'package:butlery/services/menu/shared_fresh_foods.dart';
import 'package:butlery/services/tagging/ingredient_lookup_service.dart';

/// Result of matching a recipe against a set of selected ingredients.
class IngredientMatchResult {
  final Recipe recipe;

  /// Fraction of the recipe's normalized ingredients present in the search set.
  final double matchPercent;

  /// How many of the recipe's ingredients were in the search set.
  final int matchedCount;

  /// Total normalized ingredients on this recipe.
  final int totalCount;

  /// Taxonomy IDs of ingredients the recipe needs but the user didn't select.
  final List<String> missingIngredientIds;

  const IngredientMatchResult({
    required this.recipe,
    required this.matchPercent,
    required this.matchedCount,
    required this.totalCount,
    required this.missingIngredientIds,
  });
}

/// Scores recipes by ingredient overlap with a user-supplied ingredient set.
///
/// Extracted from PantryService.getMatchingRecipes to allow ad-hoc ingredient
/// search without requiring pantry items. PantryService delegates here.
class IngredientMatchService extends BaseService {
  final IngredientLookupService _lookupService;
  final IngredientRepository _ingredientRepository;

  /// Session cache: recipe ID and rows → registry ingredient IDs.
  final Map<String, Set<String>> _normalizationCache = {};

  /// Session cache: recipe ID and rows → [freshFoodsOf].
  final Map<String, Map<String, String>> _freshFoodsCache = {};

  /// The match keys that are text, not registry ids ([_keyOf]).
  final Set<String> _textKeys = {};

  /// Those of [_textKeys] some row writes with a small letter: "mjöl (g)".
  final Set<String> _smallLetterKeys = {};

  IngredientMatchService({
    required IngredientLookupService lookupService,
    required IngredientRepository ingredientRepository,
  }) : _lookupService = lookupService,
       _ingredientRepository = ingredientRepository;

  @override
  String get serviceName => 'IngredientMatchService';

  /// Scores [recipes] by the share of their ingredients in
  /// [selectedIngredientIds]. Returns results sorted by match% descending
  /// (zero-overlap excluded).
  ///
  /// The ids come from looking the raw ingredient rows up in the registry.
  /// `ingredientsNormalized` holds cleaned Swedish names ("potatis"), not
  /// registry ids ("potato"), so it can never intersect the selection.
  Future<List<IngredientMatchResult>> matchRecipes({
    required Set<String> selectedIngredientIds,
    required List<Recipe> recipes,
  }) => _matchWithResolver(
    selectedIngredientIds: selectedIngredientIds,
    recipes: recipes,
    resolveNormalized: _lookupIds,
    operationName: 'matchRecipes',
  );

  /// The ingredient search: like [matchRecipes], but a selected ingredient
  /// also matches its specific forms ([expandToSpecificForms]), so "kyckling"
  /// finds a recipe with "kycklingfilé". The pantry keeps [matchRecipes],
  /// where having one is not having the other.
  Future<List<IngredientMatchResult>> matchRecipesWithNormalization({
    required Set<String> selectedIngredientIds,
    required List<Recipe> recipes,
  }) async => _matchWithResolver(
    selectedIngredientIds: await expandToSpecificForms(selectedIngredientIds),
    recipes: recipes,
    resolveNormalized: _lookupIds,
    operationName: 'matchRecipesWithNormalization',
  );

  /// [ids] plus every registry entry that is a specific form of one of them:
  /// same group, and a word of its Swedish name starts with the selected
  /// one's ("kycklingfilé", "hel kyckling" for "kyckling"). The group keeps
  /// "kycklingbuljong" out of "kyckling", and the word start keeps
  /// "sötpotatis" out of "potatis". "laktosfri mjölk" is not a form of
  /// "mjölk" ([ProductMarks]). If the registry cannot be read, [ids]
  /// is returned as it is.
  Future<Set<String>> expandToSpecificForms(Set<String> ids) async {
    if (ids.isEmpty) return ids;
    final List<IngredientData> all;
    try {
      all = await _ingredientRepository.getAll();
    } catch (e) {
      AppLogger.warning('Ingredient registry unavailable for expansion: $e');
      return ids;
    }
    final selected = all.where((i) => ids.contains(i.id)).toList();
    final expanded = {...ids};
    for (final base in selected) {
      final name = base.swedish.trim().toLowerCase();
      if (name.isEmpty) continue;
      final marks = ProductMarks.join(ProductMarks.of(name).marks);
      for (final other in all) {
        if (other.group != base.group) continue;
        final otherName = other.swedish.trim().toLowerCase();
        if ((otherName.startsWith(name) || otherName.contains(' $name')) &&
            ProductMarks.join(ProductMarks.of(otherName).marks) == marks) {
          expanded.add(other.id);
        }
      }
    }
    return expanded;
  }

  /// Match keys for ingredients the user named without picking a registry
  /// entry (a pantry row typed by hand). They go through the same lookup as
  /// a recipe's rows, so "lök" here meets "1 hackad lök" there, and a name
  /// the registry lacks still meets the same unmatched name in a recipe.
  Future<Set<String>> keysForNames(List<String> names) async {
    if (names.isEmpty) return const {};
    try {
      return await _matchKeys(names);
    } catch (e) {
      AppLogger.warning('Failed to look up ingredient names: $e');
      return const {};
    }
  }

  /// The match keys of [rows]. The lookup reads "mjölk (laktosfri)" and
  /// "Alpro yoghurt" as the ordinary product, so a row with such a word
  /// ([ProductMarks]) is keyed on its own. Where a row names several foods
  /// the word counts for all of them: a missed match costs less than ordinary
  /// milk covering a lactose-free recipe.
  Future<Set<String>> _matchKeys(List<String> rows) async {
    final plain = <String>[];
    final keys = <String>{};
    for (final row in rows) {
      final marks = ProductMarks.of(row).marks;
      marks.isEmpty
          ? plain.add(row)
          : keys.addAll(await _markedKeys(row, marks));
    }
    if (plain.isNotEmpty) {
      keys.addAll((await _lookupService.lookupFromRaw(plain)).matchKeys);
    }
    return keys;
  }

  Future<Set<String>> _markedKeys(String row, Set<String> marks) async {
    final result = await _lookupService.lookupFromRaw([
      FreeFromMarks.withoutJoinedLetter(row),
    ]);
    final entries = {for (final entry in result.matched) entry.id: entry};
    final rowWords = ProductMarks.of(row).words;
    final keys = <String>{};
    for (final key in result.matchKeys) {
      final entry = entries[key];
      final name = entry?.swedish ?? key;
      final product = ProductMarks.of(name).words.join(' ');
      if (entry != null && _carries(entry, marks)) {
        keys.add(entry.id);
      } else if (product.isNotEmpty &&
          !_isTheMark(product, entry?.aliasesSv ?? const [], marks, rowWords)) {
        // "Flora Plant (glutenfri)" is plant butter although only the entry
        // says so.
        keys.add(
          await _keyOf({...marks, ...ProductMarks.of(name).marks}, product),
        );
      }
    }
    // A row must never vanish: the recipe would look covered without it.
    if (keys.isEmpty) keys.add(await _keyOf(marks, rowWords.join(' ')));
    if (!FreeFromMarks.hasCapitalLetter(row)) _smallLetterKeys.addAll(keys);
    return keys;
  }

  /// The parser reads "äggfri majonnäs" as egg and mayonnaise, and "risgrädde"
  /// as rice and cream, and the lookup finds oat groats, alias "havre", in
  /// "mjölk (havre)". A food the row also names by itself is kept.
  static bool _isTheMark(
    String product,
    List<String> aliases,
    Set<String> marks,
    List<String> rowWords,
  ) {
    final isMark =
        marks.contains(product) ||
        marks.contains('${product}fri') ||
        aliases.any(marks.contains) ||
        (product == 'vetegluten' && marks.contains('glutenfri'));
    return isMark &&
        !rowWords.any(
          (word) =>
              word.startsWith(product) && !ProductMarks.isPlantDairy(word),
        );
  }

  /// The id of the registry entry that is [product] and carries [marks], or a
  /// text key ("laktosfri smör") that no ordinary product has.
  Future<String> _keyOf(Set<String> marks, String product) async {
    final unsaid = ProductMarks.join(
      marks.difference(ProductMarks.of(product).marks),
    );
    final text = '$unsaid $product'.trim();
    final result = await _lookupService.lookupFromRaw([text]);
    for (final entry in result.matched) {
      if (_carries(entry, marks)) return entry.id;
    }
    _textKeys.add(text);
    return text;
  }

  /// Learned aliases are left out: they are collected from what users typed,
  /// so one can tie "laktosfri kvarg" to the ordinary quark. "LF mjölk" is an
  /// alias of the lactose-free milk but can be low-fat milk, so a code that can
  /// be either needs the entry's own name.
  static bool _carries(IngredientData entry, Set<String> marks) =>
      [
        entry.swedish,
        if (!marks.any(FreeFromMarks.unsureCodes.contains)) ...entry.aliasesSv,
      ].any(
        (name) =>
            ProductMarks.join(ProductMarks.of(name).marks) ==
            ProductMarks.join(marks),
      );

  Future<List<IngredientMatchResult>> _matchWithResolver({
    required Set<String> selectedIngredientIds,
    required List<Recipe> recipes,
    required Future<Set<String>?> Function(Recipe) resolveNormalized,
    required String operationName,
  }) async {
    final result = await executeServiceOperation<List<IngredientMatchResult>>(
      () async {
        if (selectedIngredientIds.isEmpty) return const [];

        final matches = <IngredientMatchResult>[];
        for (final recipe in recipes) {
          final normalizedSet = await resolveNormalized(recipe);
          if (normalizedSet == null || normalizedSet.isEmpty) continue;

          final overlap = normalizedSet
              .intersection(selectedIngredientIds)
              .length;
          if (overlap == 0) continue;

          matches.add(
            IngredientMatchResult(
              recipe: recipe,
              matchPercent: overlap / normalizedSet.length,
              matchedCount: overlap,
              totalCount: normalizedSet.length,
              missingIngredientIds: normalizedSet
                  .difference(selectedIngredientIds)
                  .toList(growable: false),
            ),
          );
        }

        matches.sort((a, b) => b.matchPercent.compareTo(a.matchPercent));
        return matches;
      },
      operationName: operationName,
      defaultValue: const [],
    );
    return result ?? const [];
  }

  /// Resolves Swedish display names for ingredient taxonomy IDs.
  /// Falls back through: getById → findByName(en) → findByName(sv) → raw ID.
  /// All repository calls are in-memory cache lookups (no Firestore round-trips).
  Future<Map<String, String>> resolveIngredientNames(
    List<String> ingredientIds,
  ) async {
    final names = <String, String>{};
    for (final id in ingredientIds) {
      final data = await _ingredientRepository.getById(id);
      if (data != null) {
        names[id] = data.swedish;
        continue;
      }
      // The name search would show "laktosfri smör" as the ordinary butter.
      if (_textKeys.contains(id)) {
        names[id] = FreeFromMarks.shown(
          id,
          capital: !_smallLetterKeys.contains(id),
        );
        continue;
      }
      // ID might be an English name (from legacy normalization) — try lookup
      final byEnglish = await _ingredientRepository.findByName(
        id,
        language: 'en',
      );
      if (byEnglish != null) {
        names[id] = byEnglish.swedish;
        continue;
      }
      final bySwedish = await _ingredientRepository.findByName(id);
      if (bySwedish != null) {
        names[id] = bySwedish.swedish;
        continue;
      }
      // Last resort: clean up the raw ID for display
      names[id] = id.replaceAll('-', ' ');
    }
    return names;
  }

  /// Looks a recipe's raw ingredients up in the registry and caches the
  /// result. Returns null if the recipe has no raw ingredients.
  /// Includes both taxonomy-matched IDs and unmatched normalized strings
  /// so that match % reflects the full ingredient list.
  Future<Set<String>?> _lookupIds(Recipe recipe) async {
    final rawIngredients = recipe.core.ingredients;
    if (rawIngredients.isEmpty) return null;

    // Keyed on the rows too, so an edited recipe is looked up again.
    final cacheKey = '${recipe.id}\x00${Object.hashAll(rawIngredients)}';
    final cached = _normalizationCache[cacheKey];
    if (cached != null) return cached;

    try {
      final ids = await _matchKeys(rawIngredients);
      if (ids.isNotEmpty) {
        _normalizationCache[cacheKey] = ids;
      }
      return ids.isEmpty ? null : ids;
    } catch (e) {
      AppLogger.warning(
        'Failed to normalize ingredients for recipe ${recipe.id}: $e',
      );
      return null;
    }
  }

  /// The fresh foods of each of [recipes] that another dish could share
  /// ([SharedFreshFoods]), by recipe id: food key → Swedish name. Read from
  /// the registry in memory. A recipe that cannot be looked up is left out.
  Future<Map<String, Map<String, String>>> freshFoodsOf(
    Iterable<Recipe> recipes,
  ) async {
    final byId = <String, Map<String, String>>{};
    for (final recipe in recipes) {
      if (byId.containsKey(recipe.id)) continue;
      final rows = recipe.core.ingredients;
      final cacheKey = '${recipe.id}\x00${Object.hashAll(rows)}';
      try {
        final foods = _freshFoodsCache[cacheKey] ??= await _freshFoodsIn(rows);
        if (foods.isNotEmpty) byId[recipe.id] = foods;
      } catch (e) {
        AppLogger.warning('Fresh foods not read for a recipe: $e');
      }
    }
    return byId;
  }

  Future<Map<String, String>> _freshFoodsIn(List<String> rows) async {
    final foods = <String, String>{};
    for (final row in rows) {
      if (!SharedFreshFoods.mayShare(row)) continue;
      for (final id in await _matchKeys([row])) {
        if (_textKeys.contains(id)) continue;
        final food = await _ingredientRepository.getById(id);
        final name = food == null ? null : SharedFreshFoods.nameOf(food, row);
        if (name != null) foods[SharedFreshFoods.keyOf(name)] = name;
      }
    }
    return foods;
  }

  @override
  Future<void> onDispose() async {
    _normalizationCache.clear();
    _freshFoodsCache.clear();
    _textKeys.clear();
    _smallLetterKeys.clear();
  }
}
