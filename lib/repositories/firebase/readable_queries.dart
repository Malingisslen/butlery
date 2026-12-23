import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:rxdart/rxdart.dart';
import 'package:butlery/core/utils/logger.dart';

typedef _Snapshot = QuerySnapshot<Map<String, dynamic>>;

/// For queries split by author where the rules read the AUTHOR's friend list
/// and the query was built from the viewer's. When the two disagree one query
/// is refused; the others still answer. Throws only when nothing could be read.
Future<List<QuerySnapshot<Map<String, dynamic>>>> readableQueries(
  List<Query<Map<String, dynamic>>> queries, {
  required String what,
}) async {
  if (queries.isEmpty) return const [];
  return _readable(
    queries.map((query) => Stream.fromFuture(query.get())),
    what,
  ).first;
}

/// As [readableQueries], live. Waits for every query's first answer.
Stream<List<QuerySnapshot<Map<String, dynamic>>>> watchReadableQueries(
  List<Query<Map<String, dynamic>>> queries, {
  required String what,
}) {
  if (queries.isEmpty) return Stream.value(const []);
  return _readable(queries.map((query) => query.snapshots()), what);
}

Stream<List<_Snapshot>> _readable(
  Iterable<Stream<_Snapshot>> answers,
  String what,
) {
  FirebaseException? refusal;
  final tolerant = answers.map(
    (answer) => answer.map<_Snapshot?>((snapshot) => snapshot).onErrorResume((
      error,
      stackTrace,
    ) {
      if (error is! FirebaseException || error.code != 'permission-denied') {
        return Stream.error(error, stackTrace);
      }
      AppLogger.warning('One $what query refused by the rules');
      refusal = error;
      return Stream.value(null);
    }),
  );
  return Rx.combineLatestList(tolerant).map((all) {
    final read = all.nonNulls.toList();
    final error = refusal;
    if (read.isEmpty && error != null) throw error;
    return read;
  });
}
