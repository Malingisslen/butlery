/// H-56/H-57/H-82: who in a household a choice on its shared week is made
/// for, and the read that finds out without a save ever waiting for it.
library;

import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/diner_profile.dart';
import 'package:butlery/models/household_allergen_share.dart';
import 'package:butlery/models/family_rating.dart' show HouseholdMemberType;
import 'package:butlery/models/household_roster_member.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/repositories/interfaces/diner_profile_repository.dart';
import 'package:butlery/repositories/interfaces/household_allergen_share_repository.dart';
import 'package:butlery/services/family/household_links.dart';
import 'package:butlery/services/family/household_roster_service.dart';
import 'package:butlery/viewmodels/menu/household_choice_sources.dart';

class _MockDiners extends Mock implements DinerProfileRepository {}

class _MockShares extends Mock implements HouseholdAllergenShareRepository {}

class _MockRoster extends Mock implements HouseholdRosterService {}

const _hh = 'hh1';
const _me = 'user-me';
const _elsa = 'user-elsa';
const _erik = 'user-erik';

HouseholdAllergenShare _share(
  String userId, {
  String version = 'v3',
  Set<String> allergens = const {},
  Set<String> diets = const {},
  bool consent = true,
}) => HouseholdAllergenShare(
  householdId: _hh,
  userId: userId,
  trackedAllergens: allergens,
  trackedDietary: diets,
  includeUnknownInMenu: false,
  consentGranted: consent,
  consentVersion: version,
  consentGrantedAt: DateTime(2026, 12, 1),
  updatedAt: DateTime(2026, 12, 1),
);

DinerProfile _diner(
  String name, {
  Set<String>? allergens,
  Set<String> diets = const {},
}) => DinerProfile(
  id: 'd-$name',
  householdId: _hh,
  name: name,
  ageBand: DinerAgeBand.child,
  createdBy: _me,
  allergenPreferences: allergens == null
      ? null
      : UserAllergenPreferences(
          trackedAllergens: allergens,
          trackedDietary: diets,
        ),
);

HouseholdChoiceSnapshot _snap({
  List<DinerProfile> diners = const [],
  List<HouseholdAllergenShare> shares = const [],
  Map<String, String> names = const {},
  DateTime? readAt,
}) => HouseholdChoiceSnapshot.of(
  diners: diners,
  shares: shares,
  userId: _me,
  names: names,
  readAt: readAt,
);

