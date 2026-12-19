/// A FakeFirebaseFirestore that records every write as it is SENT, for a
/// fixture a rules suite replays against the emulator.
///
/// The fake applies sentinels (`increment`, `serverTimestamp`, `delete`) on
/// write, so reading the stored document back loses what the rules see. This
/// wrapper captures each set, update and delete before that, grouped by the
/// commit it belongs to: a single write, a batch, or a transaction with the
/// paths it read. Auto ids are numbered (`auto-1`, ...) so a fixture is the
/// same on every run.
///
/// Only the calls the meal box and household week repositories make are
/// implemented; anything else throws from [Fake].
library;

// ignore_for_file: subtype_of_sealed_class

import 'package:cloud_firestore/cloud_firestore.dart';
// ignore: depend_on_referenced_packages
import 'package:cloud_firestore_platform_interface/cloud_firestore_platform_interface.dart'
    show FieldValuePlatform;
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
// ignore: implementation_imports
import 'package:fake_cloud_firestore/src/mock_field_value_platform.dart';
import 'package:flutter_test/flutter_test.dart';

/// [value] as JSON, timestamps and sentinels tagged (`__timestamp`,
/// `__serverTimestamp`, `__delete`, `__increment`) so a rules suite can turn
/// them back into the same Firestore values. Map keys are sorted.
Object? wireValue(Object? value) {
  if (value is Timestamp) {
    return {'__timestamp': value.toDate().toUtc().toIso8601String()};
  }
  if (value is DateTime) {
    return {'__timestamp': value.toUtc().toIso8601String()};
  }
  if (value is FieldValue) {
    final delegate = FieldValuePlatform.getDelegate(value);
    final fake = (delegate as MockFieldValuePlatform).value;
    if (fake is FieldValueServerTimestamp) return {'__serverTimestamp': true};
    if (fake is FieldValueDelete) return {'__delete': true};
    if (fake is FieldValueIncrement) return {'__increment': fake.value};
    throw ArgumentError('a sentinel the fixture cannot carry: $fake');
  }
  if (value is Map) {
    final keys = value.keys.map((k) => k.toString()).toList()..sort();
    return {for (final k in keys) k: wireValue(value[k])};
  }
  if (value is List) return value.map(wireValue).toList();
  return value;
}

/// An update's fields in order, each key as its path components.
List<Object?> _fields(Map<Object, Object?> data) => [
  for (final e in data.entries)
    {
      'field': switch (e.key) {
        final FieldPath path => path.components,
        final String name => name.split('.'),
        _ => throw ArgumentError('an update key of ${e.key.runtimeType}'),
      },
      'value': wireValue(e.value),
    },
];

Map<String, Object?> _setOp(String path, Object? data, SetOptions? options) {
  if (options?.mergeFields != null) {
    throw ArgumentError('mergeFields is not carried by the fixture');
  }
  return {
    'op': 'set',
    'path': path,
    'data': wireValue(data),
    'merge': options?.merge ?? false,
  };
}

Map<String, Object?> _updateOp(String path, Map<Object, Object?> data) => {
  'op': 'update',
  'path': path,
  'fields': _fields(data),
};

/// One commit as the server sees it.
class RecordedCommit {
  RecordedCommit(this.kind);

  /// `write`, `batch` or `transaction`.
  final String kind;

  /// The paths a transaction read, in order.
  final List<String> reads = [];
  final List<Map<String, Object?>> ops = [];

  Map<String, Object?> toJson() => {
    'kind': kind,
    if (kind == 'transaction') 'reads': reads,
    'ops': ops,
  };
}

class WriteRecordingFirestore extends Fake implements FirebaseFirestore {
  WriteRecordingFirestore(this.inner);

  final FakeFirebaseFirestore inner;

  /// Every commit that went through, in order. A transaction that threw, or
  /// wrote nothing, is not here.
  final List<RecordedCommit> commits = [];
  int _auto = 0;

  String _nextId() => 'auto-${++_auto}';

  @override
  CollectionReference<Map<String, dynamic>> collection(String path) =>
      _RecCollection(inner.collection(path), this);

  @override
  DocumentReference<Map<String, dynamic>> doc(String path) =>
      _RecDoc(inner.doc(path), this);

  @override
  WriteBatch batch() => _RecBatch(inner.batch(), this);

