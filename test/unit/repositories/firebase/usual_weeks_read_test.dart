/// BUT-2539: the usual weeks come with the documents the app already reads,
/// the household and the account's settings.
library;

import 'package:cloud_functions/cloud_functions.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/household.dart';
import 'package:butlery/models/menu/usual_weeks.dart';
import 'package:butlery/models/menu/usual_weeks_serialization.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/repositories/firebase/firebase_user_repository.dart';

import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/base_unit_test.dart';

const _me = 'user-me';

class _MockFunctions extends Mock implements FirebaseFunctions {}

final _usual = UsualWeeks(
  weeks: const [
    NamedUsualWeek(id: 'a', name: 'Barnvecka', dinnerDays: {DayOfWeek.mon}),
    NamedUsualWeek(id: 'b', name: 'Egen vecka', dinnerDays: {}, away: {'c'}),
  ],
  current: 'a',
);
final _saved = SavedUsualWeeks(usual: _usual, epoch: 3);
final Map<String, dynamic> _stored = {
  'usualWeeks': usualWeeksToFirestore(_usual, epoch: 2),
  'usualWeeksEpoch': 3,
};

void main() {
  setUpAll(() async {
    await BaseUnitTest.setupUnit();
  });

  group('a household', () {
    test('has them, with the epoch beside the field, not the one in it', () {
      expect(Household.fromMap('h', _stored).usualWeeks, _saved);
    });

    test('keeps the epoch when the weeks are gone or damaged', () {
      for (final raw in [null, 'x']) {
        final household = Household.fromMap('h', {
          'usualWeeks': raw,
          'usualWeeksEpoch': 3,
        });
        expect(household.usualWeeks, const SavedUsualWeeks(epoch: 3));
      }
      expect(Household.fromMap('h', const {}).usualWeeks, SavedUsualWeeks.none);
    });

    test('keeps them through a change and writes them in no other save', () {
      final household = Household.fromMap('h', _stored);
      expect(household.copyWith(name: 'Hemma').usualWeeks, _saved);
      expect(
        {...household.toFirestore().keys, ...household.toJson().keys},
        isNot(anyElement(startsWith('usualWeeks'))),
      );
    });
  });

  group('an account', () {
    test(
      'has them from the settings, and no profile save writes them',
      () async {
        final fs = FakeFirebaseFirestore();
        final repo = FirebaseUserRepository(
          firestore: fs,
          authRepository: FakeAuthRepository()
            ..setAuthState(
              user: FakeUser(uid: _me),
              userId: _me,
              isAuthenticated: true,
            ),
          functions: _MockFunctions(),
        );
        await fs
            .doc('public_profiles/$_me')
            .set(
              UserProfile(
                uid: _me,
                displayName: 'Malin',
                email: 'malin@example.com',
                joinedAt: DateTime.utc(2026),
                lastActiveAt: DateTime.utc(2026),
              ).toFirestore(),
            );
        await fs.doc('users/$_me/settings/preferences').set(_stored);

        final profile = (await repo.fetchProfile(_me))!;

        expect(profile.usualWeeks, _saved);
        expect(profile.copyWith(displayName: 'M').usualWeeks, _saved);
        for (final written in [
          profile.toFirestore(),
          profile.toFirestoreEditable(),
          profile.toPrivateSettings(),
          profile.toJson(),
        ]) {
          expect(written.keys, isNot(anyElement(startsWith('usualWeeks'))));
        }
      },
    );
  });
}
