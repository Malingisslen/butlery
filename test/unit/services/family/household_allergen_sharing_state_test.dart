// The read behind the household-allergen sharing switch. A null result hides
// the switch, so these tests pin which states hide it and which draw it, and
// in which position.
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/household.dart';
import 'package:butlery/models/household_allergen_share.dart';
import 'package:butlery/repositories/interfaces/household_allergen_share_repository.dart';
import 'package:butlery/repositories/interfaces/household_repository.dart';
import 'package:butlery/services/family/household_allergen_sharing_state.dart';
import 'package:butlery/services/family/household_links.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';

class _MockHouseholds extends Mock implements HouseholdRepository {}

class _MockShares extends Mock implements HouseholdAllergenShareRepository {}

class _MockFlags extends Mock implements FeatureFlagService {}

const _me = 'me';
const _hid = 'hh-1';

Household _household({int memberCount = 2}) => Household(
  id: _hid,
  name: Household.defaultName,
  members: [
    for (var i = 0; i < memberCount; i++)
      HouseholdMember(
        userId: i == 0 ? _me : 'member-$i',
        permission: SharedListPermission.edit,
        addedAt: DateTime.utc(2026, 1, 1),
      ),
  ],
  createdBy: _me,
  createdAt: DateTime.utc(2026, 1, 1),
  updatedAt: DateTime.utc(2026, 1, 1),
);

HouseholdAllergenShare _share({
  String version = HouseholdAllergenShare.currentConsentVersion,
}) => HouseholdAllergenShare(
  householdId: _hid,
  userId: _me,
  trackedAllergens: const {'ägg'},
  trackedDietary: const {},
  includeUnknownInMenu: true,
  consentGranted: true,
  consentVersion: version,
  consentGrantedAt: DateTime.utc(2026, 8, 12),
  updatedAt: DateTime.utc(2026, 8, 12),
);

void main() {
  late _MockHouseholds households;
  late _MockShares shares;
  late _MockFlags flags;

  setUp(() {
    households = _MockHouseholds();
    shares = _MockShares();
    flags = _MockFlags();
    when(() => flags.isEnabled(any())).thenReturn(false);
    when(
      () => flags.isEnabled(FeatureFlags.enableHouseholdAllergenSharing),
    ).thenReturn(true);
  });

  HouseholdLinks links({
    bool withFlags = true,
    bool withHouseholds = true,
    bool withShares = true,
    String? userId = _me,
  }) => HouseholdLinks(
    featureFlags: () => withFlags ? flags : null,
    households: () => withHouseholds ? households : null,
    dinerProfiles: () => null,
    roster: () => null,
    householdService: () => null,
    allergenShares: () => withShares ? shares : null,
    currentUserId: () => userId,
  );

  void stage({Household? household, HouseholdAllergenShare? own}) {
    when(
      () => households.getActiveForUser(_me),
    ).thenAnswer((_) async => household);
    when(() => shares.getOwn(_hid)).thenAnswer((_) async => own);
  }

  group('null — the switch stays hidden', () {
    test('when the feature is off, without reading anything', () async {
      when(
        () => flags.isEnabled(FeatureFlags.enableHouseholdAllergenSharing),
      ).thenReturn(false);
      stage(household: _household());

      expect(await resolveHouseholdAllergenSharingState(links()), isNull);
      verifyNever(() => households.getActiveForUser(any()));
    });

    test('when no flag service is registered', () async {
      stage(household: _household());

      expect(
        await resolveHouseholdAllergenSharingState(links(withFlags: false)),
        isNull,
      );
      verifyNever(() => households.getActiveForUser(any()));
    });

    for (final (name, built) in <(String, HouseholdLinks Function())>[
      ('no household repository', () => links(withHouseholds: false)),
      ('no share repository', () => links(withShares: false)),
      ('nobody signed in', () => links(userId: null)),
    ]) {
      test('when there is $name', () async {
        stage(household: _household(), own: _share());

        expect(await resolveHouseholdAllergenSharingState(built()), isNull);
        verifyNever(() => households.getActiveForUser(any()));
      });
    }

    test('when there is no household', () async {
      stage(household: null);

      expect(await resolveHouseholdAllergenSharingState(links()), isNull);
    });

    test('in a household of one with no share of their own', () async {
      stage(household: _household(memberCount: 1));

      expect(await resolveHouseholdAllergenSharingState(links()), isNull);
    });

    test('when the share cannot be read', () async {
      stage(household: _household());
      when(() => shares.getOwn(_hid)).thenThrow(StateError('unreadable'));

      expect(await resolveHouseholdAllergenSharingState(links()), isNull);
    });
  });

  group('a state — the switch is drawn', () {
    test('off, in a household with somebody else in it', () async {
      stage(household: _household());

      final state = await resolveHouseholdAllergenSharingState(links());

      expect(state?.householdId, _hid);
      expect(state?.isSharing, isFalse);
      expect(state?.needsRenewal, isFalse);
    });

    test('on, with a v3 share', () async {
      stage(
        household: _household(),
        own: _share(version: 'v3'),
      );

      final state = await resolveHouseholdAllergenSharingState(links());

      expect(state?.isSharing, isTrue);
      expect(state?.needsRenewal, isFalse);
    });

    for (final (name, allergens, noAllergies, unanswered) in const [
      ('an empty list and no answer', <String>{}, false, true),
      ('"no allergies" answered', <String>{}, true, false),
      ('a listed allergen', {'ägg'}, false, false),
    ]) {
      test('allergensUnanswered is $unanswered with $name', () async {
        stage(
          household: _household(),
          own: _share().copyWith(
            trackedAllergens: allergens,
            noAllergies: noAllergies,
          ),
        );

        final state = await resolveHouseholdAllergenSharingState(links());

        expect(state?.allergensUnanswered, unanswered);
      });
    }

    for (final version in const ['v1', 'v2']) {
      test('on and due for renewal, with a $version share', () async {
        stage(
          household: _household(),
          own: _share(version: version),
        );

        final state = await resolveHouseholdAllergenSharingState(links());

        expect(state?.isSharing, isTrue);
        expect(state?.needsRenewal, isTrue);
      });
    }

    test(
      'on in a household of one that HAS shared, so it can be withdrawn',
      () async {
        stage(household: _household(memberCount: 1), own: _share());

        final state = await resolveHouseholdAllergenSharingState(links());

        expect(state?.isSharing, isTrue);
      },
    );

    test('on, with no renewal, for a corrupt row of their own', () async {
      stage(household: _household(memberCount: 1));
      when(
        () => shares.getOwn(_hid),
      ).thenThrow(const FormatException('body disagrees with path'));

      final state = await resolveHouseholdAllergenSharingState(links());

      expect(state?.householdId, _hid);
      expect(state?.isSharing, isTrue);
      expect(state?.needsRenewal, isFalse);
    });
  });
}
