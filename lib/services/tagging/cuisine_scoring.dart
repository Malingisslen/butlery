import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/firebase_tag_config.dart';
import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/models/tagging/ingredient_lookup_result.dart';
import 'package:butlery/services/tagging/config/tagging_thresholds.dart';
import 'package:butlery/services/tagging/title_keyword_rules.dart';

/// One cuisine as the scoring sees it, from the repo config or from the
/// Firestore copy of it.
typedef CuisineCandidate = ({
  String tag,
  Iterable<String> titleKeywords,
  Iterable<String> ingredientKeywords,
  Iterable<String> ingredientGroups,
  int minIngredientMatches,
  CuisineMatchMode matchMode,
});

/// One reason among the ingredients to name a cuisine.
typedef _Evidence = ({String word, bool distinctive});

/// Picks a recipe's cuisines by points (Malin 2026-10-30, kärnflöde steg 5
/// beslut 4): the title counts most, a word that does not belong in the
/// cuisine rules it out, and a recipe gets at most two.
abstract final class CuisineScoring {
  static const maxCuisines = 2;
  static const titlePoints = 3;
  static const schemaPoints = 2;
  static const ingredientPoints = 1;

  /// Words that rule a cuisine out when they appear in an ingredient or the
  /// title, from the Drive sheet "Butlery TagRules v1.0", CuisineRules.
  static const negativeKeywords = <String, List<String>>{
    'svensk': ['sojasås', 'taco', 'wok'],
    'italiensk': ['sojasås', 'ingefära'],
    'mexikansk': ['sojasås', 'pasta'],
    'thailändsk': ['parmesan'],
    'indisk': ['sojasås', 'pasta'],
    'kinesisk': ['parmesan', 'fisksås'],
    'japansk': ['parmesan', 'fisksås'],
    'koreansk': ['parmesan', 'pasta'],
    'vietnamesisk': ['parmesan'],
    'grekisk': ['sojasås'],
    'medelhavsmat': ['sojasås', 'grädde'],
    'mellanöstern': ['sojasås'],
    'fransk': ['sojasås'],
    'spansk': ['sojasås'],
    'nordisk': ['sojasås', 'chili'],
    'asiatisk': ['parmesan', 'grädde'],
  };

  /// Cuisines that name a region rather than one kitchen; on equal points the
  /// specific one comes first.
  static const generalCuisines = {'asiatisk', 'medelhavsmat'};

  /// Ingredient keywords that many kitchens share: they count towards a cuisine
  /// (BUT-2745).
  static const commonKeywords = {
    'vitlök',
    'persilja',
    'oregano',
    'paprika',
    'chili',
    'koriander',
    'kummin',
    'spiskummin',
    'kardemumma',
    'kanel',
    'ingefära',
    'yoghurt',
    'mynta',
    'olivolja',
    'citron',
    'majs',
  };

  /// The registry keeps pasta, bread, cakes and Asian noodles in one group.
  static const _pastaBreadGroup = 'pasta-bread';

  /// The foods in [_pastaBreadGroup] that may count for a cuisine naming it.
  static const _italianPastaAndBread = [
    'pasta',
    'spagetti',
    'spaghetti',
    'penne',
    'lasagne',
    'tagliatelle',
    'fettuccine',
    'pappardelle',
    'ravioli',
    'tortellini',
    'gnocchi',
    'rigatoni',
    'fusilli',
    'farfalle',
    'linguine',
    'orecchiette',
    'vermicelli',
    'orzo',
    'risoni',
    'snäckor',
    'makaron',
    'cannelloni',
    'ciabatta',
    'focaccia',
    'grissini',
    'pizzadeg',
    'savoiardi',
  ];

