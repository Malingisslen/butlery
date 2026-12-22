import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/models/user_profile.dart';

void main() {
  group('UserAllergenPreferences.fromFirestore', () {
    test('normalizes ASCII allergen keys to Swedish characters', () {
      final data = {
        'trackedAllergens': ['gluten', 'mjolk', 'notter', 'agg'],
        'trackedDietary': ['vegetarisk'],
      };

      final prefs = UserAllergenPreferences.fromFirestore(data);

      expect(prefs.trackedAllergens, contains('mjölk'));
      expect(prefs.trackedAllergens, contains('nötter'));
      expect(prefs.trackedAllergens, contains('ägg'));
      expect(prefs.trackedAllergens, contains('gluten'));
      expect(prefs.trackedAllergens, isNot(contains('mjolk')));
      expect(prefs.trackedAllergens, isNot(contains('notter')));
      expect(prefs.trackedAllergens, isNot(contains('agg')));
    });

    test('normalizes all known ASCII keys', () {
      final data = {
        'trackedAllergens': [
          'tradnotter',
          'kraftdjur',
          'blotdjur',
          'kott',
          'flask',
          'notkott',
        ],
        'trackedDietary': <String>[],
      };

      final prefs = UserAllergenPreferences.fromFirestore(data);

      expect(prefs.trackedAllergens, contains('trädnötter'));
      expect(prefs.trackedAllergens, contains('kräftdjur'));
      expect(prefs.trackedAllergens, contains('blötdjur'));
      expect(prefs.trackedAllergens, contains('kött'));
      expect(prefs.trackedAllergens, contains('fläsk'));
      expect(prefs.trackedAllergens, contains('nötkött'));
    });

    test('preserves already-correct Swedish keys', () {
      final data = {
        'trackedAllergens': ['mjölk', 'nötter', 'ägg', 'gluten'],
        'trackedDietary': ['vegansk'],
      };

      final prefs = UserAllergenPreferences.fromFirestore(data);

      expect(prefs.trackedAllergens, {'mjölk', 'nötter', 'ägg', 'gluten'});
    });

    test('deduplicates when both ASCII and Swedish keys present', () {
      final data = {
        'trackedAllergens': ['mjolk', 'mjölk', 'agg', 'ägg'],
        'trackedDietary': <String>[],
      };

      final prefs = UserAllergenPreferences.fromFirestore(data);

      expect(prefs.trackedAllergens, {'mjölk', 'ägg'});
    });

    test('returns defaults when data is null', () {
      final prefs = UserAllergenPreferences.fromFirestore(null);

      expect(
        prefs.trackedAllergens,
        UserAllergenPreferences.defaults.trackedAllergens,
      );
    });

    test('does not alter dietary keys', () {
      final data = {
        'trackedAllergens': ['gluten'],
        'trackedDietary': ['vegetarisk', 'vegansk'],
      };

      final prefs = UserAllergenPreferences.fromFirestore(data);

      expect(prefs.trackedDietary, {'vegetarisk', 'vegansk'});
    });
  });

  group(
    'includeUnknownInMenu default (Malin 2026-10-30: ON, unchecked recipes are marked)',
    () {
      const withAllergy = UserAllergenPreferences(
        trackedAllergens: {'nötter'},
        trackedDietary: {},
      );
      const dietOnly = UserAllergenPreferences(
        trackedAllergens: {},
        trackedDietary: {'vegansk'},
      );
      const nothing = UserAllergenPreferences(
        trackedAllergens: {},
        trackedDietary: {},
      );

      test('undecided and tracking an allergen reads true', () {
        expect(withAllergy.includeUnknownInMenu, isTrue);
        expect(withAllergy.includeUnknownInMenuChoice, isNull);
      });

      test('undecided with only a diet, or nothing at all, reads true', () {
        expect(dietOnly.includeUnknownInMenu, isTrue);
        expect(nothing.includeUnknownInMenu, isTrue);
      });

      test('an explicit answer wins over the derived default, both ways', () {
        expect(
          withAllergy
              .copyWith(includeUnknownInMenu: false)
              .includeUnknownInMenu,
          isFalse,
        );
        expect(
          nothing.copyWith(includeUnknownInMenu: false).includeUnknownInMenu,
          isFalse,
        );
      });

      test(
        'ticking an allergen leaves an undecided switch on and undecided',
        () {
          final ticked = nothing.trackAllergen('gluten');
          expect(ticked.includeUnknownInMenuChoice, isNull);
          expect(ticked.includeUnknownInMenu, isTrue);
        },
      );

      test('a stored "no" survives ticking and unticking allergens', () {
        final declined = nothing.copyWith(includeUnknownInMenu: false);
        final ticked = declined.trackAllergen('gluten');
        expect(ticked.includeUnknownInMenu, isFalse);
        expect(ticked.untrackAllergen('gluten').includeUnknownInMenu, isFalse);
      });

      test('defaults are undecided and, tracking allergens, read true', () {
        expect(UserAllergenPreferences.defaults.trackedAllergens, isNotEmpty);
        expect(
          UserAllergenPreferences.defaults.includeUnknownInMenuChoice,
          isNull,
        );
        expect(UserAllergenPreferences.defaults.includeUnknownInMenu, isTrue);
      });

      test('fromFirestore keeps a stored bool and treats anything else as '
          'undecided', () {
        Map<String, dynamic> doc(Object? value) => {
          'trackedAllergens': ['gluten'],
          'trackedDietary': <String>[],
          if (value != 'ABSENT') 'includeUnknownInMenu': value,
        };

        expect(
          UserAllergenPreferences.fromFirestore(doc(true)).includeUnknownInMenu,
          isTrue,
        );
        expect(
          UserAllergenPreferences.fromFirestore(
            doc(false),
          ).includeUnknownInMenuChoice,
          isFalse,
        );
        expect(
          UserAllergenPreferences.fromFirestore(
            doc(null),
          ).includeUnknownInMenuChoice,
          isNull,
        );
        expect(
          UserAllergenPreferences.fromFirestore(
            doc('true'),
          ).includeUnknownInMenuChoice,
          isNull,
        );
        expect(
          UserAllergenPreferences.fromFirestore(
            doc('ABSENT'),
          ).includeUnknownInMenu,
          isTrue,
        );
      });

      test('toFirestore writes the raw answer, null included, so a merge write '
          'clears an earlier explicit one', () {
        expect(withAllergy.toFirestore()['includeUnknownInMenu'], isNull);
        expect(
          withAllergy.toFirestore().containsKey('includeUnknownInMenu'),
          isTrue,
        );
        expect(
          withAllergy
              .copyWith(includeUnknownInMenu: true)
              .toFirestore()['includeUnknownInMenu'],
          isTrue,
        );
      });

      test('equality and hashCode distinguish undecided from an explicit '
          'answer and match two undecided copies', () {
        final decided = withAllergy.copyWith(includeUnknownInMenu: false);
        expect(withAllergy, isNot(decided));
        // Non-const, so this is a different object and `==` has to compare.
        final twin = UserAllergenPreferences(
          trackedAllergens: {'nötter'},
          trackedDietary: {},
        );
        expect(withAllergy, twin);
        expect(withAllergy.hashCode, twin.hashCode);
      });
    },
  );

  group('own consent record (BUT-2569)', () {
    const list = UserAllergenPreferences(
      trackedAllergens: {'gluten'},
      trackedDietary: {},
    );
    final at = DateTime.utc(2026, 12, 21, 9, 30);

    test('survives the Firestore map and the JSON profile cache', () {
      final consented = list.withOwnConsent(at);

      final decoded = jsonDecode(jsonEncode(consented.toFirestore()));
      final back = UserAllergenPreferences.fromFirestore(
        decoded as Map<String, dynamic>,
      );

      expect(back.consentGrantedAt, at);
      expect(
        back.consentVersion,
        UserAllergenPreferences.currentConsentVersion,
      );
      expect(back.hasOwnConsent, isTrue);
      expect(back, consented);
    });

    test('is written as null to the own settings and omitted elsewhere', () {
      expect(list.toFirestore().containsKey('consentVersion'), isFalse);
      expect(list.toFirestore().containsKey('consentGrantedAt'), isFalse);

      final own = list.toOwnSettings();
      expect(own.containsKey('consentVersion'), isTrue);
      expect(own.containsKey('consentGrantedAt'), isTrue);
      expect(own['consentVersion'], isNull);
      expect(own['consentGrantedAt'], isNull);
    });

    test('toOwnSettings carries a set record through', () {
      final own = list.withOwnConsent(at).toOwnSettings();

      expect(own['consentVersion'], isNotNull);
      expect(own['consentGrantedAt'], at.toIso8601String());
    });

    test('consent is needed for a tracked list without a whole record', () {
      expect(list.needsOwnConsent, isTrue);
      expect(UserAllergenPreferences.none.needsOwnConsent, isFalse);
      expect(list.withOwnConsent(at).needsOwnConsent, isFalse);
      final undated = UserAllergenPreferences.fromFirestore(const {
        'trackedAllergens': ['gluten'],
        'consentVersion': 'v1',
        'consentGrantedAt': 'not a date',
      });
      expect(undated.needsOwnConsent, isTrue);
    });

    test('withoutChoices empties both lists and the record only', () {
      final cleared = const UserAllergenPreferences(
        trackedAllergens: {'gluten'},
        trackedDietary: {'vegansk'},
        showOnDetail: false,
        includeUnknownInMenu: false,
      ).withOwnConsent(at).withoutChoices();

      expect(cleared.hasAnyPreferences, isFalse);
      expect(cleared.hasOwnConsent, isFalse);
      expect(cleared.showOnDetail, isFalse);
      expect(cleared.includeUnknownInMenu, isFalse);
    });
  });

  group('reading the own settings (BUT-2569)', () {
    const unconsented = <String, dynamic>{
      'trackedAllergens': ['gluten'],
      'trackedDietary': ['vegansk'],
      'showOnDetail': false,
      'showCoverage': false,
      'includeUnknownInMenu': false,
    };
    const consented = <String, dynamic>{
      ...unconsented,
      'consentVersion': 'v1',
      'consentGrantedAt': '2026-12-21T09:30:00.000Z',
    };

    test('a list without a record reads as nothing chosen, display switches '
        'kept', () {
      final read = UserAllergenPreferences.fromOwnSettings(unconsented);

      expect(read.trackedAllergens, isEmpty);
      expect(read.trackedDietary, isEmpty);
      expect(read.showOnDetail, isFalse);
      expect(read.showCoverage, isFalse);
      expect(read.includeUnknownInMenu, isFalse);
    });

    test('a list with a record is read whole', () {
      final read = UserAllergenPreferences.fromOwnSettings(consented);

      expect(read.trackedAllergens, {'gluten'});
      expect(read.trackedDietary, {'vegansk'});
      expect(read.consentGrantedAt, DateTime.utc(2026, 12, 21, 9, 30));
    });

    for (final (name, decode) in [
      ('fromMap', (Map<String, dynamic> m) => UserProfile.fromMap('u1', m)),
      ('fromJson', UserProfile.fromJson),
    ]) {
      test('UserProfile.$name drops an unconsented list and keeps a consented '
          'one', () {
        final json = UserProfile(
          uid: 'u1',
          displayName: 'Test',
          email: 'test@example.com',
          joinedAt: DateTime(2026),
          lastActiveAt: DateTime(2026),
        ).toJson();

        final without = decode({...json, 'allergenPreferences': unconsented});
        final with_ = decode({...json, 'allergenPreferences': consented});

        expect(without.allergenPreferences!.hasAnyPreferences, isFalse);
        expect(with_.allergenPreferences!.trackedAllergens, {'gluten'});
      });
    }
  });
}