  @override
  Future<T> runTransaction<T>(
    TransactionHandler<T> transactionHandler, {
    Duration timeout = const Duration(seconds: 30),
    int maxAttempts = 5,
  }) async {
    final commit = RecordedCommit('transaction');
    final result = await inner.runTransaction<T>(
      (tx) => transactionHandler(_RecTx(tx, commit)),
      timeout: timeout,
      maxAttempts: maxAttempts,
    );
    if (commit.ops.isNotEmpty) commits.add(commit);
    return result;
  }
}

DocumentReference<T> _unwrap<T>(DocumentReference<T> ref) =>
    ref is _RecDoc ? (ref as _RecDoc).inner as DocumentReference<T> : ref;

class _RecCollection extends Fake
    implements CollectionReference<Map<String, dynamic>> {
  _RecCollection(this.inner, this.fs);

  final CollectionReference<Map<String, dynamic>> inner;
  final WriteRecordingFirestore fs;

  @override
  String get id => inner.id;

  @override
  String get path => inner.path;

  @override
  DocumentReference<Map<String, dynamic>> doc([String? path]) =>
      _RecDoc(inner.doc(path ?? fs._nextId()), fs);

  @override
  Query<Map<String, dynamic>> limit(int limit) => inner.limit(limit);

  @override
  AggregateQuery count() => inner.count();

  @override
  Future<QuerySnapshot<Map<String, dynamic>>> get([GetOptions? options]) =>
      inner.get(options);
}

class _RecDoc extends Fake implements DocumentReference<Map<String, dynamic>> {
  _RecDoc(this.inner, this.fs);

  final DocumentReference<Map<String, dynamic>> inner;
  final WriteRecordingFirestore fs;

  @override
  String get id => inner.id;

  @override
  String get path => inner.path;

  @override
  FirebaseFirestore get firestore => fs;

  @override
  CollectionReference<Map<String, dynamic>> collection(String path) =>
      _RecCollection(inner.collection(path), fs);

  @override
  Future<DocumentSnapshot<Map<String, dynamic>>> get([GetOptions? options]) =>
      inner.get(options);

  @override
  Future<void> set(Map<String, dynamic> data, [SetOptions? options]) async {
    await inner.set(data, options);
    fs.commits.add(
      RecordedCommit('write')..ops.add(_setOp(path, data, options)),
    );
  }

  @override
  Future<void> update(Map<Object, Object?> data) async {
    await inner.update(data);
    fs.commits.add(RecordedCommit('write')..ops.add(_updateOp(path, data)));
  }

  @override
  Future<void> delete() async {
    await inner.delete();
    fs.commits.add(
      RecordedCommit('write')..ops.add({'op': 'delete', 'path': path}),
    );
  }
}

class _RecBatch extends Fake implements WriteBatch {
  _RecBatch(this.inner, this.fs);

  final WriteBatch inner;
  final WriteRecordingFirestore fs;
  final RecordedCommit _commit = RecordedCommit('batch');

  @override
  void set<T>(DocumentReference<T> document, T data, [SetOptions? options]) {
    inner.set<T>(_unwrap(document), data, options);
    _commit.ops.add(_setOp(document.path, data, options));
  }

  @override
  void update<T>(DocumentReference<T> document, T data) {
    inner.update<T>(_unwrap(document), data);
    _commit.ops.add(
      _updateOp(document.path, (data as Map).cast<Object, Object?>()),
    );
  }

  @override
  void delete(DocumentReference document) {
    inner.delete(_unwrap(document));
    _commit.ops.add({'op': 'delete', 'path': document.path});
  }

  @override
  Future<void> commit() async {
    await inner.commit();
    fs.commits.add(_commit);
  }
}

class _RecTx extends Fake implements Transaction {
  _RecTx(this.inner, this.commit);

  final Transaction inner;
  final RecordedCommit commit;

  @override
  Future<DocumentSnapshot<T>> get<T extends Object?>(
    DocumentReference<T> documentReference,
  ) {
    commit.reads.add(documentReference.path);
    return inner.get<T>(_unwrap(documentReference));
  }

  @override
  Transaction set<T>(
    DocumentReference<T> documentReference,
    T data, [
    SetOptions? options,
  ]) {
    inner.set<T>(_unwrap(documentReference), data, options);
    commit.ops.add(_setOp(documentReference.path, data, options));
    return this;
  }

  @override
  Transaction update(
    DocumentReference documentReference,
    Map<Object, Object?> data,
  ) {
    inner.update(_unwrap(documentReference), data);
    commit.ops.add(_updateOp(documentReference.path, data));
    return this;
  }

  @override
  Transaction delete(DocumentReference documentReference) {
    inner.delete(_unwrap(documentReference));
    commit.ops.add({'op': 'delete', 'path': documentReference.path});
    return this;
  }
}
