import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:rxdart/rxdart.dart';

typedef FirebaseRow = QueryDocumentSnapshot<Map<String, dynamic>>;

/// Page by the last snapshot so equal sort keys do not lose rows.
class FirebasePages {
  FirebasePages._();
  static const int size = 100;

  static Future<List<FirebaseRow>> collect(
    Query<Map<String, dynamic>> query, {
    int? maximum,
  }) async {
    final rows = <FirebaseRow>[];
    while (maximum == null || rows.length < maximum) {
      final remaining = maximum == null ? size : maximum - rows.length;
      final count = math.min(remaining, size);
      final next = rows.isEmpty ? query : query.startAfterDocument(rows.last);
      final page = await next.limit(count).get();
      rows.addAll(page.docs);
      if (page.docs.length < count) break;
    }
    return rows;
  }

  /// A change in one page replaces all listeners after its cursor. This
  /// preserves a live queue even when a case leaves the middle of the list.
  static Stream<List<FirebaseRow>> watch(Query<Map<String, dynamic>> query) =>
      query.limit(size).snapshots().switchMap((page) {
        if (page.docs.length < size) return Stream.value(page.docs);
        return watch(
          query.startAfterDocument(page.docs.last),
        ).map((rest) => <FirebaseRow>[...page.docs, ...rest]);
      });
}
