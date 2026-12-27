/// BUT-2488 del 5: who may get a swap on their own portion, as read from the
/// household. A failed read answers null, which nobody may take for safe.
library;

import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/diner_profile.dart';
import 'package:butlery/models/family_rating.dart' show HouseholdMemberType;
import 'package:butlery/models/household.dart';
import 'package:butlery/models/household_allergen_share.dart';
import 'package:butlery/models/household_roster_member.dart';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/repositories/interfaces/diner_profile_repository.dart';
import 'package:butlery/repositories/interfaces/household_allergen_share_repository.dart';
import 'package:butlery/repositories/interfaces/household_repository.dart';
import 'package:butlery/services/family/household_links.dart';
import 'package:butlery/services/family/household_roster_service.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/household_service.dart';
import 'package:butlery/services/menu/dish_portions.dart';
import 'package:butlery/viewmodels/menu/portion_household_reader.dart';

class _Flags extends Mock implements FeatureFlagService {}

class _Households extends Mock implements HouseholdRepository {}

class _Diners extends Mock implements DinerProfileRepository {}

class _Roster extends Mock implements HouseholdRosterService {}

class _Service extends Mock implements HouseholdService {}

class _Shares extends Mock implements HouseholdAllergenShareRepository {}

const _hh = 'hh1';
const _me = 'me';
const _erik = 'erik';
const _milk = UserAllergenPreferences(
  trackedAllergens: {'mjölk'},
  trackedDietary: {},
);

const _milkSwap = EntryVariant(
  ingredientIndex: 0,
  lineHash: 'aaaaaaaaaaaaaaaa',
  chosen: 'havregrädde',
  kind: EntryVariantKind.portionSwap,
  reasonKey: 'mjölk',
);

WeeklyMenuPlan _week(List<EntryVariant> variants) =>
    WeeklyMenuPlan.emptyHousehold(
      householdId: _hh,
      date: DateTime(2026, 12, 21),
    ).copyWith(
      entries: [
        WeeklyMenuPlanEntry(
          id: 'e',
          day: DayOfWeek.mon,
          slot: MealSlot.middag,
          recipeId: 'r',
          recipeTitle: 'r',
          variants: variants,
        ),
      ],
    );

