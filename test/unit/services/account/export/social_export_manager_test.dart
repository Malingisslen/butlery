/// Direct unit tests for [SocialExportManager] (BUT-1438, BUT-1401 follow-up).
///
/// Proves the GDPR Article-15/20 *social* export contract: friends, friend
/// requests (both directions), friend categories, conversations + messages,
/// shared content received, and blocks each appear, correctly reshaped, in the
/// exported payload.
/// A refactor dropping any of these record types would fail an assertion
/// here even though the bundle would still assemble.
///
/// Mocking: the manager resolves its single dependency
/// ([FirebaseDataExportRepository]) via a constructor seam, so we inject a
/// `Fake` that returns canned rows per export method — no emulator.
library;

import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/repositories/firebase/firebase_data_export_repository.dart';
import 'package:butlery/services/account/export/export_pagination_helper.dart';
import 'package:butlery/services/account/export/social_export_manager.dart';

class _FakeDataExportRepository extends Fake
    implements FirebaseDataExportRepository {
  _FakeDataExportRepository({
    this.friends = const [],
    this.sentRequests = const [],
    this.receivedRequests = const [],
    this.categories = const [],
    this.conversations = const [],
    this.failChatGroups = false,
    this.sharedRecipes = const [],
    this.sharedMenus = const [],
    this.sharedShoppingLists = const [],
    this.outgoingBlocks = const [],
    this.chatGroups = const [],
    this.pollVotes = const [],
    this.failPollVotes = false,
  });

  /// BUT-2413: rows shaped as `exportPollVotesByUser` returns them.
  final List<Map<String, dynamic>> pollVotes;

  /// Sends the poll-vote read down the facade's catch branch.
  final bool failPollVotes;

  final List<Map<String, dynamic>> friends;
  final List<Map<String, dynamic>> sentRequests;
  final List<Map<String, dynamic>> receivedRequests;
  final List<Map<String, dynamic>> categories;
  final List<Map<String, dynamic>> conversations;
  final List<Map<String, dynamic>> sharedRecipes;
  final List<Map<String, dynamic>> sharedMenus;
  final List<Map<String, dynamic>> sharedShoppingLists;
  final List<Map<String, dynamic>> outgoingBlocks;

  /// BUT-2018: one direction is left, so refusing it is a bool rather than a
  /// set of leg keys.
  bool failOutgoingBlocks = false;

  /// BUT-1838. Overridden rather than left to `Fake`'s throw, because the
  /// chat-groups leg is composed INTO the messages section: an unoverridden
  /// method makes every `exportMessages` test in this file silently exercise
  /// the FAILURE branch and carry an `error_code`, which is fail-quiet in a
  /// file whose whole convention is fail-loud sentinels.
  final List<Map<String, dynamic>> chatGroups;

  /// Sends the chat-groups leg down its catch branch (BUT-1862).
  final bool failChatGroups;

  /// Per-method captured `maxDocuments`, keyed by repository method name.
  /// Every override that the manager is expected to pass a cap to defaults to
  /// a sentinel -1 no real caller would pass, so a production path that stops
  /// forwarding its cap fails the forwarding test instead of coincidentally
  /// matching the repository's own default. The sentinel is ALSO how a
  /// deliberate NON-forward is pinned — `exportChatGroups` is asserted as -1
  /// precisely because the manager passes it nothing and it therefore rides an
  /// implicit cap with no truncation probe. Only overrides no assertion reads
  /// at all (blocks) keep the repository's real defaults.
  final Map<String, int> capturedMax = <String, int>{};

  /// `exportConversationsAndMessages` takes TWO caps, so it records into its
  /// own fields rather than [capturedMax].
  int? capturedMaxConversations;
  int? capturedMaxMessagesPerConversation;

  @override
  Future<List<Map<String, dynamic>>> exportChatGroups(
    String userId, {
    int maxGroups = -1,
  }) async {
    capturedMax['exportChatGroups'] = maxGroups;
    // The leg's catch branch is otherwise unreachable from this fake: the
    // default is an empty list, which is a SUCCESSFUL read of a user with no
    // groups, not a failure. BUT-1862 needs the failure itself.
    if (failChatGroups) {
      throw StateError('chat groups unreadable');
    }
    return chatGroups;
  }

  @override
  Future<List<Map<String, dynamic>>> exportFriendsSubcollection(
    String userId, {
    int maxDocuments = -1,
  }) async {
    capturedMax['exportFriendsSubcollection'] = maxDocuments;
    return friends;
  }

  @override
  Future<List<Map<String, dynamic>>> exportSocialRequestsSent(
    String userId, {
    int maxDocuments = -1,
  }) async {
    capturedMax['exportSocialRequestsSent'] = maxDocuments;
    return sentRequests;
  }

  @override
  Future<List<Map<String, dynamic>>> exportSocialRequestsReceived(
    String userId, {
    int maxDocuments = -1,
  }) async {
    capturedMax['exportSocialRequestsReceived'] = maxDocuments;
    return receivedRequests;
  }

  @override
  Future<List<Map<String, dynamic>>> exportFriendCategories(
    String userId, {
    int maxDocuments = -1,
  }) async {
    capturedMax['exportFriendCategories'] = maxDocuments;
    return categories;
  }

  @override
  Future<List<Map<String, dynamic>>> exportPollVotesByUser(
    String userId, {
    int maxDocuments = -1,
  }) async {
    capturedMax['exportPollVotesByUser'] = maxDocuments;
    if (failPollVotes) throw StateError('poll votes unreadable');
    return pollVotes.take(maxDocuments).toList();
  }

  @override
  Future<List<Map<String, dynamic>>> exportConversationsAndMessages(
    String userId, {
    int maxConversations = -1,
    int maxMessagesPerConversation = -1,
  }) async {
    capturedMaxConversations = maxConversations;
    capturedMaxMessagesPerConversation = maxMessagesPerConversation;
    return conversations;
  }

  @override
  Future<List<Map<String, dynamic>>> exportSharedRecipesReceived(
    String userId, {
    int maxDocuments = -1,
  }) async {
    capturedMax['exportSharedRecipesReceived'] = maxDocuments;
    return sharedRecipes;
  }

  @override
  Future<List<Map<String, dynamic>>> exportSharedMenusReceived(
    String userId, {
    int maxDocuments = -1,
  }) async {
    capturedMax['exportSharedMenusReceived'] = maxDocuments;
    return sharedMenus;
  }

  @override
  Future<List<Map<String, dynamic>>> exportSharedShoppingListsReceived(
    String userId, {
    int maxDocuments = -1,
  }) async {
    capturedMax['exportSharedShoppingListsReceived'] = maxDocuments;
    return sharedShoppingLists;
  }

  @override
  Future<List<Map<String, dynamic>>> exportOutgoingBlocks(
    String userId, {
    int maxDocuments = 500,
  }) async {
    if (failOutgoingBlocks) {
      throw StateError('permission-denied reading outgoing blocks');
    }
    return outgoingBlocks;
  }
}

/// BUT-1721: a repository whose first capped read throws, carrying exactly the
/// text that must never reach the data subject — another person's uid inside a
/// composite doc id, and a `create_composite` index URL naming a member field
/// path and the project id.
///
/// The aggregator's own leak test in `data_export_service_test.dart` is a
/// CONTROL, not coverage of this: because it derives the bundle-root message
/// rather than copying the section's, it passes with the leak still present in
/// every section body. The section body is the part the user downloads, so it
/// needs its own assertion here.
class _ThrowingFriendsRepository extends Fake
    implements FirebaseDataExportRepository {
  static const String foreignUid = 'uid-of-another-person-9f2e45';
  static const String leakyText =
      'PERMISSION_DENIED reading blocks/me_$foreignUid; '
      'https://console.firebase.google.com/project/butlery-prod-42/firestore/'
      'indexes?create_composite=memberPermissions.$foreignUid';

  @override
  Future<List<Map<String, dynamic>>> exportFriendsSubcollection(
    String userId, {
    int maxDocuments = 500,
  }) async => throw StateError(leakyText);
}

