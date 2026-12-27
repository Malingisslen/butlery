// BUT-2764: when a confirmation warns that the children's diner profiles go
// with the last adult.

import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/diner_profile.dart';
import 'package:butlery/models/friend_category.dart';
import 'package:butlery/models/household.dart';
import 'package:butlery/services/family/child_profile_warning.dart';
import 'package:butlery/services/family/household_links.dart';

import '../../../infrastructure/helpers/child_warning_fixture.dart';

FriendCategory _group({String id = 'g1', bool isHousehold = true}) =>
    FriendCategory(
      id: id,
      name: 'Familjen',
      ownerId: 'erik',
      friendUserIds: const ['me', 'erik'],
      isHousehold: isHousehold,
    );

ChildProfileWarning _warning(
  ChildWarningFixture fixture, {
  bool online = true,
  String? userId = 'me',
}) => ChildProfileWarning(
  links: HouseholdLinks(
    featureFlags: () => null,
    households: () => fixture.households,
    dinerProfiles: () => fixture.diners,
    roster: () => null,
    householdService: () => null,
    allergenShares: () => null,
    currentUserId: () => userId,
  ),
  profiles: fixture.profiles,
  isOnline: () => online,
);

void main() {
  group('an adult on the way out', () {
    test('a child and another account member warns, per group and for the '
        'whole account', () async {
      final warning = _warning(ChildWarningFixture());
      expect(await warning.forAdultLeaving(_group()), isTrue);
      expect(await warning.forAdultLeaving(), isTrue);
    });

    test('alone in the household does not', () async {
      final fixture = ChildWarningFixture();
      when(() => fixture.households.getForUser(any())).thenAnswer(
        (_) async => [
          warningHousehold(members: const ['me']),
        ],
      );
      expect(await _warning(fixture).forAdultLeaving(_group()), isFalse);
      expect(await _warning(fixture).forAdultLeaving(), isFalse);
    });

    test('no child profile does not', () async {
      final warning = _warning(ChildWarningFixture(child: false));
      expect(await warning.forAdultLeaving(_group()), isFalse);
    });

    test('a teen\'s profile counts as a child\'s', () async {
      final fixture = ChildWarningFixture();
      when(
        () => fixture.diners.getByHousehold(any()),
      ).thenAnswer((_) async => [warningDiner(DinerAgeBand.teen)]);
      expect(await _warning(fixture).forAdultLeaving(_group()), isTrue);
    });

    test('a teen account is not warned on the way out', () async {
      final warning = _warning(ChildWarningFixture(adult: false));
      expect(await warning.forAdultLeaving(_group()), isFalse);
      expect(await warning.forAdultLeaving(), isFalse);
    });

    test('a group that is not the household reads nothing', () async {
      final fixture = ChildWarningFixture();
      expect(
        await _warning(
          fixture,
        ).forAdultLeaving(_group(isHousehold: false)),
        isFalse,
      );
      verifyNever(() => fixture.households.getForUser(any()));
    });

    test('a household of another group is not this one', () async {
      final warning = _warning(ChildWarningFixture());
      expect(await warning.forAdultLeaving(_group(id: 'g2')), isFalse);
    });

    test('in no household, as the server answers, does not', () async {
      final fixture = ChildWarningFixture();
      when(
        () => fixture.households.getForUser(any()),
      ).thenAnswer((_) async => <Household>[]);
      expect(await _warning(fixture).forAdultLeaving(), isFalse);
    });
  });

  group('what cannot be read warns', () {
    test('offline', () async {
      final warning = _warning(
        ChildWarningFixture(child: false),
        online: false,
      );
      expect(await warning.forAdultLeaving(_group()), isTrue);
    });

    test('a failed household read', () async {
      final fixture = ChildWarningFixture();
      when(
        () => fixture.households.getForUser(any()),
      ).thenThrow(StateError('unavailable'));
      expect(await _warning(fixture).forAdultLeaving(), isTrue);
    });

    test('an empty answer the device cannot vouch for', () async {
      final fixture = ChildWarningFixture();
      when(
        () => fixture.households.getForUser(any()),
      ).thenAnswer((_) async => <Household>[]);
      when(
        () => fixture.households.shareStanding(any()),
      ).thenThrow(StateError('cache only'));
      expect(await _warning(fixture).forAdultLeaving(), isTrue);
    });

    test('a failed profile read', () async {
      final fixture = ChildWarningFixture();
      when(
        () => fixture.diners.getByHousehold(any()),
      ).thenAnswer((_) async => throw StateError('denied'));
      expect(await _warning(fixture).forAdultLeaving(_group()), isTrue);
    });

    test('a read slower than two seconds', () {
      fakeAsync((async) {
        final fixture = ChildWarningFixture();
        when(
          () => fixture.households.getForUser(any()),
        ).thenAnswer((_) => Completer<List<Household>>().future);
        bool? answer;
        _warning(
          fixture,
        ).forAdultLeaving(_group()).then((v) => answer = v);
        async.elapse(const Duration(milliseconds: 1999));
        expect(answer, isNull);
        async.elapse(const Duration(milliseconds: 1));
        expect(answer, isTrue);
      });
    });
  });

  group('a minor acting on the household group', () {
    test('a child profile warns, also with nobody else in it', () async {
      final fixture = ChildWarningFixture(adult: false);
      when(() => fixture.households.getForUser(any())).thenAnswer(
        (_) async => [
          warningHousehold(members: const ['me']),
        ],
      );
      expect(await _warning(fixture).forMinorActingOn(_group()), isTrue);
    });

    test('no child profile does not', () async {
      final warning = _warning(
        ChildWarningFixture(adult: false, child: false),
      );
      expect(await warning.forMinorActingOn(_group()), isFalse);
    });

    test('an adult is not warned and nothing is read', () async {
      final fixture = ChildWarningFixture();
      expect(await _warning(fixture).forMinorActingOn(_group()), isFalse);
      verifyNever(() => fixture.households.getForUser(any()));
    });

    test('an unknown own age is not warned as a minor, but is warned on '
        'the way out', () async {
      final fixture = ChildWarningFixture();
      when(() => fixture.profiles.currentUserProfile).thenReturn(null);
      expect(await _warning(fixture).forMinorActingOn(_group()), isFalse);
      expect(await _warning(fixture).forAdultLeaving(_group()), isTrue);
      expect(await _warning(fixture).forAdultLeaving(), isTrue);
    });
  });
}
