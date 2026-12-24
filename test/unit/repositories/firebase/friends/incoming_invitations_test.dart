/// One listener for list and recipe invitations: how many there are, what each
/// asks the database for, and that one that failed is not handed on.
library;

import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/social_request.dart';
import 'package:butlery/repositories/firebase/friends/incoming_invitations.dart';

class _MockSnapshot extends Mock
    implements QuerySnapshot<Map<String, dynamic>> {}

// ignore: subtype_of_sealed_class
class _MockDoc extends Mock
    implements QueryDocumentSnapshot<Map<String, dynamic>> {}

// Notes what is asked and hands out a stream the test drives.
// ignore: subtype_of_sealed_class
class _Query extends Fake implements CollectionReference<Map<String, dynamic>> {
  _Query(this.store, [this.asked = '']);

  final _Store store;
  final String asked;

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
  }) => _Query(store, '$asked$field ${whereIn ?? isEqualTo}, ');

  @override
  Query<Map<String, dynamic>> limit(int limit) =>
      _Query(store, '${asked}max $limit');

  @override
  Stream<QuerySnapshot<Map<String, dynamic>>> snapshots({
    bool includeMetadataChanges = false,
    ListenSource source = ListenSource.defaultSource,
  }) {
    final stream = StreamController<QuerySnapshot<Map<String, dynamic>>>();
    store.asked.add(asked);
    store.streams.add(stream);
    return stream.stream;
  }
}

class _Store extends Fake implements FirebaseFirestore {
  final List<String> asked = [];
  final List<StreamController<QuerySnapshot<Map<String, dynamic>>>> streams =
      [];

  int get listening => streams.where((s) => s.hasListener).length;

  void deliver(Map<String, SocialRequestType> rows) {
    final snapshot = _MockSnapshot();
    final docs = [
      for (final MapEntry(key: id, value: type) in rows.entries) _doc(id, type),
    ];
    when(() => snapshot.docs).thenReturn(docs);
    streams.last.add(snapshot);
  }

  static _MockDoc _doc(String id, SocialRequestType type) {
    final doc = _MockDoc();
    when(() => doc.id).thenReturn(id);
    when(doc.data).thenReturn({'type': type.name, 'toUserId': 'bob'});
    return doc;
  }

  @override
  CollectionReference<Map<String, dynamic>> collection(String path) =>
      _Query(this);
}

const _list = SocialRequestType.listInvitation;
const _recipe = SocialRequestType.recipeInvitation;

void main() {
  late _Store store;
  late bool on;
  late IncomingInvitations incoming;

  setUp(() {
    store = _Store();
    on = true;
    incoming = IncomingInvitations(
      firestore: store,
      recipeInvitationsOn: () => on,
    );
  });

  /// The ids each snapshot gave, and the errors.
  (List<Object>, StreamSubscription<void>) listen(SocialRequestType type) {
    final seen = <Object>[];
    final sub = incoming
        .watch('bob', type)
        .listen(
          (rows) => seen.add([for (final r in rows) r.id].join(',')),
          onError: (Object e) => seen.add(e),
        );
    addTearDown(sub.cancel);
    return (seen, sub);
  }

  test('both kinds and a view opened later share one listener, which ends '
      'with the last of them', () async {
    final (lists, listsSub) = listen(_list);
    final (recipes, recipesSub) = listen(_recipe);
    store.deliver({'li': _list, 'ri': _recipe});
    await pumpEventQueue();
    final (late, lateSub) = listen(_recipe);
    await pumpEventQueue();

    expect(lists, ['li']);
    expect(recipes, ['ri']);
    expect(late, ['ri']);
    expect(
      store.asked.single,
      'toUserId bob, type [listInvitation, recipeInvitation], '
      'status pending, max 100',
    );

    await listsSub.cancel();
    await recipesSub.cancel();
    expect(store.listening, 1);
    await lateSub.cancel();
    expect(store.listening, 0);

    // Opened again: a new listener, not an old answer.
    final (again, _) = listen(_list);
    await pumpEventQueue();
    expect(again, isEmpty);
    expect(store.listening, 1);
  });

  test('with recipe invitations off it asks for list invitations '
      'alone', () async {
    on = false;
    listen(_list);

    expect(store.asked, [
      'toUserId bob, type listInvitation, status pending, max 50',
    ]);
  });

  test('switched on while a list view listens, recipe invitations are still '
      'read', () async {
    on = false;
    listen(_list);
    on = true;
    final (recipes, _) = listen(_recipe);
    store.deliver({'ri': _recipe});
    await pumpEventQueue();

    expect(recipes, ['ri']);
    expect(store.asked, hasLength(2));
    expect(
      store.asked.last,
      contains('type [listInvitation, recipeInvitation]'),
    );
  });

  test('after an error the next to ask starts a new listener, which the '
      'first one going away does not end', () async {
    final (first, firstSub) = listen(_recipe);
    store.streams.last.addError('nej');
    await pumpEventQueue();
    expect(first, ['nej']);

    final (second, _) = listen(_recipe);
    await firstSub.cancel();
    final (third, _) = listen(_list);
    store.deliver({'li': _list, 'ri': _recipe});
    await pumpEventQueue();

    expect(second, ['ri']);
    expect(third, ['li']);
    expect(store.asked, hasLength(2));
  });
}