void main() {
  group('SocialExportManager moderation counters (BUT-2046 follow-up)', () {
    test('exports the two counters and says what is withheld', () async {
      // A real `Timestamp`, because that is what production stores —
      // `on-report-created.ts` writes `serverTimestamp()`. With a String here
      // `sanitizeForJson` is indistinguishable from its absence and deleting
      // the call stays green, while in production an unsanitised `Timestamp`
      // throws inside `JsonEncoder.convert` AFTER every manager's catch has
      // returned: the data subject then gets NO export at all, rather than one
      // bad section.
      final reportedAt = DateTime.utc(2026, 4, 5, 6, 7, 8);
      final section = await SocialExportManager(
        dataExportRepository: _ModerationCountersRepository({
          'totalReports': 3,
          'lastReportedAt': Timestamp.fromDate(reportedAt),
        }),
      ).exportModerationCounters('uid-42');

      final counters = section['moderation_counters'] as Map<String, dynamic>;
      expect(counters['totalReports'], 3);
      expect(counters['lastReportedAt'], isNot(isA<Timestamp>()));
      // Compared as an INSTANT, not as a literal date string: `toDate()` comes
      // back local-flagged, so the rendered text carries the runner's offset
      // and no fixed literal is portable. Parsing back also proves the VALUE
      // survived, where a `contains` only proves a date appeared.
      expect(
        DateTime.parse(counters['lastReportedAt'] as String).toUtc(),
        reportedAt,
      );
      // Art. 12(1): the reader is told the reporters are withheld. Pinned on
      // the SENTENCE, not on its type — `isA<String>()` passes for '' and for
      // a rewrite claiming the opposite.
      expect(
        section['data_minimisation'],
        contains('Who reported you is not included'),
      );
      expect(section['data_minimisation'], contains('text copy'));
      expect(section['data_minimisation'], contains('180 days'));
      expect(section.containsKey('error'), isFalse);
    });

    test(
      'a user who has never been reported gets a null, not a failure',
      () async {
        final section = await SocialExportManager(
          dataExportRepository: _ModerationCountersRepository(null),
        ).exportModerationCounters('uid-42');

        // Key PRESENCE, not just a null value: dropping the key entirely would
        // ship a section that never names its own subject, and an `isNull`
        // assertion cannot tell the two apart.
        expect(section.containsKey('moderation_counters'), isTrue);
        expect(section['moderation_counters'], isNull);
        expect(
          section['data_minimisation'],
          contains('Who reported you is not included'),
        );
        expect(section.containsKey('error'), isFalse);
      },
    );

    test(
      'a failed read carries a stable token and never the raw exception',
      () async {
        final section = await SocialExportManager(
          dataExportRepository: _ThrowingModerationCountersRepository(),
        ).exportModerationCounters('uid-42');

        expect(section['error_code'], 'moderation-counters-export-failed');
        // A failed read must not ALSO present a null, which reads as "you have
        // never been reported" — a claim a failure is in no position to make.
        expect(section.containsKey('moderation_counters'), isFalse);
        final encoded = jsonEncode(section);
        expect(
          encoded,
          isNot(contains(_ThrowingModerationCountersRepository.foreignUid)),
        );
        expect(encoded, isNot(contains('create_composite')));
      },
    );
  });

  group('SocialExportManager failure envelope (BUT-1721)', () {
    test('a failed friends read carries a stable token and never the raw '
        'exception', () async {
      final manager = SocialExportManager(
        dataExportRepository: _ThrowingFriendsRepository(),
      );

      final result = await manager.exportFriends('u1');

      expect(
        result['error_code'],
        'friends-export-failed',
        reason:
            'the token is what DataExportService lifts to bundle level; '
            'without it the section can fail while the bundle reads complete',
      );
      expect(
        result['error'] as String,
        isNot(contains(_ThrowingFriendsRepository.foreignUid)),
        reason:
            'another data subject`s uid must not ship inside the requester`s '
            'Art. 15 bundle',
      );
      expect(
        result['error'] as String,
        isNot(contains('create_composite')),
        reason: 'an index URL names the project and a member field path',
      );
      expect(
        result.containsKey('friends'),
        isFalse,
        reason:
            'a failed section must not also present an empty list, which reads '
            'as "you have no friends" rather than "this could not be read"',
      );
    });
  });

  group('SocialExportManager.exportFriends (BUT-1438)', () {
    test(
      'includes all four friend record types, reshaped, with totals',
      () async {
        final manager = SocialExportManager(
          dataExportRepository: _FakeDataExportRepository(
            friends: [
              {
                'id': 'fr1',
                'data': {'name': 'Anna'},
              },
            ],
            sentRequests: [
              {
                'id': 'req-s1',
                'data': {'to': 'Bob'},
              },
            ],
            receivedRequests: [
              {
                'id': 'req-r1',
                'data': {'from': 'Cara'},
              },
              {
                'id': 'req-r2',
                'data': {'from': 'Dan'},
              },
            ],
            categories: [
              {
                'id': 'cat1',
                'data': {'label': 'Family'},
              },
            ],
          ),
        );

        final result = await manager.exportFriends('user-uid');

        expect(result['friends'], [
          {
            'friend_id': 'fr1',
            'data': {'name': 'Anna'},
          },
        ]);
        expect(result['friend_requests_sent'], [
          {
            'request_id': 'req-s1',
            'data': {'to': 'Bob'},
          },
        ]);
        expect((result['friend_requests_received'] as List), hasLength(2));
        expect(result['friend_categories'], [
          {
            'category_id': 'cat1',
            'data': {'label': 'Family'},
          },
        ]);
        expect(result['total_friends'], 1);
        expect(result['total_pending_sent'], 1);
        expect(result['total_pending_received'], 2);
        expect(result['total_categories'], 1);
      },
    );

    test('all four record-type keys present even when empty', () async {
      final manager = SocialExportManager(
        dataExportRepository: _FakeDataExportRepository(),
      );

      final result = await manager.exportFriends('user-uid');

      for (final key in const [
        'friends',
        'friend_requests_sent',
        'friend_requests_received',
        'friend_categories',
      ]) {
        expect(result.containsKey(key), isTrue, reason: 'missing $key');
        expect(result[key], isEmpty);
      }
    });
  });

  /// BUT-1772 — Malin's call, 2026-07-30: the conversations section keeps other
  /// participants' names and user ids and strips their AVATAR URLs. The
  /// opposite redaction to the shared-list export, made with both on the table.
  ///
  /// Both halves are pinned here. "Strip the avatars" must not quietly become
  /// "strip more" — a section reduced to opaque uids fails Art. 12(1) just as a
  /// bundle carrying a durable pointer to someone else's photograph fails
  /// Art. 15(4).
  group('SocialExportManager conversation redaction (BUT-1772)', () {
    const userId = 'user-uid';
    const otherUid = 'other-uid';
    const otherAvatar = 'https://example.test/avatars/other-uid.jpg';
    const ownAvatar = 'https://example.test/avatars/user-uid.jpg';
    const otherSettingsSentinel = 'ANNAS-ARKIVERING-2026-07-30T10:00:00Z';

    SocialExportManager buildManager() => SocialExportManager(
      dataExportRepository: _FakeDataExportRepository(
        // BUT-1838: a real group, so the messages section exercises the
        // chat-groups leg's HAPPY path. Left unset, `Fake` throws and every
        // assertion below silently runs against the failure branch.
        chatGroups: const [
          {
            'group_id': 'chat-group-1',
            'name': 'Familjen',
            'conversation_id': 'conv1',
            'created_by': userId,
            'admin_ids': [userId],
            'you_were_added_by': userId,
          },
        ],
        conversations: [
          {
            'id': 'conv1',
            'data': {
              'title': 'Middagsplaner',
              'participantIds': [userId, otherUid],
              'participantDisplayNames': {userId: 'Malin', otherUid: 'Anna'},
              'participantAvatarUrls': {
                userId: ownAvatar,
                otherUid: otherAvatar,
              },
              'lastReadTimestamps': {userId: 1, otherUid: 2},
              // BUT-1774 decided this one goes. The sentinel is a value no
              // other fixture field carries, so the whole-JSON assertion below
              // cannot pass by accident.
              'perUserSettings': {
                userId: {'isMuted': true},
                otherUid: {
                  'isMuted': false,
                  'isPinned': true,
                  'archivedAt': otherSettingsSentinel,
                },
              },
              // The conversation document embeds its newest message for
              // previews, so the sender's avatar rides along here even while
              // `messages` is empty (BUT-1767).
              'lastMessage': {
                'senderId': otherUid,
                'senderDisplayName': 'Anna',
                'senderAvatarUrl': otherAvatar,
                'content': 'Ses kl 18',
              },
            },
            'messages': const <Map<String, dynamic>>[],
          },
        ],
      ),
    );

    test(
      'another participant s avatar URL appears NOWHERE in the bundle',
      () async {
        final result = await buildManager().exportMessages(userId);

        // Asserted against the whole serialised section, not just the map: a copy
        // hiding in `lastMessage` would pass a map-only assertion.
        expect(
          json.encode(result),
          isNot(contains(otherAvatar)),
          reason:
              'an avatar URL is a durable pointer to another person s photograph '
              'and keeps resolving after they leave the thread',
        );
      },
    );

    test('the requester s OWN avatar URL is kept', () async {
      final result = await buildManager().exportMessages(userId);
      final convo =
          (result['conversations'] as List).single as Map<String, dynamic>;
      final info = convo['conversation_info'] as Map<String, dynamic>;

      expect(
        (info['participantAvatarUrls'] as Map)[userId],
        ownAvatar,
        reason:
            'withholding the subject s own data is the opposite failure to the '
            'one this redaction guards against',
      );
    });

    test(
      "another participant's perUserSettings do NOT ship; the requester's do",
      () async {
        // BUT-1774, Malin 2026-07-30: another member's mute/pin/archive state
        // is pure third-party behaviour the client never renders for anyone but
        // yourself, so "you have already seen it in the app" — the argument
        // that saved the display names — is false for it.
        final result = await buildManager().exportMessages(userId);
        final convo =
            (result['conversations'] as List).single as Map<String, dynamic>;
        final info = convo['conversation_info'] as Map<String, dynamic>;

        // Whole serialised section, not just the map: a copy nested anywhere
        // else would pass a map-only assertion.
        expect(
          json.encode(result),
          isNot(contains(otherSettingsSentinel)),
          reason: 'third-party behavioural data must not ship anywhere',
        );
        expect(
          (info['perUserSettings'] as Map).containsKey(otherUid),
          isFalse,
        );
        expect(
          (info['perUserSettings'] as Map)[userId],
          {'isMuted': true},
          reason:
              'withholding the subject s OWN settings is the opposite failure '
              'to the one this redaction guards against',
        );
      },
    );

    /// The other half of the BUT-1774 verdict, and the one a later "strip more
    /// for consistency" sweep would quietly break. `lastReadTimestamps` is not
    /// rendered anywhere either, but the app already shows THAT a message was
    /// read (`MessageStatus.read`) — just not when — and the timestamp is as
    /// much about the thread's progression as about the other person. Malin
    /// drew the line between the two fields deliberately.
    test(
      'other participants  lastReadTimestamps are KEPT (decided, not an '
      'oversight)',
      () async {
        final result = await buildManager().exportMessages(userId);
        final convo =
            (result['conversations'] as List).single as Map<String, dynamic>;
        final info = convo['conversation_info'] as Map<String, dynamic>;

        expect(
          info['lastReadTimestamps'],
          {userId: 1, otherUid: 2},
          reason:
              'BUT-1774 kept this field on purpose; the asymmetry with '
              'perUserSettings IS the verdict',
        );
      },
    );

    test(
      'names, ids, read timestamps and message content are UNTOUCHED',
      () async {
        final result = await buildManager().exportMessages(userId);
        final convo =
            (result['conversations'] as List).single as Map<String, dynamic>;
        final info = convo['conversation_info'] as Map<String, dynamic>;

        expect(info['title'], 'Middagsplaner');
        expect(info['participantIds'], [userId, otherUid]);
        expect(info['participantDisplayNames'], {
          userId: 'Malin',
          otherUid: 'Anna',
        });
        expect(info['lastReadTimestamps'], {userId: 1, otherUid: 2});

        final lastMessage = info['lastMessage'] as Map<String, dynamic>;
        expect(lastMessage['senderId'], otherUid);
        expect(
          lastMessage['senderDisplayName'],
          'Anna',
          reason:
              'the name is the decided keep — stripping it leaves opaque uids '
              'and fails the "intelligible" limb of Art. 12(1)',
        );
        expect(lastMessage['content'], 'Ses kl 18');
        expect(lastMessage.containsKey('senderAvatarUrl'), isFalse);
      },
    );

    test(
      'a MESSAGE ROW senderAvatarUrl is stripped for other people and kept '
      'for the requester (BUT-1772 x BUT-1767)',
      () async {
        // The BUT-1772 decision governs the conversation SECTION, not just the
        // conversation document. It shipped while `messages` was always empty
        // (BUT-1767), so the per-row copy of the same field was unreachable —
        // repointing the query at the collection production writes is exactly
        // what makes it reachable, and a redaction covering only the preview
        // would now leak the field the section claims to have removed.
        const userId = 'user-uid';
        const otherUid = 'other-uid';
        const otherAvatar = 'https://example.test/avatars/other-uid.jpg';
        const ownAvatar = 'https://example.test/avatars/user-uid.jpg';
        final manager = SocialExportManager(
          dataExportRepository: _FakeDataExportRepository(
            conversations: [
              {
                'id': 'conv1',
                'data': {'title': 'Middagsplaner'},
                'messages': [
                  {
                    'id': 'm-own',
                    'data': {
                      'senderId': userId,
                      'senderDisplayName': 'Malin',
                      'senderAvatarUrl': ownAvatar,
                      'content': 'Jag fixar efterratt',
                    },
                  },
                  {
                    'id': 'm-other',
                    'data': {
                      'senderId': otherUid,
                      'senderDisplayName': 'Anna',
                      'senderAvatarUrl': otherAvatar,
                      'content': 'Ses kl 18',
                    },
                  },
                ],
              },
            ],
          ),
        );

        final result = await manager.exportMessages(userId);
        final rows =
            ((result['conversations'] as List).single
                    as Map<String, dynamic>)['messages']
                as List;
        final byId = {
          for (final row in rows.cast<Map<String, dynamic>>())
            row['message_id'] as String: row['data'] as Map<String, dynamic>,
        };

        expect(byId['m-other']!.containsKey('senderAvatarUrl'), isFalse);
        expect(
          byId['m-other']!['senderDisplayName'],
          'Anna',
          reason: 'the name is the decided keep, on rows as on the document',
        );
        expect(byId['m-own']!['senderAvatarUrl'], ownAvatar);
        expect(json.encode(result), isNot(contains(otherAvatar)));
      },
    );

    test(
      'a message row with NO recognisable senderId still loses its avatar '
      '(fail-closed, BUT-1772 x BUT-1767)',
      () async {
        // `dropAvatarUnlessOwn`'s docstring claims it fails closed on an
        // unrecognised row shape, and the conversation-DOCUMENT halves of the
        // same decision each have such a fixture. The per-row half shipped
        // without one, which is the shape that already cost this file once:
        // the sibling `lastMessage` fail-closed branch reddened 0 of 23 for
        // exactly the same reason (no fixture staged the field it guards).
        //
        // This is the mutant it kills: relaxing the guard to
        // `if (senderId == null || senderId == userId) return message;` — a
        // legacy or partially-written row would then keep another person's
        // avatar URL while `data_minimisation` says it was removed.
        const userId = 'user-uid';
        const strayAvatar = 'https://example.test/avatars/unknown.jpg';
        final manager = SocialExportManager(
          dataExportRepository: _FakeDataExportRepository(
            conversations: [
              {
                'id': 'conv1',
                'data': {'title': 'Middagsplaner'},
                'messages': [
                  {
                    'id': 'm-shapeless',
                    'data': {
                      'senderAvatarUrl': strayAvatar,
                      'content': 'Ses kl 18',
                    },
                  },
                ],
              },
            ],
          ),
        );

        final result = await manager.exportMessages(userId);
        final row =
            ((((result['conversations'] as List).single
                                as Map<String, dynamic>)['messages']
                            as List)
                        .single
                    as Map<String, dynamic>)['data']
                as Map<String, dynamic>;

        expect(row.containsKey('senderAvatarUrl'), isFalse);
        expect(
          row['content'],
          'Ses kl 18',
          reason:
              'positive control: the row itself is still exported, so the '
              'absence above is the redaction and not a dropped row',
        );
        expect(json.encode(result), isNot(contains(strayAvatar)));
      },
    );

    test(
      "another participant's blocked row is dropped; yours is kept "
      '(BUT-1904)',
      () async {
        // Two controls, not one. A filter that removes too much looks exactly
        // like one that works if the only assertion is that the other row is
        // gone — so the requester's OWN blocked row and an ORDINARY row from
        // the same other participant both have to survive.
        const userId = 'user-uid';
        final manager = SocialExportManager(
          dataExportRepository: _FakeDataExportRepository(
            conversations: [
              {
                'id': 'conv1',
                'data': {'title': 'Middagsplaner'},
                'messages': [
                  {
                    'id': 'm-mine-blocked',
                    'data': {
                      'senderId': userId,
                      'type': 'duplicateBlocked',
                      'content': '',
                    },
                  },
                  {
                    'id': 'm-theirs-blocked',
                    'data': {
                      'senderId': 'other-uid',
                      'type': 'duplicateBlocked',
                      'content': '',
                    },
                  },
                  {
                    'id': 'm-theirs-ordinary',
                    'data': {
                      'senderId': 'other-uid',
                      'type': 'text',
                      'content': 'Ses kl 18',
                    },
                  },
                  {
                    // A row wearing the type but still carrying its text is
                    // NOT the guard's product. No `firestore.rules` limb
                    // bounds what `type` is written TO on a create or a sender
                    // update (B16/B17 in
                    // `cook-snaps-and-message-mod-rules.test.ts`, both ALLOW),
                    // so any client can stamp a real message it sent you.
                    // Withholding this one keeps text the requester genuinely
                    // RECEIVED out of their own Art. 15 bundle.
                    'id': 'm-theirs-stamped-but-full',
                    'data': {
                      'senderId': 'other-uid',
                      'type': 'duplicateBlocked',
                      'content': 'Jag kommer klockan sju ikvall',
                    },
                  },
                  {
                    // Same direction, the other unreadable shape: `content`
                    // absent rather than empty is not the guard's product
                    // either.
                    'id': 'm-theirs-stamped-no-content',
                    'data': {
                      'senderId': 'other-uid',
                      'type': 'duplicateBlocked',
                    },
                  },
                ],
              },
            ],
          ),
        );

        final result = await manager.exportMessages(userId);
        final rows =
            ((result['conversations'] as List).single
                    as Map<String, dynamic>)['messages']
                as List;
        final ids = rows
            .cast<Map<String, dynamic>>()
            .map((r) => r['message_id'] as String)
            .toList();

        expect(ids, isNot(contains('m-theirs-blocked')));
        expect(
          ids,
          contains('m-mine-blocked'),
          reason: "the requester's own record is theirs to receive",
        );
        expect(
          ids,
          contains('m-theirs-ordinary'),
          reason:
              'only the BLOCKED rows of others go, not everything of theirs',
        );
        expect(
          ids,
          contains('m-theirs-stamped-but-full'),
          reason:
              'a stamped row that still carries text is a message the requester '
              'RECEIVED — withholding it is Art. 15 under-disclosure',
        );
        expect(
          ids,
          contains('m-theirs-stamped-no-content'),
          reason: 'absent content is not the empty content the guard writes',
        );
      },
    );

    test(
      'a blocked row with NO recognisable senderId is KEPT (fail-open, '
      'BUT-1904)',
      () async {
        // The MIRROR of 'a message row with NO recognisable senderId still
        // loses its avatar', which is elsewhere in this group: read from the
        // neighbourhood alone, someone would assume both helpers fall the same
        // way. They do not, and the asymmetry is the decision.
        //
        // Stripping a FIELD on doubt costs the requester a URL they did not
        // need. Dropping a ROW on doubt withholds a record from its own
        // subject, which is the worse Art. 15 failure — so an unreadable
        // sender keeps the row.
        //
        // The mutant this kills: `senderId != userId` written without the
        // is-a-String guard, which makes a null sender "not me" and drops it.
        const userId = 'user-uid';
        final manager = SocialExportManager(
          dataExportRepository: _FakeDataExportRepository(
            conversations: [
              {
                'id': 'conv1',
                'data': {'title': 'Middagsplaner'},
                'messages': [
                  {
                    'id': 'm-shapeless-blocked',
                    'data': {'type': 'duplicateBlocked', 'content': ''},
                  },
                  {
                    // The OTHER unreadable shape, and it needs its own row:
                    // an empty string IS a String, so the type test alone
                    // lets it through and `'' != userId` then drops it. The
                    // `isEmpty` clause is what keeps it, and without this row
                    // that clause is deletable with every test still green.
                    'id': 'm-empty-sender-blocked',
                    'data': {
                      'senderId': '',
                      'type': 'duplicateBlocked',
                      'content': '',
                    },
                  },
                ],
              },
            ],
          ),
        );

        final result = await manager.exportMessages(userId);
        final rows =
            ((result['conversations'] as List).single
                    as Map<String, dynamic>)['messages']
                as List;

        expect(
          rows.cast<Map<String, dynamic>>().map((r) => r['message_id']),
          ['m-shapeless-blocked', 'm-empty-sender-blocked'],
        );
      },
    );

    test(
      'a truncated conversation still says so after the filter runs '
      '(BUT-1904)',
      () async {
        // The completeness question the stakeholder panel was asked. The filter
        // runs in this manager, downstream of the repository's row cap — so a
        // conversation packed with another participant's blocked rows could
        // spend the cap before the filter removes them.
        //
        // What makes that acceptable rather than silent: `messages_truncated`
        // is computed at the repository from the RAW pre-filter fetch, so the
        // bundle flags itself as incomplete in exactly the case where this can
        // bite. This pins that the flag survives the filter — an implementation
        // that recomputed truncation from the filtered list would lose it.
        const userId = 'user-uid';
        final manager = SocialExportManager(
          dataExportRepository: _FakeDataExportRepository(
            conversations: [
              {
                'id': 'conv1',
                'data': {'title': 'Middagsplaner'},
                'messages_truncated': true,
                'messages': [
                  {
                    'id': 'm-theirs-blocked',
                    'data': {
                      'senderId': 'other-uid',
                      'type': 'duplicateBlocked',
                      'content': '',
                    },
                  },
                ],
              },
            ],
          ),
        );

        final result = await manager.exportMessages(userId);
        final conversation =
            (result['conversations'] as List).single as Map<String, dynamic>;

        expect(
          conversation['messages_truncated'],
          isTrue,
          reason: 'the bundle must keep saying it is incomplete',
        );
        expect(
          conversation['messages'],
          isEmpty,
          reason: 'precondition: the filter did remove the row',
        );
      },
    );

    test(
      'the section states what it dropped, and does not enumerate the keeps',
      () async {
        final result = await buildManager().exportMessages(userId);

        final line = result['data_minimisation'] as String;
        expect(
          line,
          contains('profile pictures'),
          reason: 'a bundle that silently redacts states something false',
        );
        // Same rule, applied to the BUT-1904 drop. Without this the disclosure
        // is deletable while the filter keeps withholding — which is exactly
        // the silent redaction the assertion above refuses.
        expect(
          line,
          contains('left out entirely'),
          reason:
              'the whole-ROW drop must be disclosed, not just the field '
              'strips',
        );
        // BUT-2014 made the closing sentence CONDITIONAL, and this is the arm
        // a healthy export takes. The failure arm is pinned in the
        // double-failure test below.
        expect(line, contains('is a summary rather than a copy'));
        expect(line, isNot(contains('could not be read on this export')));
        // The completeness claim must stay scoped to the rows that survived.
        // Three assertions, pinning three DIFFERENT things — not three
        // directions of one property. None of them can decide whether a
        // sentence overclaims; that is semantic and no prose matcher reaches
        // it. Each was added because a specific wording got past what stood
        // before it, and each is recorded with what was measured:
        //
        //   - the claim is MADE. Measured: with only the `isNot` below, the
        //     whole completeness sentence could be DELETED with the suite
        //     green.
        //   - the retired 2026-08-26 spelling stays gone.
        //   - the categorical FIELD claim struck the same day stays gone.
        //     Measured: without it, restoring that clause verbatim left the
        //     suite green — the strike itself had no guard.
        expect(
          line,
          contains('Of the rows that ARE here, nothing else has been changed'),
          reason:
              'the scoped completeness claim must be MADE, not merely not '
              'overclaimed',
        );
        expect(
          line,
          isNot(contains('Everything else this conversation held')),
          reason:
              'this categorical ROW claim was retired 2026-08-26; it stops '
              'being true the moment a whole row can be withheld',
        );
        expect(
          line,
          isNot(contains('as it was stored')),
          reason:
              'and this categorical FIELD claim was retired with it — '
              "another participant's row loses its avatar in this very "
              'section',
        );
        // The keep side must NOT be a list. The sibling section shipped one that
        // named four of six fields; this document carries lastReadTimestamps,
        // reactions, poll voterIds and perUserSettings on top of the obvious
        // keeps, so any enumeration here starts out incomplete.
        expect(
          line,
          isNot(contains('names, user ids')),
          reason:
              'an enumeration that must stay exhaustive to stay true will stop '
              'being true',
        );
      },
    );

    /// The requester's OWN avatar on the `lastMessage` leg, which the map leg's
    /// test does not reach. The guard is replicated across two fields and the
    /// untested twin is the one the other fixtures omit: turning
    /// `senderId != userId` into an unconditional strip reddened nothing, so a
    /// conversation whose newest message the requester sent could lose their own
    /// avatar silently.
    test(
      'the requester s own avatar survives on the embedded lastMessage',
      () async {
        final manager = SocialExportManager(
          dataExportRepository: _FakeDataExportRepository(
            conversations: [
              {
                'id': 'conv1',
                'data': {
                  'participantIds': [userId, otherUid],
                  'lastMessage': {
                    'senderId': userId,
                    'senderDisplayName': 'Malin',
                    'senderAvatarUrl': ownAvatar,
                    'content': 'Jag fixar efterrätten',
                  },
                },
                'messages': const <Map<String, dynamic>>[],
              },
            ],
          ),
        );

        final result = await manager.exportMessages(userId);
        final convo =
            (result['conversations'] as List).single as Map<String, dynamic>;
        final info = convo['conversation_info'] as Map<String, dynamic>;
        final lastMessage = info['lastMessage'] as Map<String, dynamic>;

        expect(
          lastMessage['senderAvatarUrl'],
          ownAvatar,
          reason:
              'this is the requester s own message and their own picture — '
              'withholding it is the opposite failure to the one guarded against',
        );
        expect(
          info.containsKey('redaction_fell_back'),
          isFalse,
          reason:
              'nothing was dropped wholesale, so the bundle must not say it was',
        );
      },
    );

    /// FAIL CLOSED. A redaction that silently no-ops on a shape it does not
    /// recognise ships the data while the bundle claims it was removed — the
    /// expensive direction, because nothing surfaces it.
    test('an unexpected lastMessage shape drops the field entirely', () async {
      final manager = SocialExportManager(
        dataExportRepository: _FakeDataExportRepository(
          conversations: [
            {
              'id': 'conv1',
              'data': {
                'participantIds': [userId, otherUid],
                // A plausible legacy preview shape: a bare string rather than
                // the embedded message map.
                'lastMessage': 'Anna: $otherAvatar',
              },
              'messages': const <Map<String, dynamic>>[],
            },
          ],
        ),
      );

      final result = await manager.exportMessages(userId);
      final convo =
          (result['conversations'] as List).single as Map<String, dynamic>;
      final info = convo['conversation_info'] as Map<String, dynamic>;

      expect(json.encode(result), isNot(contains(otherAvatar)));
      expect(info.containsKey('lastMessage'), isFalse);
      expect(info['redaction_fell_back'], isTrue);
    });

    test(
      'an unexpected participantAvatarUrls shape drops the field entirely',
      () async {
        final manager = SocialExportManager(
          dataExportRepository: _FakeDataExportRepository(
            conversations: [
              {
                'id': 'conv1',
                'data': {
                  'participantIds': [userId, otherUid],
                  // A future/legacy shape: a LIST of {uid, url} rather than a map.
                  'participantAvatarUrls': [
                    {'uid': otherUid, 'url': otherAvatar},
                  ],
                },
                'messages': const <Map<String, dynamic>>[],
              },
            ],
          ),
        );

        final result = await manager.exportMessages(userId);
        final convo =
            (result['conversations'] as List).single as Map<String, dynamic>;
        final info = convo['conversation_info'] as Map<String, dynamic>;

        expect(json.encode(result), isNot(contains(otherAvatar)));
        expect(info.containsKey('participantAvatarUrls'), isFalse);
        expect(
          info['redaction_fell_back'],
          isTrue,
          reason:
              'the bundle must admit that a field was dropped wholesale rather '
              'than silently losing it',
        );
      },
    );

    // BUT-1838. The three uid-keyed maps now share ONE loop over a literal
    // field list, which is the right shape — three copies of one decision is
    // how they drift — but it means the list itself is the whole contract.
    // A name dropped from it fails closed in the WRONG direction: the field
    // sails through unredacted while `data_minimisation` still claims it was
    // removed, and nothing else in the file would notice. So there is one
    // case per field below, and `memberSince` (the newest, and the only one
    // with no coverage at all before this) gets both halves.
    const otherJoined = '2026-02-02T02:02:02.000Z';

    test(
      'memberSince keeps the requester s own join stamp and drops everyone '
      'else s',
      () async {
        final manager = SocialExportManager(
          dataExportRepository: _FakeDataExportRepository(
            conversations: [
              {
                'id': 'conv1',
                'data': {
                  'participantIds': [userId, otherUid],
                  'groupId': 'chat-group-1',
                  'memberSince': {
                    userId: '2026-01-01T01:01:01.000Z',
                    otherUid: otherJoined,
                  },
                },
                'messages': const <Map<String, dynamic>>[],
              },
            ],
          ),
        );

        final result = await manager.exportMessages(userId);
        final convo =
            (result['conversations'] as List).single as Map<String, dynamic>;
        final info = convo['conversation_info'] as Map<String, dynamic>;
        final memberSince = info['memberSince'] as Map<String, dynamic>;

        // Own stamp KEPT — the opposite failure, withholding the requester's
        // own data, is just as wrong under Art. 15.
        expect(memberSince[userId], '2026-01-01T01:01:01.000Z');
        // Everyone else's dropped, asserted over the WHOLE encoded bundle so
        // a copy surviving somewhere else in the section still fails.
        expect(memberSince.containsKey(otherUid), isFalse);
        expect(json.encode(result), isNot(contains(otherJoined)));
        expect(
          info.containsKey('redaction_fell_back'),
          isFalse,
          reason: 'a recognised Map shape is narrowed, never dropped',
        );
      },
    );

    test(
      'an unexpected memberSince shape drops the field entirely',
      () async {
        // Fail-closed half, matching its two siblings above.
        final manager = SocialExportManager(
          dataExportRepository: _FakeDataExportRepository(
            conversations: [
              {
                'id': 'conv1',
                'data': {
                  'participantIds': [userId, otherUid],
                  'groupId': 'chat-group-1',
                  // A plausible future shape: a LIST of {uid, joinedAt}.
                  'memberSince': [
                    {'uid': otherUid, 'joinedAt': otherJoined},
                  ],
                },
                'messages': const <Map<String, dynamic>>[],
              },
            ],
          ),
        );

        final result = await manager.exportMessages(userId);
        final convo =
            (result['conversations'] as List).single as Map<String, dynamic>;
        final info = convo['conversation_info'] as Map<String, dynamic>;

        expect(json.encode(result), isNot(contains(otherJoined)));
        expect(info.containsKey('memberSince'), isFalse);
        expect(info['redaction_fell_back'], isTrue);
      },
    );

    // BUT-1854 (Malin's call, 2026-09-11, option A). The bundle used to say two
    // different things about a late joiner's history: the messages section
    // applied the `memberSince` cut-off and the conversation row handed back
    // the `lastMessage` preview regardless.
    //
    // No fixture above can reach this branch — the `memberSince` cases stage no
    // `lastMessage` and the `lastMessage` cases stage no `groupId`, no
    // `memberSince` and no `sentAt` — so every case here is built new rather
    // than extended, which is what keeps them from passing for the wrong
    // reason.
    group('lastMessage history cut-off (BUT-1854)', () {
      const beforeJoin = '2025-12-24T10:00:00.000Z';
      const joined = '2026-01-01T01:01:01.000Z';
      const afterJoin = '2026-02-02T02:02:02.000Z';

      Future<Map<String, dynamic>?> exportPreview({
        String? groupId,
        bool? isGroup,
        Map<String, dynamic>? memberSince,
        String? previewSentAt,
      }) async {
        final manager = SocialExportManager(
          dataExportRepository: _FakeDataExportRepository(
            conversations: [
              {
                'id': 'conv1',
                'data': {
                  'participantIds': [userId, otherUid],
                  'groupId': ?groupId,
                  'isGroup': ?isGroup,
                  'memberSince': ?memberSince,
                  'lastMessage': {
                    'senderId': otherUid,
                    'content': 'preview text',
                    'sentAt': ?previewSentAt,
                  },
                },
                'messages': const <Map<String, dynamic>>[],
              },
            ],
          ),
        );
        final result = await manager.exportMessages(userId);
        final convo =
            (result['conversations'] as List).single as Map<String, dynamic>;
        return (convo['conversation_info'] as Map<String, dynamic>)
            as Map<String, dynamic>?;
      }

      test(
        'a group preview from BEFORE the requester joined is dropped',
        () async {
          final info = await exportPreview(
            groupId: 'chat-group-1',
            memberSince: {userId: joined, otherUid: joined},
            previewSentAt: beforeJoin,
          );

          expect(info!.containsKey('lastMessage'), isFalse);
          expect(
            info.containsKey('redaction_fell_back'),
            isFalse,
            reason:
                'this is a policy decision on a shape we read fine, not an '
                'unrecognised shape — conflating the two misreports the bundle',
          );
        },
      );

      test('a group preview from AFTER the requester joined is kept', () async {
        final info = await exportPreview(
          groupId: 'chat-group-1',
          memberSince: {userId: joined, otherUid: joined},
          previewSentAt: afterJoin,
        );

        expect(info!['lastMessage'], isA<Map<String, dynamic>>());
        expect(
          (info['lastMessage'] as Map)['content'],
          'preview text',
          reason:
              'withholding readable history is the opposite Art. 15 failure',
        );
      });

      test('a preview sent exactly AT the join stamp is kept', () async {
        // `firestore.rules` refuses `sentAt < memberSince`, so the boundary
        // itself is readable.
        final info = await exportPreview(
          groupId: 'chat-group-1',
          memberSince: {userId: joined, otherUid: joined},
          previewSentAt: joined,
        );

        expect(info!['lastMessage'], isA<Map<String, dynamic>>());
      });

      test('a DIRECT chat keeps its preview, stamp or no stamp', () async {
        // No `groupId`, so no cut-off applies at all. Dropping it here would
        // withhold the requester's own data.
        final unstamped = await exportPreview(previewSentAt: beforeJoin);
        expect(unstamped!['lastMessage'], isA<Map<String, dynamic>>());

        final stamped = await exportPreview(
          memberSince: {userId: joined},
          previewSentAt: beforeJoin,
        );
        expect(
          stamped!['lastMessage'],
          isA<Map<String, dynamic>>(),
          reason: 'a stamp without a groupId is still a direct chat',
        );

        // The legacy shape: `isGroup` set, no `groupId`. `canReadMessageAt`
        // answers on `groupId` alone, so this is not a group for the cut-off
        // and its preview is the requester's own readable data.
        final legacy = await exportPreview(
          isGroup: true,
          memberSince: {userId: joined},
          previewSentAt: beforeJoin,
        );
        expect(legacy!['lastMessage'], isA<Map<String, dynamic>>());
      });

      test(
        'an EMPTY-string groupId is a group, as the model reads it',
        () async {
          final info = await exportPreview(
            groupId: '',
            memberSince: {userId: joined},
            previewSentAt: beforeJoin,
          );

          expect(info!.containsKey('lastMessage'), isFalse);
        },
      );

      test('a group preview that cannot be dated is dropped', () async {
        final info = await exportPreview(
          groupId: 'chat-group-1',
          memberSince: {userId: joined},
        );

        expect(info!.containsKey('lastMessage'), isFalse);
      });

      test('a GROUP with no stamp for the requester fails CLOSED', () async {
        // Matches `Conversation.canReadMessageAt`.
        final info = await exportPreview(
          groupId: 'chat-group-1',
          memberSince: {otherUid: joined},
          previewSentAt: afterJoin,
        );

        expect(info!.containsKey('lastMessage'), isFalse);
      });

      test('the bundle SAYS the preview can be left out', () async {
        // An omission the subject cannot see is an Art. 12(1) gap rather than a
        // minimisation decision. Asserted on a bundle where nothing was
        // dropped, so the sentence cannot be one that only appears when it was.
        final manager = SocialExportManager(
          dataExportRepository: _FakeDataExportRepository(
            conversations: [
              {
                'id': 'conv1',
                'data': {
                  'participantIds': [userId, otherUid],
                },
                'messages': const <Map<String, dynamic>>[],
              },
            ],
          ),
        );

        final result = await manager.exportMessages(userId);
        expect(
          result['data_minimisation'] as String,
          contains('before you joined'),
        );
      });
    });

    test(
      'perUserSettings keeps the requester s own entry and drops everyone '
      'else s',
      () async {
        // The third field in the shared list. It had a fail-closed test but
        // no narrowing test, so removing 'perUserSettings' from the loop
        // reddened nothing before this.
        final manager = SocialExportManager(
          dataExportRepository: _FakeDataExportRepository(
            conversations: [
              {
                'id': 'conv1',
                'data': {
                  'participantIds': [userId, otherUid],
                  'perUserSettings': {
                    userId: {'isPinned': true},
                    otherUid: {'isMuted': true, 'isArchived': true},
                  },
                },
                'messages': const <Map<String, dynamic>>[],
              },
            ],
          ),
        );

        final result = await manager.exportMessages(userId);
        final convo =
            (result['conversations'] as List).single as Map<String, dynamic>;
        final info = convo['conversation_info'] as Map<String, dynamic>;
        final settings = info['perUserSettings'] as Map<String, dynamic>;

        expect(settings[userId], {'isPinned': true});
        expect(settings.containsKey(otherUid), isFalse);
        // BUT-1774: another member's mute/pin/archive state is pure
        // third-party behaviour. Assert the VALUE is gone from the bundle,
        // not merely the key from this map.
        expect(json.encode(result), isNot(contains('isArchived')));
      },
    );

    test(
      'participantAvatarUrls keeps the requester s own entry and drops '
      'everyone else s',
      () async {
        // Completes one-narrowing-case-per-field over the shared loop.
        const ownAvatar = 'https://example.test/avatars/user-uid.jpg';
        final manager = SocialExportManager(
          dataExportRepository: _FakeDataExportRepository(
            conversations: [
              {
                'id': 'conv1',
                'data': {
                  'participantIds': [userId, otherUid],
                  'participantAvatarUrls': {
                    userId: ownAvatar,
                    otherUid: otherAvatar,
                  },
                },
                'messages': const <Map<String, dynamic>>[],
              },
            ],
          ),
        );

        final result = await manager.exportMessages(userId);
        final convo =
            (result['conversations'] as List).single as Map<String, dynamic>;
        final info = convo['conversation_info'] as Map<String, dynamic>;
        final avatars = info['participantAvatarUrls'] as Map<String, dynamic>;

        expect(avatars[userId], ownAvatar);
        expect(avatars.containsKey(otherUid), isFalse);
        expect(json.encode(result), isNot(contains(otherAvatar)));
      },
    );
  });

  group('SocialExportManager.exportMessages (BUT-1438)', () {
    test(
      "includes another participant's message in a conversation the user "
      'participates in (BUT-1767)',
      () async {
        // The filter this replaces kept a row only when `senderId == userId`
        // OR `recipientIds` contained them. No message document has ever
        // carried `recipientIds` — `MessageDto.toFirestore` writes sender +
        // `conversationId`, and recipients are derived from the conversation's
        // `participantIds` — so the second limb was permanently false and
        // every RECEIVED message was silently dropped from the Art. 15 bundle.
        //
        // `m3` is a decisive row: sent by someone else, and under the old
        // filter it was the "not mine" case. The gateway only ever returns
        // threads the requester participates in, so there is no such thing as
        // a message in the bundle that is not part of their record.
        const userId = 'user-uid';
        final manager = SocialExportManager(
          dataExportRepository: _FakeDataExportRepository(
            conversations: [
              {
                'id': 'conv1',
                'data': {'title': 'Dinner plans'},
                'messages': [
                  {
                    'id': 'm1',
                    'data': {'senderId': userId, 'text': 'mine'},
                  },
                  {
                    'id': 'm2',
                    'data': {'senderId': 'other', 'text': 'to me'},
                  },
                  {
                    'id': 'm3',
                    'data': {'senderId': 'other', 'text': 'also in my thread'},
                  },
                ],
              },
            ],
          ),
        );

        final result = await manager.exportMessages(userId);

        final conversations = result['conversations'] as List;
        expect(conversations, hasLength(1));
        final convo = conversations.single as Map<String, dynamic>;
        expect(convo['conversation_id'], 'conv1');
        expect(convo['conversation_info'], {'title': 'Dinner plans'});
        final messages = convo['messages'] as List;
        expect(messages, hasLength(3));
        expect(
          messages.map((m) => (m as Map)['message_id']),
          containsAll(<String>['m1', 'm2', 'm3']),
        );
        expect(convo['message_count'], 3);
        expect(result['total_conversations'], 1);
        expect(result['total_messages'], 3);
      },
    );

    test(
      'forwards the declared conversation and per-conversation message caps',
      () async {
        // Both caps must actually reach the repository: its own defaults are
        // LOWER than the declared export limits (100 conversations / 500
        // messages vs 500 / 1000), so a regression that stopped forwarding
        // them would silently drop four fifths of a heavy user's
        // conversations from an Article 15/20 bundle — no error, and (see the
        // truncation test below) no usable flag either. The sentinel default
        // on the fake is what makes a dropped forward visible; matching the
        // real defaults would have let the regression pass.
        final repo = _FakeDataExportRepository();
        await SocialExportManager(
          dataExportRepository: repo,
        ).exportMessages('user-uid');

        expect(
          repo.capturedMaxConversations,
          ExportPaginationHelper.getLimitForType('conversations'),
        );
        expect(
          repo.capturedMaxMessagesPerConversation,
          ExportPaginationHelper.getLimitForType('messages_per_conversation'),
        );
      },
    );

    test(
      'the chat-groups leg is composed into the section, and a healthy leg '
      'leaves no failure marker (BUT-1838)',
      () async {
        // The leg lives in its own class and has its own suite, so everything
        // ABOUT it is covered — but the line that puts it in the bundle was
        // observable from no test at all: `chat_group_export_test.dart`
        // constructs the class directly, and nothing here read `chat_groups`.
        // Deleting that line reddened nothing while the whole section
        // disappeared from the Art. 15 bundle.
        //
        // The `error_code` assertion is the fail-quiet guard: an unoverridden
        // `exportChatGroups` on the fake sends the leg down its catch branch,
        // which `addAll`s a section-root `error_code` beside a perfectly good
        // conversations list. `DataExportService` reads that as "the messages
        // section may be incomplete", so the state every test in this file was
        // silently in must be one a test can see.
        const userId = 'user-uid';
        const groupRow = {
          'group_id': 'chat-group-1',
          'name': 'Middagsgänget',
          'conversation_id': 'conv1',
          'created_by': 'other-uid',
          'admin_ids': ['other-uid'],
          'you_were_added_by': 'other-uid',
        };
        final repo = _FakeDataExportRepository(chatGroups: const [groupRow]);

        final result = await SocialExportManager(
          dataExportRepository: repo,
        ).exportMessages(userId);

        expect(
          result['chat_groups'],
          [groupRow],
          reason:
              'the leg reaches the bundle through this section and nowhere '
              'else — who added the requester to a group lives in no other '
              'part of the export',
        );
        expect(
          result.containsKey('error_code'),
          isFalse,
          reason:
              'a leg that succeeded must not make the section announce itself '
              'as possibly incomplete at bundle level',
        );
        // No cap is forwarded, so the section rides the repository's own
        // implicit default (100 groups) with no N+1 truncation probe.
        // When a cap starts being forwarded this reddens, which is where the
        // truncation flag has to be added rather than quietly capping a
        // bundle that asserts it is complete.
        expect(repo.capturedMax['exportChatGroups'], -1);
      },
    );

    test(
      'a double failure keeps BOTH codes: the chat-groups one under its own '
      'key, the louder conversations one at section root (BUT-1862)',
      () async {
        // The defect: `messagesData.addAll(chatGroupsResult)` merged a map that
        // reports failure under the SAME generic `error_code` this section
        // already uses, and `addAll` overwrites. So when both legs failed, the
        // root key named only the chat-groups one.
        //
        // `DataExportService` builds ONE warning per section from that root
        // key, so the losing code produced no bundle-level warning. (It was not
        // erased from the bundle: the conversations code also lands per
        // conversation, which is what the BUT-1838 branch above exists to do.)
        // `??=` alone would only have swapped which of the two goes unwarned.
        //
        // Both legs fail here: the conversation row carries the marker the
        // repository sets when a messages read fails, and `failChatGroups`
        // throws from the fake's `exportChatGroups`, which is the real input to
        // the production catch.
        const userId = 'user-uid';
        final manager = SocialExportManager(
          dataExportRepository: _FakeDataExportRepository(
            failChatGroups: true,
            conversations: [
              {
                'id': 'unreadable',
                'data': {'title': 'Tråd som inte gick att läsa'},
                'messages': const <Map<String, dynamic>>[],
                'error_code': 'conversation-messages-read-failed',
              },
            ],
          ),
        );

        final result = await manager.exportMessages(userId);

        expect(
          result['chat_groups_error_code'],
          'chat-groups-export-failed',
          reason:
              'the chat-groups failure must survive under its own key however '
              'the generic one is resolved — this is the half `??=` alone '
              'would still have lost',
        );
        expect(
          result['error_code'],
          'conversation-messages-read-failed',
          reason:
              'an unreadable conversation is the louder claim and keeps the '
              'section-root key, which is the only one DataExportService '
              'turns into a warning',
        );
        // BUT-2014 flips what this pins. It used to assert the key SURVIVES
        // the code being lifted out, which was the right thing to pin while
        // the failure branch still shipped an empty list. That branch now
        // omits the key, so the same requirement — the merge must not invent
        // a payload — is pinned as absence.
        expect(result.containsKey('chat_groups'), isFalse);
        // The note must not describe a section that is not here.
        expect(
          result['data_minimisation'],
          contains('could not be read on this export'),
        );
      },
    );

    test(
      'a chat-groups-only failure takes the section-root code, so the bundle '
      'still warns',
      () async {
        // The `??=` on the root key is pinned only in its YIELDING direction
        // by the double-failure test above, where the conversations branch has
        // already claimed the key. Deleting that line entirely left the whole
        // suite green.
        //
        // BUT-2014 raised what that costs. The failure branch no longer ships
        // an empty `chat_groups` list, so the root `error_code` is the only
        // structural signal the section was attempted at all: without it
        // `DataExportService` emits no warning and the bundle simply has no
        // chat-groups section, silently.
        const userId = 'user-uid';
        final result = await SocialExportManager(
          dataExportRepository: _FakeDataExportRepository(
            failChatGroups: true,
            conversations: [
              {
                'id': 'c1',
                'data': {'title': 'Frisk tråd'},
                'messages': const <Map<String, dynamic>>[],
              },
            ],
          ),
        ).exportMessages(userId);

        expect(
          result['error_code'],
          'chat-groups-export-failed',
          reason:
              'no louder claim took the root key, so the `??=` must FIRE — '
              'it is what turns this into a bundle-level warning',
        );
        expect(result['chat_groups_error_code'], 'chat-groups-export-failed');
        expect(result.containsKey('chat_groups'), isFalse);
        expect(
          result['data_minimisation'],
          contains('could not be read on this export'),
        );
        // BUT-2055. The note points the subject at a sibling key by NAME. The
        // key assertion above and this one are one requirement in two halves:
        // renaming the key while leaving the prose sends the reader of an
        // Art. 15 bundle to a field the bundle does not carry.
        expect(
          result['data_minimisation'],
          contains('chat_groups_error_code'),
          reason:
              'the prose names the key, so the two must be renamed together',
        );
      },
    );

    test(
      'carries a per-conversation messages_truncated flag through, and omits '
      'it on complete conversations',
      () async {
        // The manager's copy is correct and this pins it.
        const userId = 'user-uid';
        final manager = SocialExportManager(
          dataExportRepository: _FakeDataExportRepository(
            conversations: [
              {
                'id': 'clipped',
                'data': {'title': 'Long thread'},
                'messages': [
                  {
                    'id': 'm1',
                    'data': {'senderId': userId, 'text': 'hej'},
                  },
                ],
                'messages_truncated': true,
              },
              {
                'id': 'complete',
                'data': {'title': 'Short thread'},
                'messages': [
                  {
                    'id': 'm2',
                    'data': {'senderId': userId, 'text': 'hej igen'},
                  },
                ],
                'messages_truncated': false,
              },
            ],
          ),
        );

        final result = await manager.exportMessages(userId);

        final conversations = (result['conversations'] as List)
            .cast<Map<String, dynamic>>();
        final clipped = conversations.firstWhere(
          (c) => c['conversation_id'] == 'clipped',
        );
        final complete = conversations.firstWhere(
          (c) => c['conversation_id'] == 'complete',
        );

        expect(clipped['messages_truncated'], isTrue);
        // Omitted rather than `false`, matching the section-root convention.
        expect(complete.containsKey('messages_truncated'), isFalse);
        // Positive control: the absence above is not a build that fell over.
        expect((complete['messages'] as List), hasLength(1));
      },
    );

    // BUT-2413. Votes are read once by the erasure's predicate and placed by
    // message id: beside an exported message, in the withheld list, or in the
    // section-level list for a message the section does not hold.
    Map<String, dynamic> voteRow(String messageId, String optionId) => {
      'message_id': messageId,
      'data': {
        'voterId': 'user-uid',
        'optionIds': [optionId],
        // A server timestamp in production; `JsonEncoder.convert` throws on
        // one, so the facade must sanitise it.
        'votedAt': Timestamp.fromDate(DateTime.utc(2026, 10, 19)),
      },
    };

    test('places every vote: beside its message, or under '
        'your_poll_votes_on_other_messages', () async {
      const userId = 'user-uid';
      final repo = _FakeDataExportRepository(
        conversations: [
          {
            'id': 'c1',
            'data': {'title': 'Middag'},
            'messages': [
              {
                'id': 'm-poll',
                'data': {'senderId': 'other-uid', 'content': 'Vad äter vi?'},
              },
              // Hole 1: a share card, metadata without `poll`.
              {
                'id': 'm-share',
                'data': {
                  'senderId': 'other-uid',
                  'metadata': {'recipeId': 'r1'},
                },
              },
              {
                'id': 'm-plain',
                'data': {'senderId': userId, 'content': 'hej'},
              },
            ],
          },
        ],
        pollVotes: [
          voteRow('m-poll', 'opt-a'),
          voteRow('m-share', 'opt-b'),
          // Hole 2: a message the conversation read never returned (sent
          // before the requester joined, or in a chat they left).
          voteRow('m-before-joined', 'opt-c'),
        ],
      );
      final result = await SocialExportManager(
        dataExportRepository: repo,
      ).exportMessages(userId);

      final rows =
          ((result['conversations'] as List).single
                  as Map<String, dynamic>)['messages']
              as List;
      Map<String, dynamic> row(String id) =>
          rows.cast<Map<String, dynamic>>().firstWhere(
            (r) => r['message_id'] == id,
          );
      expect(
        (row('m-poll')['your_poll_vote'] as Map)['optionIds'],
        ['opt-a'],
      );
      expect(
        (row('m-share')['your_poll_vote'] as Map)['optionIds'],
        ['opt-b'],
      );
      expect(row('m-plain').containsKey('your_poll_vote'), isFalse);

      final other = (result['your_poll_votes_on_other_messages'] as List)
          .cast<Map<String, dynamic>>();
      expect(other.map((v) => v['message_id']), ['m-before-joined']);
      expect((other.single['your_poll_vote'] as Map)['optionIds'], ['opt-c']);
      expect(
        (other.single['your_poll_vote'] as Map)['votedAt'],
        isNot(isA<Timestamp>()),
      );
      expect(jsonEncode(result), isA<String>());

      expect(repo.capturedMax['exportPollVotesByUser'], 2001);
      expect(result.containsKey('poll_votes_truncated'), isFalse);
      expect(result.containsKey('poll_votes_error_code'), isFalse);
      expect(result.containsKey('error_code'), isFalse);
      expect(
        result['data_minimisation'],
        contains('your_poll_votes_on_other_messages'),
      );
    });

    test('a user with no stray votes gets no other-messages list', () async {
      final result = await SocialExportManager(
        dataExportRepository: _FakeDataExportRepository(
          conversations: [
            {
              'id': 'c1',
              'data': {'title': 'Middag'},
              'messages': [
                {
                  'id': 'm-poll',
                  'data': {'senderId': 'other-uid'},
                },
              ],
            },
          ],
          pollVotes: [voteRow('m-poll', 'opt-a')],
        ),
      ).exportMessages('user-uid');

      expect(result.containsKey('your_poll_votes_on_other_messages'), isFalse);
    });

    test('past the cap the section says it is clipped', () async {
      final result = await SocialExportManager(
        dataExportRepository: _FakeDataExportRepository(
          pollVotes: [for (var i = 0; i < 2001; i++) voteRow('m-$i', 'opt-a')],
        ),
      ).exportMessages('user-uid');

      expect(result['poll_votes_truncated'], isTrue);
      expect(
        result['your_poll_votes_on_other_messages'] as List,
        hasLength(2000),
      );
    });

    test('a failed vote read is reported, and the conversations still '
        'export', () async {
      final result = await SocialExportManager(
        dataExportRepository: _FakeDataExportRepository(
          failPollVotes: true,
          conversations: [
            {
              'id': 'c1',
              'data': {'title': 'Middag'},
              'messages': [
                {
                  'id': 'm1',
                  'data': {'senderId': 'user-uid', 'content': 'hej'},
                },
              ],
            },
          ],
        ),
      ).exportMessages('user-uid');

      expect(result['poll_votes_error_code'], 'poll-votes-read-failed');
      expect(result['error_code'], 'poll-votes-read-failed');
      expect(result.containsKey('error'), isFalse);
      expect(result['total_messages'], 1);
      expect(
        result['data_minimisation'],
        isNot(contains('your_poll_votes_on_other_messages')),
      );
      expect(result['data_minimisation'], contains('poll_votes_error_code'));
      expect(
        result['data_minimisation'],
        isNot(contains('your_poll_votes_on_withheld_messages')),
      );
    });

    test('a conversation failure keeps the root error_code', () async {
      final result = await SocialExportManager(
        dataExportRepository: _FakeDataExportRepository(
          failPollVotes: true,
          conversations: [
            {
              'id': 'c1',
              'data': {'title': 'Trasig'},
              'messages': const <Map<String, dynamic>>[],
              'messages_truncated': false,
              'error_code': 'conversation-messages-read-failed',
            },
          ],
        ),
      ).exportMessages('user-uid');

      expect(result['error_code'], 'conversation-messages-read-failed');
      expect(result['poll_votes_error_code'], 'poll-votes-read-failed');
    });

    // BUT-1955. Another participant's duplicate-guard row is withheld, but a
    // vote the requester cast on it is their own record.
    test(
      'keeps the requester\'s vote on a withheld row without keeping the row',
      () async {
        const userId = 'user-uid';
        final manager = SocialExportManager(
          dataExportRepository: _FakeDataExportRepository(
            conversations: [
              {
                'id': 'conv1',
                'data': {'title': 'Middagsplaner'},
                'messages': [
                  {
                    'id': 'm-withheld-voted',
                    'data': {
                      'senderId': 'other-uid',
                      'type': 'duplicateBlocked',
                      'content': '',
                    },
                  },
                  {
                    'id': 'm-withheld-unvoted',
                    'data': {
                      'senderId': 'other-uid',
                      'type': 'duplicateBlocked',
                      'content': '',
                    },
                  },
                  {
                    'id': 'm-kept-voted',
                    'data': {'senderId': 'other-uid', 'text': 'Vad äter vi?'},
                  },
                ],
              },
              {
                'id': 'conv2',
                'data': {'title': 'Ingen röst'},
                'messages': [
                  {
                    'id': 'm-only-withheld',
                    'data': {
                      'senderId': 'other-uid',
                      'type': 'duplicateBlocked',
                      'content': '',
                    },
                  },
                ],
              },
            ],
            pollVotes: [
              {
                'message_id': 'm-withheld-voted',
                'data': {
                  'voterId': userId,
                  'optionIds': ['opt-a'],
                  'votedAt': Timestamp.fromDate(DateTime.utc(2026, 8, 26)),
                },
              },
              {
                'message_id': 'm-kept-voted',
                'data': {
                  'voterId': userId,
                  'optionIds': ['opt-b'],
                },
              },
            ],
          ),
        );

        final result = await manager.exportMessages(userId);
        final conversations = (result['conversations'] as List)
            .cast<Map<String, dynamic>>();
        final conv1 = conversations.firstWhere(
          (c) => c['conversation_id'] == 'conv1',
        );
        final conv2 = conversations.firstWhere(
          (c) => c['conversation_id'] == 'conv2',
        );

        final rows = (conv1['messages'] as List).cast<Map<String, dynamic>>();
        expect(rows.map((r) => r['message_id']), ['m-kept-voted']);
        expect(conv1['message_count'], 1);
        expect(rows.single['your_poll_vote'], {
          'voterId': userId,
          'optionIds': ['opt-b'],
        });

        final lifted = (conv1['your_poll_votes_on_withheld_messages'] as List)
            .cast<Map<String, dynamic>>();
        expect(lifted, hasLength(1));
        expect(
          lifted.single.keys,
          unorderedEquals(['message_id', 'your_poll_vote']),
        );
        expect(lifted.single['message_id'], 'm-withheld-voted');
        final vote = lifted.single['your_poll_vote'] as Map<String, dynamic>;
        expect(vote['optionIds'], ['opt-a']);
        expect(vote['votedAt'], isNot(isA<Timestamp>()));

        expect(
          conv2.containsKey('your_poll_votes_on_withheld_messages'),
          isFalse,
        );
        expect(
          result['data_minimisation'],
          contains('your_poll_votes_on_withheld_messages'),
        );
      },
    );
  });

  group('SocialExportManager.exportSharedContent (BUT-1438)', () {
    test('includes shared recipes and menus received, with totals', () async {
      final manager = SocialExportManager(
        dataExportRepository: _FakeDataExportRepository(
          sharedRecipes: [
            {
              'id': 'sr1',
              'data': {'title': 'Pasta'},
            },
          ],
          sharedMenus: [
            {
              'id': 'sm1',
              'data': {'name': 'Week 1'},
            },
          ],
        ),
      );

      final result = await manager.exportSharedContent('user-uid');

      expect(result['shared_recipes_received'], [
        {
          'share_id': 'sr1',
          'data': {'title': 'Pasta'},
        },
      ]);
      expect(result['shared_menus_received'], [
        {
          'menu_id': 'sm1',
          'data': {'name': 'Week 1'},
        },
      ]);
      expect(result['total_shared_recipes'], 1);
      expect(result['total_shared_menus'], 1);
    });
  });

  /// BUT-1775 — the SAME verdict as BUT-1772, three sections further down.
  /// `shared_content` documents carry `sharedByAvatarUrl`, so when a friend
  /// shared a recipe or a menu with you their profile-picture URL landed
  /// verbatim in your bundle while the conversations section had just stopped
  /// shipping exactly that. Both now go through one helper.
  group('SocialExportManager shared-content redaction (BUT-1775)', () {
    const userId = 'user-uid';
    const otherUid = 'other-uid';
    const otherAvatar = 'https://example.test/avatars/other-uid.jpg';
    const ownAvatar = 'https://example.test/avatars/user-uid.jpg';

    SocialExportManager buildManager() => SocialExportManager(
      dataExportRepository: _FakeDataExportRepository(
        sharedRecipes: [
          {
            'id': 'sr1',
            'data': {
              'title': 'Pasta',
              'sharedByUserId': otherUid,
              'sharedByDisplayName': 'Anna',
              'sharedByAvatarUrl': otherAvatar,
            },
          },
          {
            'id': 'sr2',
            'data': {
              'title': 'Pannkakor',
              'sharedByUserId': userId,
              'sharedByDisplayName': 'Malin',
              'sharedByAvatarUrl': ownAvatar,
            },
          },
        ],
        sharedMenus: [
          {
            'id': 'sm1',
            'data': {
              'title': 'Veckans meny',
              'sharedByUserId': otherUid,
              'sharedByDisplayName': 'Anna',
              'sharedByAvatarUrl': otherAvatar,
            },
          },
        ],
      ),
    );

    test(
      'another person s avatar URL appears NOWHERE in the section',
      () async {
        final result = await buildManager().exportSharedContent(userId);

        expect(
          json.encode(result),
          isNot(contains(otherAvatar)),
          reason:
              'an avatar URL keeps resolving long after the sharer leaves the '
              'app, and the recipient of the export gains nothing from it',
        );
      },
    );

    test('the requester s OWN avatar URL is kept', () async {
      final result = await buildManager().exportSharedContent(userId);
      final own =
          (result['shared_recipes_received'] as List)[1]
              as Map<String, dynamic>;

      expect(
        (own['data'] as Map)['sharedByAvatarUrl'],
        ownAvatar,
        reason: 'withholding the subject s own data is the opposite failure',
      );
    });

    test('the sharer s NAME and id are kept — only the picture goes', () async {
      final result = await buildManager().exportSharedContent(userId);
      final row =
          (result['shared_menus_received'] as List).single
              as Map<String, dynamic>;
      final data = row['data'] as Map<String, dynamic>;

      expect(data['sharedByDisplayName'], 'Anna');
      expect(data['sharedByUserId'], otherUid);
      expect(data['title'], 'Veckans meny');
      expect(data.containsKey('sharedByAvatarUrl'), isFalse);
    });

    test('a sent copy keeps its title and sender, not its recipe '
        '(BUT-2660)', () async {
      final result = await SocialExportManager(
        dataExportRepository: _FakeDataExportRepository(
          sharedRecipes: [
            {
              'id': 'rc_1',
              'data': {
                'recipeTitle': 'Pasta',
                'copySenderId': otherUid,
                'sharedByDisplayName': 'Anna',
                'shareMessage': 'Prova',
                'recipeCopy': {
                  'ingredients': ['hemlig sås'],
                },
              },
            },
          ],
        ),
      ).exportSharedContent(userId);
      final row = (result['shared_recipes_received'] as List).single as Map;
      expect(row['data'], {
        'recipeTitle': 'Pasta',
        'copySenderId': otherUid,
        'sharedByDisplayName': 'Anna',
        'shareMessage': 'Prova',
      });
      expect(
        result['data_minimisation'],
        contains('The ingredients and steps of a recipe sent to you as a copy'),
      );
    });

    /// FAIL CLOSED, same rule as the conversations section: a row whose owner
    /// id is missing or of an unexpected type is treated as somebody else's.
    /// Passing it through would ship the URL while the section's
    /// `data_minimisation` line claims it was removed.
    test('a row with no recognisable sharedByUserId is stripped', () async {
      final manager = SocialExportManager(
        dataExportRepository: _FakeDataExportRepository(
          sharedRecipes: [
            {
              'id': 'sr1',
              'data': {'title': 'Pasta', 'sharedByAvatarUrl': otherAvatar},
            },
          ],
        ),
      );

      final result = await manager.exportSharedContent(userId);

      expect(json.encode(result), isNot(contains(otherAvatar)));
    });

    test('the section states what it dropped', () async {
      final result = await buildManager().exportSharedContent(userId);

      expect(
        result['data_minimisation'] as String,
        contains('profile picture'),
        reason: 'a bundle that silently redacts states something false',
      );
    });
  });

  // BUT-2169: a block moves a recipient into `blockHeldUserIds`/`blockHeld`
  // on the row.
  group('SocialExportManager shared-content block-hold strip (BUT-2169)', () {
    const userId = 'user-uid';
    const blockerUid = 'blocker-uid';

    Map<String, dynamic> heldRow(String id) => {
      'id': id,
      'data': {
        'title': 'Delat',
        'sharedByUserId': userId,
        'sharedToUserIds': [userId],
        'blockHeldUserIds': [blockerUid],
        'blockHeld': {
          blockerUid: {'member': null},
        },
      },
    };

    test('no received leg exports who a block took off the row', () async {
      final manager = SocialExportManager(
        dataExportRepository: _FakeDataExportRepository(
          sharedRecipes: [heldRow('sr1')],
          sharedMenus: [heldRow('sm1')],
          sharedShoppingLists: [heldRow('sl1')],
        ),
      );

      final result = await manager.exportSharedContent(userId);

      for (final key in const [
        'shared_recipes_received',
        'shared_menus_received',
        'shared_shopping_lists_received',
      ]) {
        final rows = result[key] as List;
        expect(rows, hasLength(1), reason: '$key must carry the row');
        final data = (rows.single as Map)['data'] as Map;
        expect(data['title'], 'Delat', reason: '$key keeps the content');
        expect(data.containsKey('blockHeldUserIds'), isFalse, reason: key);
        expect(data.containsKey('blockHeld'), isFalse, reason: key);
      }
      // A note claiming everything else was kept would be false on these rows.
      expect(
        result['data_minimisation'] as String,
        isNot(contains('as it was stored')),
      );
    });
  });

  group('SocialExportManager.exportBlocks (BUT-1438/BUT-2018)', () {
    test('includes the blocks you placed, sanitized for JSON', () async {
      // Unlike other record types, blocks pass the whole raw map through
      // sanitizeForJson with no id/data envelope.
      //
      // BUT-2000: seeded as `BlockRecord.toFirestore()` stores it — a LOCAL
      // `toIso8601String()` string, not a `DateTime`. A `DateTime` fixture
      // reaches `sanitizeForJson`'s own Timestamp/DateTime arm and never the
      // string arm the normalisation exists for, so it left that branch
      // unexercised in this suite while asserting the field was handled.
      final blockedAt = DateTime(2026, 1, 2, 3, 4, 5);
      final manager = SocialExportManager(
        dataExportRepository: _FakeDataExportRepository(
          outgoingBlocks: [
            {'blockedUserId': 'x', 'blockedAt': blockedAt.toIso8601String()},
          ],
        ),
      );

      final result = await manager.exportBlocks('user-uid');

      expect(result['outgoing_blocks'], [
        {
          'blockedUserId': 'x',
          'blockedAt': blockedAt.toUtc().toIso8601String(),
        },
      ]);
      expect(
        result.containsKey('error_code'),
        isFalse,
        reason: 'nothing failed, so the section must not warn about itself',
      );
    });

    // BUT-2018. Malin decided 2026-09-05 that the bundle must not tell a
    // requester who blocked them, nor how many people did.
    test('no incoming-direction key ships under three spellings', () async {
      final manager = SocialExportManager(
        dataExportRepository: _FakeDataExportRepository(
          outgoingBlocks: [
            {'blockedUserId': 'x'},
          ],
        ),
      );

      final result = await manager.exportBlocks('user-uid');

      // Keyed on the whole encoded section rather than on one absent key, so
      // a count or an error stub is caught alongside the list itself. Three
      // spellings the section must never contain. A return under a key none
      // of them matches is caught by nothing here or in the cascade guard.
      final encoded = json.encode(result);
      expect(encoded, isNot(contains('incoming')));
      expect(encoded, isNot(contains('blocked_by')));
      expect(encoded, isNot(contains('blockerUserId')));
    });

    // The other half of the failure contract. `a refused read…` pins that an
    // unreadable direction emits NO key; this pins that a readable empty one
    // emits the key with an empty list.
    test('an empty successful read still ships the key', () async {
      final result = await SocialExportManager(
        dataExportRepository: _FakeDataExportRepository(),
      ).exportBlocks('user-uid');

      expect(result.containsKey('outgoing_blocks'), isTrue);
      expect(result['outgoing_blocks'], isEmpty);
      expect(result.containsKey('error_code'), isFalse);
      expect(result.containsKey('error'), isFalse);
    });

    // The note is the Art. 12(1) half: an omission the subject cannot see is
    // a gap rather than a minimisation decision.
    test('states the omission and its legal basis', () async {
      final manager = SocialExportManager(
        dataExportRepository: _FakeDataExportRepository(),
      );

      final result = await manager.exportBlocks('user-uid');

      expect(result['data_minimisation'], contains('Article 15(4)'));
      expect(result['data_minimisation'], contains('blocked YOU'));
    });

    // The note's UNCONDITIONALITY is the control, not its presence: a
    // sentence that appeared only when somebody had blocked the requester
    // would reconstruct the withheld fact from its own presence. Identical
    // bytes across an empty read, a populated one and a refusal is what
    // proves the section cannot leak that way.
    test('the omission note is byte-identical on every path', () async {
      final empty = await SocialExportManager(
        dataExportRepository: _FakeDataExportRepository(),
      ).exportBlocks('user-uid');

      final populated = await SocialExportManager(
        dataExportRepository: _FakeDataExportRepository(
          outgoingBlocks: [
            {'blockedUserId': 'x'},
          ],
        ),
      ).exportBlocks('user-uid');

      final failingRepo = _FakeDataExportRepository()
        ..failOutgoingBlocks = true;
      final refused = await SocialExportManager(
        dataExportRepository: failingRepo,
      ).exportBlocks('user-uid');

      expect(populated['data_minimisation'], empty['data_minimisation']);
      expect(refused['data_minimisation'], empty['data_minimisation']);
      expect(empty['data_minimisation'], isNotNull);
    });

    test(
      'a refused read is the outright failure, with no list beside it',
      () async {
        final repo = _FakeDataExportRepository(
          outgoingBlocks: [
            {'blockedUserId': 'x'},
          ],
        )..failOutgoingBlocks = true;

        final result = await SocialExportManager(
          dataExportRepository: repo,
        ).exportBlocks('user-uid');

        expect(result['error'], 'Blocked users could not be exported.');
        expect(result['error_code'], 'blocks-export-failed');
        // No empty list beside the failure marker: `outgoing_blocks: []` reads
        // as "you have blocked nobody", which the section cannot know.
        expect(result.containsKey('outgoing_blocks'), isFalse);
        expect(
          json.encode(result),
          isNot(contains('permission-denied')),
          reason: "a raw exception string can carry another subject's uid",
        );
      },
    );
  });

  // BUT-1698: these sections applied their caps SILENTLY — no `truncated` key
  // whatsoever — so a user at or over a cap received a clipped Article 15/20
  // bundle presented as complete. They now run the same N+1 probe the
  // preferences sections use (BUT-1662): fetch cap + 1, flag only when a row
  // beyond the cap actually exists, trim to the cap. `data_export_service`
  // rolls a section-root `truncated` into `truncated_collections` verbatim, so
  // this key IS the completeness signal the user sees.
  group('SocialExportManager.exportFriends truncation (BUT-1698)', () {
    final friendCap = ExportPaginationHelper.getLimitForType('friends');
    final requestCap = ExportPaginationHelper.getLimitForType(
      'friend_requests',
    );
    final categoryCap = ExportPaginationHelper.getLimitForType(
      'friend_categories',
    );

    SocialExportManager managerWith({
      int friends = 0,
      int sent = 0,
      int received = 0,
    }) => SocialExportManager(
      dataExportRepository: _FakeDataExportRepository(
        friends: List.generate(friends, (i) => _cappedRow('f', i)),
        sentRequests: List.generate(sent, (i) => _cappedRow('s', i)),
        receivedRequests: List.generate(received, (i) => _cappedRow('r', i)),
      ),
    );

    test('omits truncated when every leg sits exactly at its cap', () async {
      // Boundary: "exactly `cap` records exist" is a COMPLETE export. Deriving
      // the flag from `length >= cap` would stamp it truncated and tell the
      // user data was withheld when none was.
      final result = await managerWith(
        friends: friendCap,
        sent: requestCap,
        received: requestCap,
      ).exportFriends('user-uid');

      expect((result['friends'] as List).length, friendCap);
      expect(result['total_friends'], friendCap);
      expect(result['total_pending_sent'], requestCap);
      expect(result['total_pending_received'], requestCap);
      expect(result.containsKey('truncated'), isFalse);
    });

    test('flags truncated and trims when the FRIENDS leg is over', () async {
      final result = await managerWith(
        friends: friendCap + 1,
        sent: 2,
        received: 2,
      ).exportFriends('user-uid');

      final friends = (result['friends'] as List).cast<Map<String, dynamic>>();
      expect(result['truncated'], isTrue);
      expect(friends.length, friendCap);
      expect(result['total_friends'], friendCap);
      // The probe row must not reach the bundle.
      expect(
        friends.map((f) => f['friend_id']),
        isNot(contains('f$friendCap')),
      );
    });

    test('flags truncated when only the SENT-requests leg is over', () async {
      // Each leg carries the cap independently, so the OR needs a positive
      // case per leg — a collapse to a single leg would ship silently.
      final result = await managerWith(
        friends: 2,
        sent: requestCap + 1,
        received: 2,
      ).exportFriends('user-uid');

      expect(result['truncated'], isTrue);
      expect(result['total_pending_sent'], requestCap);
      expect(result['total_pending_received'], 2);
    });

    test(
      'flags truncated when only the RECEIVED-requests leg is over',
      () async {
        final result = await managerWith(
          friends: 2,
          sent: 2,
          received: requestCap + 1,
        ).exportFriends('user-uid');

        expect(result['truncated'], isTrue);
        expect(result['total_pending_received'], requestCap);
        expect(result['total_pending_sent'], 2);
      },
    );

    test('forwards cap + 1 to each capped repository query', () async {
      final repo = _FakeDataExportRepository();
      await SocialExportManager(
        dataExportRepository: repo,
      ).exportFriends('user-uid');

      // Whole-map equality rather than per-field checks: it proves per-leg
      // forwarding AND that every read this section makes is accounted for.
      expect(repo.capturedMax, {
        'exportFriendsSubcollection': friendCap + 1,
        'exportSocialRequestsSent': requestCap + 1,
        'exportSocialRequestsReceived': requestCap + 1,
        'exportFriendCategories': categoryCap + 1,
      });
    });
  });

  // BUT-1798. A shopping-list share embeds a whole COPY of the sender's list,
  // and the section's top-level avatar strip never reaches inside it:
  // `memberPermissions` is keyed by uid, and every item carries three
  // uid + displayName pairs. Malin's explicit call, 2026-08-01 — other members'
  // UIDs and permission levels stay, their display names go, matching her
  // BUT-1732 decision for `unified_shared_shopping_lists`. Her own name is kept.
  group('exportSharedContent — shared shopping lists (BUT-1798)', () {
    const userId = 'user-uid';
    const otherUid = 'other-uid';

    SocialExportManager buildManager() => SocialExportManager(
      dataExportRepository: _FakeDataExportRepository(
        sharedShoppingLists: [
          {
            'id': 'sl1',
            'data': {
              'contentType': 'shopping_list',
              'title': 'Helghandling',
              'sharedByUserId': otherUid,
              'sharedByDisplayName': 'Anna',
              // Production writes this on every shopping-list share. Without it
              // here, deleting the avatar strip from this one leg leaves the
              // suite green while another person's photo URL ships — the same
              // shape as the menu-avatar strip that was dead code for a year.
              'sharedByAvatarUrl': 'https://example.test/anna.jpg',
              'sharedToUserIds': [userId, otherUid],
              'listData': {
                'name': 'Helghandling',
                'ownerId': otherUid,
                'ownerDisplayName': 'Anna',
                'lastActivityByUserId': otherUid,
                'lastActivityByDisplayName': 'Anna',
                'memberPermissions': {otherUid: 'editor', userId: 'viewer'},
                'items': [
                  {
                    'name': 'Mjölk',
                    'addedByUserId': otherUid,
                    'addedByDisplayName': 'Anna',
                    'purchasedByUserId': userId,
                    'purchasedByDisplayName': 'Malin',
                    // The sixth name field. It was missing from both the walk
                    // and this fixture on day one, so the "Anna appears
                    // nowhere" assertion passed vacuously while a third
                    // party's name shipped.
                    'assignedToUserId': otherUid,
                    'assignedToDisplayName': 'Anna',
                    'lastModifiedByUserId': otherUid,
                    'lastModifiedByDisplayName': 'Anna',
                  },
                ],
              },
            },
          },
        ],
      ),
    );

    test('the section ships at all — it never has before', () async {
      final result = await buildManager().exportSharedContent(userId);
      expect((result['shared_shopping_lists_received'] as List), hasLength(1));
      expect(result['total_shared_shopping_lists'], 1);
    });

    test('another member s name is gone from the nested list copy', () async {
      final result = await buildManager().exportSharedContent(userId);
      final row =
          (result['shared_shopping_lists_received'] as List).single
              as Map<String, dynamic>;
      final listData =
          (row['data'] as Map<String, dynamic>)['listData']
              as Map<String, dynamic>;

      expect(
        json.encode(listData),
        isNot(contains('Anna')),
        reason:
            'the nested listData copy is the whole point — a top-level strip '
            'leaves the owner name, the activity name and every per-item name',
      );
      expect(listData.containsKey('ownerDisplayName'), isFalse);
      expect(listData.containsKey('lastActivityByDisplayName'), isFalse);
      // Key ABSENCE, not a null value — a present-but-null key would satisfy
      // the weaker assertion while the field still rode along in the payload.
      final item = (listData['items'] as List).single as Map;
      expect(item.containsKey('addedByDisplayName'), isFalse);
      expect(item.containsKey('assignedToDisplayName'), isFalse);
      expect(item.containsKey('lastModifiedByDisplayName'), isFalse);
      expect(
        item.containsKey('purchasedByDisplayName'),
        isTrue,
        reason: 'the requester bought it — their own name is deliberately kept',
      );
    });

    test('the sharer s AVATAR is stripped on this leg too', () async {
      final result = await buildManager().exportSharedContent(userId);
      expect(
        json.encode(result['shared_shopping_lists_received']),
        isNot(contains('anna.jpg')),
        reason:
            'the deviation entry claims the avatar strip covers the '
            'shopping-list rows; without a fixture that carries one, that '
            'claim is unpinned',
      );
    });

    test(
      'the SHARER s own name on the wrapper is kept (her 2026-08-01 call)',
      () async {
        final result = await buildManager().exportSharedContent(userId);
        final row =
            (result['shared_shopping_lists_received'] as List).single
                as Map<String, dynamic>;

        expect(
          (row['data'] as Map)['sharedByDisplayName'],
          'Anna',
          reason:
              'the wrapper name is the decided keep; only the nested roster goes',
        );
      },
    );

    test('their UIDs and permission levels are KEPT', () async {
      final result = await buildManager().exportSharedContent(userId);
      final encoded = json.encode(result['shared_shopping_lists_received']);
      expect(encoded, contains(otherUid));
      expect(encoded, contains('editor'));
    });

    test('the requester s OWN name survives', () async {
      final result = await buildManager().exportSharedContent(userId);
      expect(
        json.encode(result['shared_shopping_lists_received']),
        contains('Malin'),
        reason: 'withholding the subject s own data is the opposite failure',
      );
    });
  });

  group('SocialExportManager.exportSharedContent truncation (BUT-1698)', () {
    final recipeCap = ExportPaginationHelper.getLimitForType('recipes');
    final menuCap = ExportPaginationHelper.getLimitForType('menus');

    SocialExportManager managerWith({int recipes = 0, int menus = 0}) =>
        SocialExportManager(
          dataExportRepository: _FakeDataExportRepository(
            sharedRecipes: List.generate(recipes, (i) => _cappedRow('sr', i)),
            sharedMenus: List.generate(menus, (i) => _cappedRow('sm', i)),
          ),
        );

    test('omits truncated when both legs sit exactly at their cap', () async {
      final result = await managerWith(
        recipes: recipeCap,
        menus: menuCap,
      ).exportSharedContent('user-uid');

      expect(result['total_shared_recipes'], recipeCap);
      expect(result['total_shared_menus'], menuCap);
      expect(result.containsKey('truncated'), isFalse);
    });

    test('flags truncated and trims when the RECIPES leg is over', () async {
      final result = await managerWith(
        recipes: recipeCap + 1,
        menus: 1,
      ).exportSharedContent('user-uid');

      final recipes = (result['shared_recipes_received'] as List)
          .cast<Map<String, dynamic>>();
      expect(result['truncated'], isTrue);
      expect(recipes.length, recipeCap);
      expect(result['total_shared_recipes'], recipeCap);
      expect(
        recipes.map((r) => r['share_id']),
        isNot(contains('sr$recipeCap')),
      );
    });

    test('flags truncated when only the MENUS leg is over', () async {
      final result = await managerWith(
        recipes: 1,
        menus: menuCap + 1,
      ).exportSharedContent('user-uid');

      expect(result['truncated'], isTrue);
      expect(result['total_shared_menus'], menuCap);
      expect(result['total_shared_recipes'], 1);
    });

    test('forwards cap + 1 to each capped repository query', () async {
      final repo = _FakeDataExportRepository();
      await SocialExportManager(
        dataExportRepository: repo,
      ).exportSharedContent('user-uid');

      expect(repo.capturedMax, {
        'exportSharedRecipesReceived': recipeCap + 1,
        'exportSharedMenusReceived': menuCap + 1,
        // BUT-1798: the third leg forwards its own cap like the other two.
        'exportSharedShoppingListsReceived':
            ExportPaginationHelper.getLimitForType('shopping_lists') + 1,
      });
    });
  });
}

