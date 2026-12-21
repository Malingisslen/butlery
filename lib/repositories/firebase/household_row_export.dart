import 'package:cloud_firestore/cloud_firestore.dart';

/// Reads at most [maxDocuments] rows of [query], every row when it is null,
/// in pages of at most [pageSize], for the household rows' Art. 15 export.
/// [query] must already be ordered, so the cursor walks a stable order; who
/// may read is decided by the caller before this runs.
Future<List<({String id, Map<String, dynamic> data})>> readHouseholdRowPages(
  Query<Map<String, dynamic>> query,
  int? maxDocuments, {
  int pageSize = 500,
}) async {
  final rows = <({String id, Map<String, dynamic> data})>[];
  DocumentSnapshot<Map<String, dynamic>>? last;
  while (maxDocuments == null || rows.length < maxDocuments) {
    final want = maxDocuments == null ? pageSize : maxDocuments - rows.length;
    final size = want < pageSize ? want : pageSize;
    // The cursor before the limit: fake_cloud_firestore applies them in
    // call order, Firestore in either.
    final page = await (last == null ? query : query.startAfterDocument(last))
        .limit(size)
        .get();
    rows.addAll([for (final d in page.docs) (id: d.id, data: d.data())]);
    if (page.docs.length < size) break;
    last = page.docs.last;
  }
  return rows;
}
