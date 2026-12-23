/// Scores the recipe search against queries written, with their answers, by
/// someone who had not seen how the search works.
library;

import 'dart:convert';
import 'dart:io';

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/search/recipe_search_matcher.dart';
import 'package:butlery/services/tagging/config/allergen_config.dart';
import 'package:butlery/services/tagging/config/dietary_config.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;

import '../../infrastructure/factories/recipe_factory.dart';

List<dynamic> _json(String name) =>
    jsonDecode(File('test/fixtures/search/$name.json').readAsStringSync())
        as List;

List<Recipe> searchLibrary() => [
  for (final row in _json('search_library'))
    _recipe(row as Map<String, dynamic>),
];

Recipe _recipe(Map<String, dynamic> row) {
  final contains = (row['contains'] as List).cast<String>().toSet();
  if (contains.contains('trädnötter') || contains.contains('jordnötter')) {
    contains.add('nötter');
  }
  if (contains.contains('kräftdjur') || contains.contains('blötdjur')) {
    contains.add('skaldjur');
  }
  final free = (row['dietFree'] as List).cast<String>().toSet();
  final base = RecipeFactory.build(
    id: row['id'] as String,
    title: row['title'] as String,
    description: row['description'] as String? ?? '',
    mealType: row['mealType'] as String,
    personalTagIds: (row['cookbooks'] as List).cast<String>(),
    timeMinutes: row['minutes'] as int?,
    portions: row['portions'] as int?,
    ingredients: (row['ingredients'] as List).cast<String>(),
    instructions: [row['steps'] as String],
  );
  return Recipe(
    core: base.core.copyWith(
      rating: (row['rating'] as num?)?.toDouble(),
      isFavorite: row['favorite'] as bool,
      cookCount: row['cookCount'] as int,
      sourceAuthor: row['author'] as String?,
      tagResult: TagResult(
        tags: (row['tags'] as List).cast<String>().toSet(),
        allergenStatus: {
          for (final a in AllergenConfig.all)
            a.key: contains.contains(a.key) ? TriState.contains : TriState.free,
        },
        dietaryStatus: {
          for (final d in DietaryConfig.userVisible)
            if (const {'vegetarisk', 'vegansk', 'pescetarian'}.contains(d.key))
              d.key: free.contains(d.key) ? TriState.free : TriState.contains,
        },
        coverage: 1,
        generatedAt: DateTime(2026),
        generatorVersion: kTagGeneratorVersion,
      ),
    ),
    type: base.type,
  );
}

class SearchScore {
  int queries = 0;
  int withHit = 0;
  int full = 0;
  int must = 0;
  int found = 0;
  int withWrong = 0;
  int wrong = 0;
  int unsafe = 0;
  final Map<String, (int, int)> byKind = {};
  final List<String> misses = [];
}

/// [set] is `dev` or `dev2`, which the vocabulary was written against, or
/// `sealed`, which it was only measured on.
SearchScore scoreSearch(String set) {
  final library = searchLibrary();
  final titles = {for (final r in library) r.id: r.title};
  final score = SearchScore();
  for (final row in _json('search_queries_$set').cast<Map<String, dynamic>>()) {
    final query = row['q'] as String;
    final kind = row['kind'] as String;
    final must = (row['must'] as List).cast<String>().toSet();
    final mustNot = (row['mustNot'] as List).cast<String>().toSet();
    final found = {
      for (final r in RecipeSearchMatcher.filter(library, query)) r.id,
    };
    final missing = must.difference(found);
    final wrong = mustNot.intersection(found);
    score.queries++;
    if (must.isEmpty ? found.isEmpty : found.intersection(must).isNotEmpty) {
      score.withHit++;
    }
    if (missing.isEmpty && wrong.isEmpty) score.full++;
    score.must += must.length;
    score.found += must.length - missing.length;
    score.wrong += wrong.length;
    if (wrong.isNotEmpty) score.withWrong++;
    if (wrong.isNotEmpty && const {'diet', 'without'}.contains(kind)) {
      score.unsafe++;
    }
    final (ok, all) = score.byKind[kind] ?? (0, 0);
    final good = missing.isEmpty && wrong.isEmpty;
    score.byKind[kind] = (ok + (good ? 1 : 0), all + 1);
    if (!good) {
      String names(Set<String> ids) =>
          ids.take(6).map((i) => titles[i]).join('; ');
      score.misses.add(
        '[$kind] "$query" -${missing.length}/${must.length}: ${names(missing)}'
        ' | +${wrong.length}: ${names(wrong)}'
        ' (${found.length} hits)',
      );
    }
  }
  return score;
}
