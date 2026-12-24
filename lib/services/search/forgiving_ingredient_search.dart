import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/repositories/interfaces/ingredient_repository.dart';
import 'package:butlery/services/search/typo_search.dart';

/// The ingredient suggestions under a search box, a slip of the thumbs forgiven
/// (BUT-2679). Only for lists the person picks from: what adds an ingredient on
/// its own asks `searchIngredients` and gets no guess.
extension ForgivingIngredientSearch on IngredientRepository {
  Future<List<IngredientData>> suggestIngredients(
    String query, {
    required int limit,
  }) async {
    final hits = await searchIngredients(query, limit: limit);
    if (hits.isNotEmpty) return hits;
    // Nothing as typed: look for a slip among the same cached ingredients.
    return TypoSearch.nearest(
      await getAll(),
      query,
      (i) => [i.swedish, ...i.aliasesSv],
    ).take(limit).toList();
  }
}