  /// [candidates] in priority order: on equal points an earlier one wins.
  ///
  /// Below [TaggingThresholds.cuisineAndMoodCoverage] the ingredients give no
  /// points, so only the title or the recipe's own cuisine can name one:
  /// pasta and tomato beside two unknown lines are not Italian on their own
  /// (Malin 2026-10-30, kärnflöde steg 5 beslut 5). A negative word still
  /// rules a cuisine out.
  static Set<String> detect(
    Recipe recipe,
    IngredientLookupResult lookup,
    List<CuisineCandidate> candidates,
  ) {
    final ingredientsCount =
        lookup.coverage >= TaggingThresholds.cuisineAndMoodCoverage;
    final title = recipe.core.title.toLowerCase();
    final names = [for (final i in lookup.matched) i.swedish.toLowerCase()];
    final schema = recipe.cuisine?.toLowerCase();

    final scored = <(CuisineCandidate, int)>[];
    for (final cuisine in candidates) {
      final negatives = negativeKeywords[cuisine.tag] ?? const [];
      final ruledOut = negatives.any(
        (w) =>
            TitleKeywordRules.titleHasWord(title, w) ||
            names.any((n) => TitleKeywordRules.titleHasWord(n, w)),
      );
      if (ruledOut) continue;

      final titleHit = cuisine.titleKeywords.any(
        (kw) => title.contains(kw.toLowerCase()),
      );
      final schemaHit =
          schema != null &&
          schema.isNotEmpty &&
          cuisine.titleKeywords.any((kw) => schema.contains(kw.toLowerCase()));
      final evidence = ingredientsCount
          ? _evidence(cuisine, lookup)
          : const <_Evidence>{};

      final ingredientMatch =
          ingredientsCount &&
          evidence.length >= cuisine.minIngredientMatches &&
          (generalCuisines.contains(cuisine.tag) ||
              evidence.any((e) => e.distinctive));
      final eligible =
          schemaHit ||
          switch (cuisine.matchMode) {
            CuisineMatchMode.titleOnly => titleHit,
            CuisineMatchMode.ingredientsOnly => ingredientMatch,
            CuisineMatchMode.titleAndIngredients => titleHit && ingredientMatch,
            CuisineMatchMode.titleOrIngredients => titleHit || ingredientMatch,
          };
      if (!eligible) continue;
      scored.add((
        cuisine,
        (titleHit ? titlePoints : 0) +
            (schemaHit ? schemaPoints : 0) +
            evidence.length * ingredientPoints,
      ));
    }

    scored.sort((a, b) {
      final byPoints = b.$2.compareTo(a.$2);
      if (byPoints != 0) return byPoints;
      final aGeneral = generalCuisines.contains(a.$1.tag) ? 1 : 0;
      final bGeneral = generalCuisines.contains(b.$1.tag) ? 1 : 0;
      if (aGeneral != bGeneral) return aGeneral - bGeneral;
      return candidates.indexOf(a.$1).compareTo(candidates.indexOf(b.$1));
    });
    return {for (final (c, _) in scored.take(maxCuisines)) c.tag};
  }

  /// What the ingredients say for [cuisine]. A set, so the same food on two
  /// lines or in two forms ("paprikapulver", "röd paprika") counts once.
  static Set<_Evidence> _evidence(
    CuisineCandidate cuisine,
    IngredientLookupResult lookup,
  ) => {for (final i in lookup.matched) ?_evidenceOf(cuisine, i)};

  static _Evidence? _evidenceOf(CuisineCandidate cuisine, IngredientData food) {
    final name = food.swedish.toLowerCase();
    // A word of the cuisine's own goes before a shared one ("majstortilla" is
    // tortilla), then the shortest ("fetaost" is feta).
    final words = [for (final k in cuisine.ingredientKeywords) k.toLowerCase()]
      ..sort((a, b) {
        final byLength = a.length - b.length;
        return byLength != 0 ? byLength : a.compareTo(b);
      });
    _Evidence? best;
    for (final word in words) {
      // "sake" also sits inside "grönsaker".
      final named = word == 'sake'
          ? TitleKeywordRules.titleHasWord(name, word)
          : name.contains(word);
      if (!named) continue;
      if (!commonKeywords.contains(word)) {
        return (word: word, distinctive: true);
      }
      best ??= (word: word, distinctive: false);
    }
    if (best != null) return best;

    final foodGroup = food.group.toLowerCase();
    if (foodGroup.contains(_pastaBreadGroup) &&
        !_italianPastaAndBread.any(name.contains)) {
      return null;
    }
    for (final group in cuisine.ingredientGroups) {
      final word = group.toLowerCase();
      if (foodGroup.contains(word)) return (word: word, distinctive: false);
    }
    return null;
  }
}
