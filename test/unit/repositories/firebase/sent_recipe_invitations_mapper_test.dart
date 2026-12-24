/// What the owner is told about their own invitations: who said yes, who has not
/// answered and how many each group invitation went to.
library;

import 'package:clock/clock.dart';
import 'package:cloud_firestore/cloud_firestore.dart' show Timestamp;
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/recipe/sent_recipe_invitations.dart';
import 'package:butlery/models/social_request.dart';
import 'package:butlery/repositories/firebase/sent_recipe_invitations_mapper.dart';

void main() {
  final now = DateTime.utc(2026, 12, 20, 12);
  DateTime day(int d) => DateTime.utc(2026, 12, d);

  // The model drops lapsed invitations by the clock at the time of asking.
  T atNow<T>(T Function() read) => withClock(Clock.fixed(now), read);

  SocialRequest named(
    String toUserId, {
    String? recipeId = 'r1',
    SocialRequestType type = SocialRequestType.recipeInvitation,
    int sentDay = 18,
    int expiresDay = 27,
  }) => SocialRequest(
    id: 'req-$toUserId-$recipeId',
    type: type,
    fromUserId: 'owner',
    toUserId: toUserId,
    recipeId: recipeId,
    sentAt: day(sentDay),
    expiresAt: day(expiresDay),
  );

  Map<String, SentRecipeInvitations> read({
    List<Map<String, dynamic>> members = const [],
    List<SocialRequest> invitations = const [],
  }) => sentRecipeInvitationsFrom(members: members, named: invitations);

  List<String> acceptedIds(SentRecipeInvitations sent) => [
    for (final a in sent.accepted) a.userId,
  ];
  List<String> waitingIds(SentRecipeInvitations sent) =>
      atNow(() => [for (final w in sent.waiting) w.userId]);

  group('who said yes', () {
    test('memberIds decides who has access, a seat alone does not', () {
      final sent = read(
        members: [
          {
            'recipeId': 'r1',
            'memberIds': ['bob', 7, 'cia'],
            'seats': {
              'bob': {'since': Timestamp.fromDate(day(2))},
              'left': {'since': day(1)},
            },
          },
        ],
      )['r1']!;

      expect(acceptedIds(sent), unorderedEquals(['bob', 'cia']));
      final bob = sent.accepted.singleWhere((a) => a.userId == 'bob');
      expect(bob.since!.isAtSameMomentAs(day(2)), isTrue);
    });

    test('an unreadable or missing time keeps the person, without a time', () {
      final sent = read(
        members: [
          {
            'recipeId': 'r1',
            'memberIds': ['bob', 'cia', 'dan'],
            'seats': {
              'bob': {'since': 'igår'},
              'cia': 'trasig',
            },
          },
        ],
      )['r1']!;

      expect(acceptedIds(sent), unorderedEquals(['bob', 'cia', 'dan']));
      expect([for (final a in sent.accepted) a.since], [null, null, null]);
    });

    test('oldest yes first, through a group or not, unknown times first', () {
      final sent = read(
        members: [
          {
            'recipeId': 'r1',
            'memberIds': ['late', 'early', 'unknown'],
            'seats': {
              'late': {'since': day(9)},
              'early': {'since': day(3), 'viaGroupId': 'g1'},
            },
          },
        ],
      )['r1']!;

      expect(acceptedIds(sent), ['unknown', 'early', 'late']);
    });

    test('a document without a recipe id is left out', () {
      final all = read(
        members: [
          {
            'memberIds': ['bob'],
          },
          {
            'recipeId': '',
            'memberIds': ['bob'],
          },
          {
            'recipeId': 'r1',
            'memberIds': ['cia'],
          },
        ],
      );

      expect(all.keys, ['r1']);
    });

    test('a document with nothing readable says nobody', () {
      final sent = read(
        members: [
          {
            'recipeId': 'r1',
            'memberIds': 'bob',
            'seats': 'trasig',
            'groupInvites': 'trasig',
          },
        ],
      )['r1']!;

      expect(atNow(() => sent.isEmpty), isTrue);
    });
  });

  group('who has not answered', () {
    test('a recipe nobody has said yes to is still listed, oldest first', () {
      final sent = read(
        invitations: [
          named('late', sentDay: 19, expiresDay: 28),
          named('early', sentDay: 15, expiresDay: 22),
        ],
      )['r1']!;

      expect(sent.accepted, isEmpty);
      expect(waitingIds(sent), ['early', 'late']);
      final early = atNow(() => sent.waiting).first;
      expect(early.sentAt, day(15));
      expect(early.expiresAt, day(22));
    });

    test('a yes takes the person off waiting, for that recipe only', () {
      final all = read(
        members: [
          {
            'recipeId': 'r1',
            'memberIds': ['bob'],
          },
        ],
        invitations: [
          named('bob'),
          named('cia'),
          named('bob', recipeId: 'r2'),
        ],
      );

      expect(acceptedIds(all['r1']!), ['bob']);
      expect(waitingIds(all['r1']!), ['cia']);
      expect(waitingIds(all['r2']!), ['bob']);
    });

    test('only recipe invitations that name a recipe count', () {
      final all = read(
        invitations: [
          named('asks', type: SocialRequestType.recipeShareRequest),
          named('nowhere', recipeId: null),
          named('bob', recipeId: 'r2'),
        ],
      );

      expect(all.keys, ['r2']);
      expect(waitingIds(all['r2']!), ['bob']);
    });
  });

  group('group invitations', () {
    Map<String, WaitingRecipeGroup> groupsFrom(Map<String, dynamic> invites) {
      final sent = read(
        members: [
          {'recipeId': 'r1', 'groupInvites': invites},
        ],
      )['r1']!;
      return atNow(() => {for (final g in sent.groups) g.groupId: g});
    }

    test('give the group, how many it went to and when', () {
      final groups = groupsFrom({
        'g1': {'count': 4, 'sentAt': day(18), 'expiresAt': day(27)},
        'g2': {'count': 2.0, 'expiresAt': Timestamp.fromDate(day(26))},
      });

      expect(groups.keys, unorderedEquals(['g1', 'g2']));
      expect(groups['g1']!.invitedCount, 4);
      expect(groups['g1']!.sentAt, day(18));
      expect(groups['g1']!.expiresAt, day(27));
      expect(groups['g2']!.invitedCount, 2);
      expect(groups['g2']!.sentAt, isNull);
      expect(groups['g2']!.expiresAt.isAtSameMomentAs(day(26)), isTrue);
    });

    test('without a number and a readable end are left out', () {
      final groups = groupsFrom({
        'ok': {'count': 1, 'expiresAt': day(27)},
        'noCount': {'expiresAt': day(27)},
        'textCount': {'count': '3', 'expiresAt': day(27)},
        'noEnd': {'count': 3},
        'badEnd': {'count': 3, 'expiresAt': 'snart'},
        'notAMap': 'trasig',
      });

      expect(groups.keys, ['ok']);
    });
  });
}