void main() {
  group('HouseholdChoiceSnapshot.of', () {
    test('a v3 share of another member is named when the name is known', () {
      final who = _snap(
        shares: [
          _share(_elsa, allergens: {'mjölk'}),
        ],
        names: {_elsa: 'Elsa'},
      ).whoFor('mjölk')!;
      expect(who.names, ['Elsa']);
      expect(who.self, isFalse);
      expect(who.unnamed, 0);
    });

    test('a v3 share whose name was not read counts as an unnamed person', () {
      final who = _snap(
        shares: [
          _share(_elsa, allergens: {'mjölk'}),
        ],
      ).whoFor('mjölk')!;
      expect(who.names, isEmpty);
      expect(who.unnamed, 1);
    });

    test(
      'a v1 or v2 share is never shown by name, even if a name is known',
      () {
        for (final version in ['v1', 'v2']) {
          final who = _snap(
            shares: [
              _share(_elsa, version: version, allergens: {'mjölk'}),
            ],
            names: {_elsa: 'Elsa'},
          ).whoFor('mjölk')!;
          expect(who.names, isEmpty, reason: version);
          expect(who.unnamed, 1, reason: version);
        }
      },
    );

    test('a share without valid consent causes no choice', () {
      final snap = _snap(
        shares: [
          _share(_elsa, allergens: {'mjölk'}, consent: false),
        ],
      );
      expect(snap.whoFor('mjölk'), isNull);
      expect(snap.avoided.trackedAllergens, isEmpty);
    });

    test('the signed-in member\'s own share is "self", never named', () {
      final who = _snap(
        shares: [
          _share(_me, allergens: {'mjölk'}),
        ],
        names: {_me: 'Malin'},
      ).whoFor('mjölk')!;
      expect(who.self, isTrue);
      expect(who.names, isEmpty);
      expect(who.unnamed, 0);
    });

    test('a diner with allergen preferences is a source under its name', () {
      final who = _snap(
        diners: [
          _diner('Maja', allergens: {'ägg'}),
        ],
      ).whoFor('ägg')!;
      expect(who.names, ['Maja']);
    });

    test('a diner with no preferences is no source', () {
      final snap = _snap(diners: [_diner('Maja')]);
      expect(snap.sources, isEmpty);
      expect(snap.whoFor('ägg'), isNull);
    });

    test('whoFor is null when no source avoids the key or no key is given', () {
      final snap = _snap(
        shares: [
          _share(_me, allergens: {'mjölk'}),
        ],
      );
      expect(snap.whoFor('ägg'), isNull);
      expect(snap.whoFor(null), isNull);
    });

    test('a diet counts like an allergen for who it is for', () {
      final who = _snap(
        diners: [
          _diner('Maja', allergens: const {}, diets: {'vegansk'}),
        ],
      ).whoFor('vegansk')!;
      expect(who.names, ['Maja']);
    });

    test('several sources avoiding one key are all counted', () {
      final who = _snap(
        shares: [
          _share(_me, allergens: {'mjölk'}),
          _share(_elsa, allergens: {'mjölk'}),
          _share(_erik, version: 'v2', allergens: {'mjölk'}),
        ],
        diners: [
          _diner('Maja', allergens: {'mjölk'}),
          _diner('Ola', allergens: {'ägg'}),
        ],
        names: {_elsa: 'Elsa'},
      ).whoFor('mjölk')!;
      expect(who.self, isTrue);
      expect(who.names, ['Elsa', 'Maja']);
      expect(who.unnamed, 1);
    });

    test('a nameless diner is counted as unnamed', () {
      final who = _snap(
        diners: [
          _diner('  ', allergens: {'ägg'}),
        ],
      ).whoFor('ägg')!;
      expect(who.names, isEmpty);
      expect(who.unnamed, 1);
    });
  });

  group('avoided', () {
    final snap = _snap(
      shares: [
        _share(_me, allergens: {'mjölk'}, diets: {'vegetarisk'}),
      ],
      diners: [
        _diner('Maja', allergens: {'ägg', 'mjölk'}, diets: {'vegansk'}),
      ],
    );

    test('are the union over every source, allergens and diets', () {
      expect(snap.avoided.trackedAllergens, {'mjölk', 'ägg'});
      expect(snap.avoided.trackedDietary, {'vegetarisk', 'vegansk'});
    });

    test('are empty with no source', () {
      final none = _snap();
      expect(none.avoided.trackedAllergens, isEmpty);
      expect(none.avoided.trackedDietary, isEmpty);
    });
  });

  group('isFresh', () {
    final readAt = DateTime(2026, 12, 20, 12);

    test('is false for a snapshot built in memory', () {
      expect(_snap().isFresh, isFalse);
    });

    test('holds up to the ttl and not a moment past it', () {
      final snap = _snap(readAt: readAt);
      withClock(Clock.fixed(readAt.add(HouseholdChoiceSources.ttl)), () {
        expect(snap.isFresh, isTrue);
      });
      withClock(
        Clock.fixed(
          readAt.add(HouseholdChoiceSources.ttl + const Duration(seconds: 1)),
        ),
        () => expect(snap.isFresh, isFalse),
      );
    });
  });

  group('HouseholdChoiceSources', () {
    late _MockDiners diners;
    late _MockShares shares;
    late _MockRoster roster;
    late List<String> namesAsked;
    late HouseholdChoiceSources sources;
    var rosterWired = true;

    HouseholdLinks links() => HouseholdLinks(
      featureFlags: () => null,
      households: () => null,
      dinerProfiles: () => diners,
      roster: () => rosterWired ? roster : null,
      householdService: () => null,
      allergenShares: () => shares,
      currentUserId: () => _me,
    );

    setUp(() {
      diners = _MockDiners();
      shares = _MockShares();
      roster = _MockRoster();
      namesAsked = [];
      rosterWired = true;
      when(() => diners.getByHousehold(_hh)).thenAnswer(
        (_) async => [
          _diner('Maja', allergens: {'ägg'}),
        ],
      );
      when(() => shares.getByHousehold(_hh)).thenAnswer(
        (_) async => [
          _share(_me, allergens: {'mjölk'}),
        ],
      );
      sources = HouseholdChoiceSources(
        links: links,
        namesFor: (id) async {
          namesAsked.add(id);
          return {_elsa: 'Elsa'};
        },
      );
    });

    test('latest is null before any read, then the snapshot read', () async {
      expect(sources.latest(_hh), isNull);
      final snap = await sources.ensure(_hh);
      expect(snap, isNotNull);
      expect(identical(sources.latest(_hh), snap), isTrue);
      expect(snap!.whoFor('ägg')!.names, ['Maja']);
      expect(snap.whoFor('mjölk')!.self, isTrue);
      expect(snap.isFresh, isTrue);
    });

    test('reads each reader once per household within the ttl', () async {
      final first = await sources.ensure(_hh);
      final second = await sources.ensure(_hh);
      expect(identical(first, second), isTrue);
      verify(() => diners.getByHousehold(_hh)).called(1);
      verify(() => shares.getByHousehold(_hh)).called(1);
    });

    test('two callers at once share one read', () async {
      final both = await Future.wait([
        sources.ensure(_hh),
        sources.ensure(_hh),
      ]);
      expect(identical(both[0], both[1]), isTrue);
      verify(() => diners.getByHousehold(_hh)).called(1);
    });

    test('a read that began first never replaces a later one', () async {
      final asked = <Completer<List<DinerProfile>>>[];
      when(() => diners.getByHousehold(_hh)).thenAnswer((_) {
        final answer = Completer<List<DinerProfile>>();
        asked.add(answer);
        return answer.future;
      });
      final ordinary = sources.ensure(_hh);
      final fresh = sources.ensure(_hh, fresh: true);
      final waiting = sources.ensure(_hh);
      expect(asked, hasLength(2));

      asked[1].complete([
        _diner('Maja', allergens: {'ägg', 'gluten'}),
      ]);
      final newest = await fresh;
      asked[0].complete([
        _diner('Maja', allergens: {'ägg'}),
      ]);

      expect(await ordinary, same(newest));
      expect(await waiting, same(newest));
      expect(sources.latest(_hh), same(newest));
    });

    test('an ordinary read makes its own when the fresh one it waited for '
        'fails', () async {
      var calls = 0;
      when(() => diners.getByHousehold(_hh)).thenAnswer((_) async {
        if (++calls == 1) throw StateError('x');
        return [
          _diner('Maja', allergens: {'ägg'}),
        ];
      });
      final fresh = sources.ensure(_hh, fresh: true);
      final ordinary = sources.ensure(_hh);
      expect(await fresh, isNull);
      expect((await ordinary)!.whoFor('ägg')!.names, ['Maja']);
    });

    test('reads again once the ttl has passed', () async {
      final start = DateTime(2026, 12, 20, 12);
      final first = await withClock(
        Clock.fixed(start),
        () => sources.ensure(_hh),
      );
      final within = await withClock(
        Clock.fixed(start.add(HouseholdChoiceSources.ttl)),
        () => sources.ensure(_hh),
      );
      expect(identical(within, first), isTrue);
      final later = await withClock(
        Clock.fixed(
          start.add(HouseholdChoiceSources.ttl + const Duration(seconds: 1)),
        ),
        () => sources.ensure(_hh),
      );
      expect(identical(later, first), isFalse);
      expect(
        later!.readAt,
        start.add(HouseholdChoiceSources.ttl + const Duration(seconds: 1)),
      );
      verify(() => diners.getByHousehold(_hh)).called(2);
    });

    test('a failed read gives null and keeps the last good snapshot', () async {
      final start = DateTime(2026, 12, 20, 12);
      final good = await withClock(
        Clock.fixed(start),
        () => sources.ensure(_hh),
      );
      when(
        () => shares.getByHousehold(_hh),
      ).thenAnswer((_) => Future<List<HouseholdAllergenShare>>.error('boom'));

      final failed = await withClock(
        Clock.fixed(start.add(const Duration(hours: 1))),
        () => sources.ensure(_hh),
      );

      expect(failed, isNull);
      expect(identical(sources.latest(_hh), good), isTrue);
    });

    test('a failed first read leaves nothing to show', () async {
      when(
        () => diners.getByHousehold(_hh),
      ).thenAnswer((_) => Future<List<DinerProfile>>.error('boom'));
      expect(await sources.ensure(_hh), isNull);
      expect(sources.latest(_hh), isNull);
    });

    test('a reader that is not wired gives null', () async {
      final unwired = HouseholdChoiceSources(
        links: () => HouseholdLinks(
          featureFlags: () => null,
          households: () => null,
          dinerProfiles: () => null,
          roster: () => null,
          householdService: () => null,
          allergenShares: () => shares,
          currentUserId: () => _me,
        ),
      );
      expect(await unwired.ensure(_hh), isNull);
    });

    test(
      'names are read only when a v3 share of another member exists',
      () async {
        await sources.ensure(_hh);
        expect(namesAsked, isEmpty);

        when(() => shares.getByHousehold(_hh)).thenAnswer(
          (_) async => [
            _share(_me, allergens: {'mjölk'}),
            _share(_elsa, version: 'v2', allergens: {'ägg'}),
          ],
        );
        final other = HouseholdChoiceSources(
          links: links,
          namesFor: (id) async {
            namesAsked.add(id);
            return {_elsa: 'Elsa'};
          },
        );
        await other.ensure(_hh);
        expect(namesAsked, isEmpty);

        when(() => shares.getByHousehold(_hh)).thenAnswer(
          (_) async => [
            _share(_me, allergens: {'mjölk'}),
            _share(_elsa, allergens: {'ägg'}),
          ],
        );
        final named = HouseholdChoiceSources(
          links: links,
          namesFor: (id) async {
            namesAsked.add(id);
            return {_elsa: 'Elsa'};
          },
        );
        final snap = await named.ensure(_hh);
        expect(namesAsked, [_hh]);
        expect(snap!.whoFor('ägg')!.names, [
          'Elsa',
          'Maja',
        ]);
      },
    );

    test(
      'without a namesFor the roster gives the names of account holders',
      () async {
        when(() => shares.getByHousehold(_hh)).thenAnswer(
          (_) async => [
            _share(_elsa, allergens: {'ägg'}),
          ],
        );
        when(() => roster.tryGetRoster(_hh)).thenAnswer(
          (_) async => const [
            HouseholdRosterMember(
              memberId: _elsa,
              type: HouseholdMemberType.user,
              displayName: 'Elsa',
              isMinor: false,
            ),
            HouseholdRosterMember(
              memberId: 'd-Maja',
              type: HouseholdMemberType.profile,
              displayName: 'Maja',
              isMinor: true,
            ),
          ],
        );
        final viaRoster = HouseholdChoiceSources(links: links);
        final snap = await viaRoster.ensure(_hh);
        expect(snap!.whoFor('ägg')!.names, [
          'Elsa',
          'Maja',
        ]);
      },
    );

    test('an unreadable roster leaves a named sharer unnamed', () async {
      when(() => shares.getByHousehold(_hh)).thenAnswer(
        (_) async => [
          _share(_elsa, allergens: {'ägg'}),
        ],
      );
      when(() => roster.tryGetRoster(_hh)).thenAnswer((_) async => null);
      final snap = await HouseholdChoiceSources(links: links).ensure(_hh);
      final who = snap!.whoFor('ägg')!;
      expect(who.names, ['Maja']); // the diner from setUp, never the sharer
      expect(who.unnamed, 1);
    });
  });
}