void main() {
  late _Households households;
  late _Diners diners;
  late _Roster roster;
  late _Service service;
  late _Shares shares;
  late _Flags flags;
  UserAllergenPreferences? own;
  var signedIn = _me;

  setUpAll(() => registerFallbackValue(<String>{}));

  Household home(MealFit fit) => Household(
    id: _hh,
    name: 'Hemma',
    mealFit: fit,
    members: [
      for (final id in [_me, _erik])
        HouseholdMember(
          userId: id,
          permission: SharedListPermission.admin,
          addedAt: DateTime(2026),
        ),
    ],
    createdBy: _me,
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  );

  void setting(MealFit fit) {
    when(() => households.getForUser(_me)).thenAnswer((_) async => [home(fit)]);
    when(
      () => households.getActiveForUser(_me),
    ).thenAnswer((_) async => home(fit));
  }

  HouseholdAllergenShare share(
    String id, {
    Set<String> allergens = const {'mjölk'},
    String version = 'v3',
  }) => HouseholdAllergenShare(
    householdId: _hh,
    userId: id,
    trackedAllergens: allergens,
    trackedDietary: const {},
    includeUnknownInMenu: false,
    consentGranted: true,
    consentVersion: version,
    consentGrantedAt: DateTime(2026, 12),
    updatedAt: DateTime(2026, 12),
  );

  setUp(() {
    own = null;
    signedIn = _me;
    households = _Households();
    diners = _Diners();
    roster = _Roster();
    service = _Service();
    shares = _Shares();
    flags = _Flags();
    setting(MealFit.personSwap);
    when(
      () => flags.isEnabled(FeatureFlags.enablePortionSwaps),
    ).thenReturn(true);
    when(() => diners.getByHousehold(_hh)).thenAnswer(
      (_) async => [
        DinerProfile(
          id: 'd-elsa',
          householdId: _hh,
          name: 'Elsa',
          ageBand: DinerAgeBand.child,
          createdBy: _me,
          allergenPreferences: _milk,
        ),
      ],
    );
    when(() => shares.getByHousehold(_hh)).thenAnswer((_) async => []);
    const people = <HouseholdRosterMember>[
      HouseholdRosterMember(
        memberId: _erik,
        type: HouseholdMemberType.user,
        displayName: 'Erik',
        isMinor: false,
      ),
      HouseholdRosterMember(
        memberId: 'd-elsa',
        type: HouseholdMemberType.profile,
        displayName: 'Elsa',
        isMinor: true,
        allergenPreferences: _milk,
      ),
    ];
    when(() => roster.tryGetRoster(any())).thenAnswer((_) async => people);
    when(() => roster.getRoster(any())).thenAnswer((_) async => people);
    when(() => service.getHouseholdMemberIds()).thenReturn([_me, _erik]);
    when(() => service.allergenPreferencesByMember(any())).thenAnswer(
      (i) async => {
        for (final id in i.positionalArguments.first as Set<String>)
          id: UserAllergenPreferences.none,
      },
    );
  });

  PortionHouseholdReader reader() => PortionHouseholdReader(
    ownProfile: () => own == null
        ? null
        : UserProfile(
            uid: _me,
            displayName: 'Jag',
            email: 'a@b.se',
            joinedAt: DateTime(2026),
            lastActiveAt: DateTime(2026),
            allergenPreferences: own,
          ),
    links: () => HouseholdLinks(
      featureFlags: () => flags,
      households: () => households,
      dinerProfiles: () => diners,
      roster: () => roster,
      householdService: () => service,
      allergenShares: () => shares,
      currentUserId: () => signedIn,
    ),
  );

  test('who has a need, and everyone at the table', () async {
    when(
      () => shares.getByHousehold(_hh),
    ).thenAnswer((_) async => [share(_erik)]);
    final read = (await reader().read(_hh))!;
    expect(read.on, isTrue);
    expect(
      {for (final e in read.eaters) e.memberId: e.name},
      {'d-elsa': 'Elsa', _erik: 'Erik'},
    );
    expect(read.people.keys, {_me, _erik, 'd-elsa'});
  });

  test('another account on the phone is told whose need is its own', () async {
    when(
      () => shares.getByHousehold(_hh),
    ).thenAnswer((_) async => [share(_erik), share(_me)]);
    when(
      () => households.getForUser(_erik),
    ).thenAnswer((_) async => [home(MealFit.personSwap)]);
    when(
      () => households.getActiveForUser(_erik),
    ).thenAnswer((_) async => home(MealFit.personSwap));
    final reads = reader();
    Future<Iterable<String>> mine() async => (await reads.read(
      _hh,
    ))!.eaters.where((e) => e.isSelf).map((e) => e.memberId);
    expect(await mine(), [_me]);
    signedIn = _erik;
    expect(await mine(), [_erik]);
  });

  test('an older share gives a swap without a name', () async {
    when(
      () => shares.getByHousehold(_hh),
    ).thenAnswer((_) async => [share(_erik, version: 'v2')]);
    final erik = (await reader().read(
      _hh,
    ))!.eaters.singleWhere((e) => e.memberId == _erik);
    expect(erik.name, isNull);
  });

  test('one who shares nothing that says what they avoid gets none', () async {
    when(
      () => shares.getByHousehold(_hh),
    ).thenAnswer((_) async => [share(_erik, allergens: {})]);
    expect((await reader().read(_hh))!.eaters.map((e) => e.memberId), [
      'd-elsa',
    ]);
  });

  test('the own list counts on the own week only', () async {
    own = _milk;
    final reads = reader();
    expect((await reads.read(null))!.eaters.where((e) => e.isSelf), isNotEmpty);
    expect((await reads.read(_hh))!.eaters.where((e) => e.isSelf), isEmpty);
  });

  test('with the setting off nobody is read, unless the week has such a swap, '
      'and then nobody gets one', () async {
    setting(MealFit.allFit);
    final reads = reader();
    final off = (await reads.read(_hh))!;
    expect(off.on, isFalse);
    expect(off.readAt, isNull);
    verifyNever(() => diners.getByHousehold(any()));
    final carries = (await reads.read(_hh, carries: true))!;
    expect(carries.on, isFalse);
    expect(carries.explains('mjölk'), isTrue);
    expect(carries.explains('gluten'), isFalse);
  });

  test('a failed read is null, never an empty household', () async {
    when(() => roster.tryGetRoster(any())).thenAnswer((_) async => null);
    expect(await reader().read(_hh), isNull);
    when(() => roster.tryGetRoster(any())).thenAnswer((_) async => const []);
    expect(await reader().read(_hh), isNotNull);
    when(() => shares.getByHousehold(_hh)).thenThrow(StateError('x'));
    expect(await reader().read(_hh), isNull);
    when(() => shares.getByHousehold(_hh)).thenAnswer((_) async => []);
    when(() => diners.getByHousehold(_hh)).thenThrow(StateError('x'));
    expect(await reader().read(_hh), isNull);
    when(() => households.getForUser(_me)).thenThrow(StateError('x'));
    expect(await reader().read(_hh), isNull);
  });

  test('read once in five minutes, and again after a change', () async {
    final reads = reader();
    var now = DateTime(2026, 12, 20, 12);
    await withClock(Clock(() => now), () async {
      await reads.read(_hh);
      await reads.read(_hh);
      verify(() => diners.getByHousehold(_hh)).called(1);
      now = now.add(const Duration(minutes: 6));
      await reads.read(_hh);
      verify(() => diners.getByHousehold(_hh)).called(1);
      reads.invalidate();
      await reads.read(_hh);
      verify(() => diners.getByHousehold(_hh)).called(1);
    });
  });

  test('an allergen verdict reads the people again when the week has such a '
      'swap', () async {
    final reads = reader();
    await reads.forPlan(_week(const []));
    await reads.forPlan(_week(const []), fresh: true);
    await reads.forPlan(_week(const [_milkSwap]));
    verify(() => diners.getByHousehold(_hh)).called(1);

    when(() => diners.getByHousehold(_hh)).thenAnswer((_) async => []);
    final now = await reads.forPlan(_week(const [_milkSwap]), fresh: true);
    expect(now!.eaters, isEmpty);
    expect(reads.latest(_week(const []))!.eaters, isEmpty);
  });

  group('two reads at once', () {
    late List<Completer<List<DinerProfile>>> asked;

    DinerProfile elsa(Set<String> allergens) => DinerProfile(
      id: 'd-elsa',
      householdId: _hh,
      name: 'Elsa',
      ageBand: DinerAgeBand.child,
      createdBy: _me,
      allergenPreferences: UserAllergenPreferences(
        trackedAllergens: allergens,
        trackedDietary: const {},
      ),
    );

    setUp(() {
      asked = [];
      when(() => diners.getByHousehold(_hh)).thenAnswer((_) {
        final answer = Completer<List<DinerProfile>>();
        asked.add(answer);
        return answer.future;
      });
    });

    final swapped = _week(const [_milkSwap]);
    Set<String> needs(PortionHousehold? home) => home!.eaters.single.allergens;

    test('the one that began first never replaces the later one', () async {
      final reads = reader();
      final ordinary = reads.forPlan(swapped);
      await pumpEventQueue();
      final fresh = reads.forPlan(swapped, fresh: true);
      await pumpEventQueue();
      expect(asked, hasLength(2), reason: 'premise');

      asked[1].complete([
        elsa({'mjölk', 'gluten'}),
      ]);
      expect(needs(await fresh), {'mjölk', 'gluten'});
      asked[0].complete([
        elsa({'mjölk'}),
      ]);

      expect(needs(await ordinary), {'mjölk', 'gluten'});
      expect(needs(reads.latest(swapped)), {'mjölk', 'gluten'});
      expect(needs(await reads.forPlan(swapped)), {'mjölk', 'gluten'});
    });

    test('an ordinary one waits for a fresh one on its way', () async {
      final reads = reader();
      final fresh = reads.forPlan(swapped, fresh: true);
      final ordinary = reads.forPlan(swapped);
      await pumpEventQueue();
      expect(asked, hasLength(1));

      asked.single.complete([
        elsa({'gluten'}),
      ]);
      expect(await ordinary, same(await fresh));
    });

    test('and reads for itself when the fresh one fails', () async {
      final reads = reader();
      final fresh = reads.forPlan(swapped, fresh: true);
      final ordinary = reads.forPlan(swapped);
      await pumpEventQueue();
      asked.single.completeError(StateError('x'));

      expect(await fresh, isNull);
      await pumpEventQueue();
      expect(asked, hasLength(2));
      asked[1].complete([
        elsa({'mjölk'}),
      ]);
      expect(needs(await ordinary), {'mjölk'});
    });

    test('a fresh one that fails leaves what was read', () async {
      final reads = reader();
      final ordinary = reads.forPlan(swapped);
      await pumpEventQueue();
      asked.single.complete([
        elsa({'mjölk'}),
      ]);
      await ordinary;
      final fresh = reads.forPlan(swapped, fresh: true);
      await pumpEventQueue();
      asked[1].completeError(StateError('x'));

      expect(await fresh, isNull);
      expect(needs(reads.latest(swapped)), {'mjölk'});
    });

    test('one under way when the household changed is not kept', () async {
      final reads = reader();
      final ordinary = reads.forPlan(swapped);
      await pumpEventQueue();
      reads.invalidate();
      asked.single.complete([
        elsa({'mjölk'}),
      ]);
      await ordinary;
      expect(reads.latest(swapped), isNull);
    });

    test('a later answer without people does not stand in the way of who has '
        'the need', () async {
      setting(MealFit.allFit);
      final reads = reader();
      final carrying = reads.read(_hh, carries: true);
      await pumpEventQueue();
      expect((await reads.read(_hh))!.readAt, isNull);
      asked.single.complete([
        elsa({'mjölk'}),
      ]);
      await carrying;
      expect(reads.latest(swapped)!.explains('mjölk'), isTrue);
    });

    test('an answer from before the setting went off never turns it on '
        'again', () async {
      final reads = reader();
      final carrying = reads.read(_hh, carries: true);
      await pumpEventQueue();
      setting(MealFit.allFit);
      expect((await reads.read(_hh))!.on, isFalse);
      asked.single.complete([
        elsa({'mjölk'}),
      ]);
      expect((await carrying)!.on, isFalse);
      expect(reads.latest(swapped)!.on, isFalse);
    });
  });

  test('a household that is not in the answer takes no swap away', () async {
    when(() => households.getForUser(_me)).thenAnswer((_) async => const []);
    expect(await reader().read(_hh, carries: true), isNull);
    when(
      () => households.getActiveForUser(_me),
    ).thenAnswer((_) async => null);
    final own = (await reader().read(null, carries: true))!;
    expect(own.on, isFalse);
    expect(own.readAt, isNull);
  });

  test('not read at all while the feature is off and the week holds no such '
      'swap', () async {
    when(
      () => flags.isEnabled(FeatureFlags.enablePortionSwaps),
    ).thenReturn(false);
    final reads = reader();
    expect((await reads.forPlan(_week(const [])))!.on, isFalse);
    verifyNever(() => households.getForUser(any()));
    await reads.forPlan(_week(const [_milkSwap]));
    verify(() => households.getForUser(_me)).called(greaterThan(0));
  });
}