/// BUT-2046 follow-up: the moderation-counter section. The repository is faked
/// so the projection under test is the MANAGER's contract, not Firestore's.
class _ModerationCountersRepository extends Fake
    implements FirebaseDataExportRepository {
  _ModerationCountersRepository(this.counters);

  final Map<String, dynamic>? counters;

  @override
  Future<Map<String, dynamic>?> exportModerationCounters(String userId) async =>
      counters;
}

class _ThrowingModerationCountersRepository extends Fake
    implements FirebaseDataExportRepository {
  /// Another person's uid and an index URL — what the failure envelope exists
  /// for. A message carrying only the requester's own uid would not test the
  /// rule as written.
  static const String foreignUid = 'uid-of-another-person-7c1d';
  static const String leakyText =
      'PERMISSION_DENIED reading user_moderation/$foreignUid;'
      ' https://console.firebase.google.com/project/butlery-prod-42/firestore/'
      'indexes?create_composite=reportHistory';

  @override
  Future<Map<String, dynamic>?> exportModerationCounters(String userId) async =>
      throw StateError(leakyText);
}

/// A capped-section row with a stable, per-index id so a trimmed payload can be
/// told apart from a re-ordered one.
Map<String, dynamic> _cappedRow(String prefix, int i) => {
  'id': '$prefix$i',
  'data': {'n': i},
};
