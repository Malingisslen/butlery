// Which household's week a person plans in, read from their households.

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/repositories/firebase/household_week_owner_read.dart';
import 'package:butlery/repositories/household_week_scope.dart';

// ignore: subtype_of_sealed_class
class _MockQuery extends Mock implements Query<Map<String, dynamic>> {}

class _MockSnapshot extends Mock
    implements QuerySnapshot<Map<String, dynamic>> {}

class _MockMetadata extends Mock implements SnapshotMetadata {}

/// A households answer with nothing in it, from the server or the phone.
Query<Map<String, dynamic>> _noHouseholds({required bool fromCache}) {
  final query = _MockQuery();
  final snapshot = _MockSnapshot();
  final metadata = _MockMetadata();
  when(query.get).thenAnswer((_) async => snapshot);
  when(() => snapshot.docs).thenReturn([]);
  when(() => snapshot.metadata).thenReturn(metadata);
  when(() => metadata.isFromCache).thenReturn(fromCache);
  return query;
}

Future<CollectionReference<Map<String, dynamic>>> _households(
  Map<String, Map<String, Object?>> docs,
) async {
  final collection = FakeFirebaseFirestore().collection('households');
  for (final entry in docs.entries) {
    await collection.doc(entry.key).set(entry.value);
  }
  return collection;
}

Map<String, Object?> _household({
  List<String> members = const ['anna', 'bo'],
  bool linked = true,
  bool started = false,
}) {
  final at = Timestamp.fromDate(DateTime(2026));
  return {
    'createdBy': 'anna',
    'createdAt': at,
    'updatedAt': at,
    'members': [
      for (final id in members)
        {'userId': id, 'permission': 'edit', 'addedAt': at},
    ],
    if (linked) ...{'sourceGroupId': 'g1', 'sourceGroupOwnerId': 'anna'},
    if (started) 'householdWeekStartedAt': at,
  };
}

void main() {
  Future<HouseholdWeekOwner?> read(
    Query<Map<String, dynamic>> households, {
    String? home,
  }) => readHouseholdWeekOwner(households, 'anna', homeHouseholdId: home);

  test('none from the server is no household', () async {
    expect(await read(_noHouseholds(fromCache: false)), isNull);
  });

  test('none from the phone alone is unknown, not no household', () {
    expect(
      read(_noHouseholds(fromCache: true)),
      throwsA(isA<HouseholdWeekScopeUnknownException>()),
    );
  });

  test('a linked household of two owns the week, and says whether it has '
      'started', () async {
    expect(await read(await _households({'h1': _household()})), (
      householdId: 'h1',
      started: false,
    ));
    expect(await read(await _households({'h1': _household(started: true)})), (
      householdId: 'h1',
      started: true,
    ));
  });

  test('a household of one, unlinked or without the person shares no '
      'week', () async {
    for (final doc in [
      _household(members: ['anna']),
      _household(linked: false),
      _household(members: ['bo', 'cy']),
    ]) {
      expect(await read(await _households({'h1': doc})), isNull);
    }
  });

  test('the chosen home decides between two households', () async {
    final households = await _households({
      'h1': _household(),
      'h2': _household(),
    });

    expect((await read(households))?.householdId, 'h1');
    expect((await read(households, home: 'h2'))?.householdId, 'h2');
  });
}
