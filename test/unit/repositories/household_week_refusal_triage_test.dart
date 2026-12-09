/// The refusal triage hands the week it read to `onStored` exactly when that
/// week answers the refusal: a repeat of the same save or a conflict
/// (BUT-2561 del 2b).
library;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/core/exceptions/permission_exceptions.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/repositories/household_week_refusal_triage.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';

import '../services/menu/household_week_merge_fixtures.dart';

void main() {
  late DocumentReference<Map<String, dynamic>> ref;
  late List<String?> handed;

  final base = mergeWeek(const [], rev: 'rev-base');
  final mine = mergeWeek(const [], rev: 'rev-mine', baseRev: 'rev-base');
  final theirs = mergeWeek(const [], rev: 'rev-them', baseRev: 'rev-base');

  setUp(() {
    ref = FakeFirebaseFirestore().collection('weeks').doc('2026-W50');
    handed = [];
  });

  Future<WeeklyMenuPlan> resolve({bool withCallback = true}) =>
      HouseholdWeekRefusalTriage.resolve(
        ref: ref,
        plan: mine,
        parse: (s) => mergeWeek(const [], rev: s.data()!['revId'] as String),
        error: FirebaseException(
          plugin: 'cloud_firestore',
          code: 'permission-denied',
        ),
        resource: 'householdWeeks',
        onStored: withCallback ? (w) => handed.add(w.revId) : null,
      );

  test('a conflict hands over the week the server holds', () async {
    await ref.set({'revId': theirs.revId});
    await expectLater(resolve(), throwsA(isA<WeekPlanConflictException>()));
    expect(handed, ['rev-them']);
  });

  test('a repeat of the same save hands over that week', () async {
    await ref.set({'revId': mine.revId});
    expect((await resolve()).revId, 'rev-mine');
    expect(handed, ['rev-mine']);
  });

  test('a plain denial hands over nothing', () async {
    await ref.set({'revId': base.revId});
    await expectLater(resolve(), throwsA(isA<PermissionDeniedException>()));
    expect(handed, isEmpty);
  });

  test('no stored week hands over nothing', () async {
    await expectLater(resolve(), throwsA(isA<PermissionDeniedException>()));
    expect(handed, isEmpty);
  });

  test('without a callback a conflict is still a conflict', () async {
    await ref.set({'revId': theirs.revId});
    await expectLater(
      resolve(withCallback: false),
      throwsA(isA<WeekPlanConflictException>()),
    );
  });
}
