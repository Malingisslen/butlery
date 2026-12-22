// ignore_for_file: subtype_of_sealed_class

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

/// A Firestore whose every query is recorded and answered empty, or refused as
/// the rules refuse it when `refuse` says so. `fake_cloud_firestore` shows
/// neither the shape of a query nor a refused one.
class RecordingFirestore extends Fake implements FirebaseFirestore {
  RecordingFirestore({this.refuse});

  /// Given a query's `whereIn` values.
  final bool Function(List<Object?> whereIn)? refuse;

  final List<List<Object?>> whereIns = [];

  @override
  CollectionReference<Map<String, dynamic>> collection(String path) =>
      _RecordingQuery(this, const []);
}

class _RecordingQuery extends Fake
    implements CollectionReference<Map<String, dynamic>> {
  _RecordingQuery(this._db, this._whereIn);

  final RecordingFirestore _db;
  final List<Object?> _whereIn;

  @override
  Query<Map<String, dynamic>> where(
    Object field, {
    Object? isEqualTo,
    Object? isNotEqualTo,
    Object? isLessThan,
    Object? isLessThanOrEqualTo,
    Object? isGreaterThan,
    Object? isGreaterThanOrEqualTo,
    Object? arrayContains,
    Iterable<Object?>? arrayContainsAny,
    Iterable<Object?>? whereIn,
    Iterable<Object?>? whereNotIn,
    bool? isNull,
  }) => _RecordingQuery(_db, whereIn?.toList() ?? _whereIn);

  @override
  Query<Map<String, dynamic>> orderBy(
    Object field, {
    bool descending = false,
  }) => this;

  @override
  Query<Map<String, dynamic>> limit(int limit) => this;

  @override
  Future<QuerySnapshot<Map<String, dynamic>>> get([GetOptions? options]) async {
    if (_whereIn.isNotEmpty) _db.whereIns.add(_whereIn);
    if (_db.refuse?.call(_whereIn) ?? false) {
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'permission-denied',
      );
    }
    return _EmptySnapshot();
  }
}

class _EmptySnapshot extends Fake
    implements QuerySnapshot<Map<String, dynamic>> {
  @override
  List<QueryDocumentSnapshot<Map<String, dynamic>>> get docs => const [];
}
