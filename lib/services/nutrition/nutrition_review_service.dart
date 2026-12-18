import 'dart:convert';

import 'package:http/http.dart' as http;

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/models/tagging/nutrition_review.dart';
import 'package:butlery/repositories/firestore_repository.dart';

/// Reads what the admin's Näring tab needs: the review file from `main` of
/// the public repo (so it is always current after a merge and never ships in
/// the phone app) and the admin-only Livsmedelsverket weights.
class NutritionReviewService {
  NutritionReviewService({
    http.Client? httpClient,
    FirestoreRepository? firestore,
  }) : _http = httpClient,
       _firestore = firestore;

  static const reviewUrl =
      'https://raw.githubusercontent.com/Malingisslen/butlery/main/'
      'docs/tagging/data/naring_granskning.json';

  final http.Client? _http;
  final FirestoreRepository? _firestore;

  Future<NutritionReviewData> loadReview() async {
    final client = _http ?? http.Client();
    try {
      final res = await client
          .get(Uri.parse(reviewUrl))
          .timeout(const Duration(seconds: 30));
      if (res.statusCode != 200) {
        throw NutritionReviewLoadException(res.statusCode);
      }
      final json = jsonDecode(utf8.decode(res.bodyBytes));
      if (json is! Map<String, dynamic>) {
        throw const NutritionReviewLoadException(0);
      }
      return NutritionReviewData.fromJson(json);
    } finally {
      if (_http == null) client.close();
    }
  }

  /// The comparison weights by ingredient id; empty when the document is
  /// missing. Read once per visit to the tab, never streamed.
  Future<Map<String, NutritionLvRef>> loadLvRefs() async {
    final repo = _firestore;
    if (repo == null) return const {};
    final snap = await repo.getDocument(
      repo.firestore.doc('admin_data/naring_lv'),
    );
    final refs = snap.data()?['refs'];
    if (refs is! Map) return const {};
    return {
      for (final e in refs.entries)
        if (e.value is Map) e.key.toString(): _lvRef(e.value as Map),
    };
  }

  static NutritionLvRef _lvRef(Map v) => NutritionLvRef(
    name: (v['name']?.toString()).orEmpty(),
    unit: (v['unit']?.toString()).orEmpty(),
    grams: v['grams'] is num ? v['grams'] as num : 0,
    approx: v['approx'] == true,
  );
}

class NutritionReviewLoadException implements Exception {
  const NutritionReviewLoadException(this.statusCode);

  final int statusCode;

  @override
  String toString() => 'NutritionReviewLoadException($statusCode)';
}
