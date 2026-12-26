/// Direct unit tests for [PreferencesExportManager] notification export
/// (BUT-1562).
///
/// Proves the GDPR Article-15/20 notification export honours its size cap
/// honestly: the `truncated` flag (and the accompanying human-readable note)
/// must appear ONLY when the 500-record cap is actually reached, and the
/// computed cap must be forwarded to the repository so the query itself is
/// bounded. Before BUT-1562 the method emitted a static "Limited to last 500"
/// note on every export and never set `truncated`, so a caller could not tell
/// a full 3-notification export from a silently-clipped 5000-notification one.
library;

import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/repositories/firebase/firebase_data_export_repository.dart';
import 'package:butlery/services/account/export/export_pagination_helper.dart';
import 'package:butlery/services/account/export/preferences_export_manager.dart';

class _FakeDataExportRepository extends Fake
    implements FirebaseDataExportRepository {
  _FakeDataExportRepository(
    this.rows, {
    this.deliveredRows,
    this.historyRows,
    this.batchRows,
    this.engagementRows,
    this.deliverySentRows,
    this.deliveryReceivedRows,
  });
  final List<Map<String, dynamic>> rows;

  // Each of the BUT-1450 sections is seeded independently and stays null when a
  // fixture does not cover it, so calling the WRONG sibling method throws
  // instead of quietly returning another section's rows.
  // BUT-1957. Seeded independently of `rows`, which is the TOP-LEVEL
  // `user_notifications` collection — a different collection one word away.
  // Keeping them separate is what lets a test prove the section reads its own.
  final List<Map<String, dynamic>>? deliveredRows;
  final List<Map<String, dynamic>>? historyRows;
  final List<Map<String, dynamic>>? batchRows;
  final List<Map<String, dynamic>>? engagementRows;
  final List<Map<String, dynamic>>? deliverySentRows;
  final List<Map<String, dynamic>>? deliveryReceivedRows;

  // Sentinel default (NOT the real 500): if production ever stops forwarding
  // `maxDocuments`, capturedMaxDocuments stays -1 and the forwarding test
  // fails instead of coincidentally matching the computed limit.
  int? capturedMaxDocuments;

  /// Per-method captured `maxDocuments`, keyed by repository method name.
  final Map<String, int> capturedMax = <String, int>{};

  List<Map<String, dynamic>> _seeded(
    List<Map<String, dynamic>>? seeded,
    String method,
  ) =>
      seeded ??
      (throw UnimplementedError('$method was not seeded by this fixture'));

  @override
  Future<List<Map<String, dynamic>>> exportUserNotifications(
    String userId, {
    int maxDocuments = -1,
  }) async {
    capturedMaxDocuments = maxDocuments;
    return rows;
  }

  @override
  Future<List<Map<String, dynamic>>> exportDeliveredNotifications(
    String userId, {
    int maxDocuments = -1,
  }) async {
    capturedMax['exportDeliveredNotifications'] = maxDocuments;
    return _seeded(deliveredRows, 'exportDeliveredNotifications');
  }

  @override
  Future<List<Map<String, dynamic>>> exportNotificationHistory(
    String userId, {
    int maxDocuments = -1,
  }) async {
    capturedMax['exportNotificationHistory'] = maxDocuments;
    return _seeded(historyRows, 'exportNotificationHistory');
  }

  @override
  Future<List<Map<String, dynamic>>> exportNotificationBatches(
    String userId, {
    int maxDocuments = -1,
  }) async {
    capturedMax['exportNotificationBatches'] = maxDocuments;
    return _seeded(batchRows, 'exportNotificationBatches');
  }

  @override
  Future<List<Map<String, dynamic>>> exportNotificationEngagement(
    String userId, {
    int maxDocuments = -1,
  }) async {
    capturedMax['exportNotificationEngagement'] = maxDocuments;
    return _seeded(engagementRows, 'exportNotificationEngagement');
  }

  @override
  Future<List<Map<String, dynamic>>> exportNotificationDeliverySent(
    String userId, {
    int maxDocuments = -1,
  }) async {
    capturedMax['exportNotificationDeliverySent'] = maxDocuments;
    return _seeded(deliverySentRows, 'exportNotificationDeliverySent');
  }

  @override
  Future<List<Map<String, dynamic>>> exportNotificationDeliveryReceived(
    String userId, {
    int maxDocuments = -1,
  }) async {
    capturedMax['exportNotificationDeliveryReceived'] = maxDocuments;
    return _seeded(deliveryReceivedRows, 'exportNotificationDeliveryReceived');
  }
}

/// BUT-1760: every export read raises [error], so each section's catch block is
/// the only thing that can shape the result. `Fake.noSuchMethod` would raise a
/// bare `UnimplementedError` — useless here, because the defect under test is
/// what happens to an exception whose STRING carries other people's identifiers.
class _ThrowingDataExportRepository extends Fake
    implements FirebaseDataExportRepository {
  _ThrowingDataExportRepository(this.error);
  final Object error;

  @override
  dynamic noSuchMethod(Invocation invocation) => Future<Never>.error(error);
}

class _FakeAccountSubsRepository extends Fake
    implements FirebaseDataExportRepository {
  _FakeAccountSubsRepository({
    this.ingredients = const [],
    this.onboarding = const [],
    this.acquisition = const [],
    this.overwrittenVersions = const [],
    this.trash = const [],
    this.mealBoxes = const [],
    this.recipeSourceTexts = const [],
    this.publicRecipes = const [],
    this.publicRecipeStats = const [],
    this.settings = const [],
    this.failing = const <String>{},
  });
  final List<Map<String, dynamic>> ingredients;
  final List<Map<String, dynamic>> onboarding;
  final List<Map<String, dynamic>> acquisition;
  final List<Map<String, dynamic>> overwrittenVersions;
  final List<Map<String, dynamic>> trash;
  final List<Map<String, dynamic>> mealBoxes;
  final List<Map<String, dynamic>> recipeSourceTexts;
  final List<Map<String, dynamic>> publicRecipes;
  final List<Map<String, dynamic>> publicRecipeStats;
  final List<Map<String, dynamic>> settings;

  /// Leg keys (`ingredients`, `onboarding`, `acquisition`) whose read throws.
  /// BUT-2004 is precisely about one refused read not taking the others down,
  /// so the fixture has to be able to refuse ONE.
  final Set<String> failing;

  /// Per-leg captured `maxDocuments`. `fetchCapped` must ask for `cap + 1` —
  /// asking for exactly `cap` makes a full page indistinguishable from a
  /// clipped one, which is the defect BUT-2003 closes.
  final Map<String, int> capturedMax = <String, int>{};

  List<Map<String, dynamic>> _page(
    String key,
    List<Map<String, dynamic>> rows,
    int maxDocuments,
  ) {
    capturedMax[key] = maxDocuments;
    if (failing.contains(key)) {
      throw StateError('permission-denied reading $key');
    }
    return rows.length > maxDocuments ? rows.sublist(0, maxDocuments) : rows;
  }

  @override
  Future<List<Map<String, dynamic>>> exportUserIngredients(
    String userId, {
    int maxDocuments = 500,
  }) async => _page('ingredients', ingredients, maxDocuments);

  @override
  Future<List<Map<String, dynamic>>> exportOnboardingProgress(
    String userId, {
    int maxDocuments = 50,
  }) async => _page('onboarding', onboarding, maxDocuments);

  @override
  Future<List<Map<String, dynamic>>> exportAcquisition(
    String userId, {
    int maxDocuments = 50,
  }) async => _page('acquisition', acquisition, maxDocuments);

  @override
  Future<List<Map<String, dynamic>>> exportOverwrittenVersions(
    String userId, {
    int maxDocuments = 200,
  }) async => _page('overwritten_versions', overwrittenVersions, maxDocuments);

  @override
  Future<List<Map<String, dynamic>>> exportTrash(
    String userId, {
    int maxDocuments = 200,
  }) async => _page('trash', trash, maxDocuments);

  @override
  Future<List<Map<String, dynamic>>> exportMealBoxes(
    String userId, {
    int maxDocuments = 200,
  }) async => _page('meal_boxes', mealBoxes, maxDocuments);

  @override
  Future<List<Map<String, dynamic>>> exportRecipeSourceTexts(
    String userId, {
    int maxDocuments = 2000,
    int pageSize = 100,
  }) async => _page('recipe_source_texts', recipeSourceTexts, maxDocuments);

  @override
  Future<List<Map<String, dynamic>>> exportPublicRecipes(
    String userId, {
    int maxDocuments = 200,
  }) async => _page('public_recipes', publicRecipes, maxDocuments);

  @override
  Future<List<Map<String, dynamic>>> exportPublicRecipeStats(
    String userId, {
    int maxDocuments = 10,
  }) async => _page('public_recipe_stats', publicRecipeStats, maxDocuments);

  @override
  Future<List<Map<String, dynamic>>> exportRecipeLinks(
    String userId, {
    int maxDocuments = 2000,
  }) async => _page('recipe_links', const [], maxDocuments);

  // Honours the cap, like the real collection query does. That is what lets a
  // fixture push `preferences` outside the page — the BUT-2003 case.
  @override
  Future<List<Map<String, dynamic>>> exportUserSettings(
    String userId, {
    int maxDocuments = 50,
  }) async => _page('settings', settings, maxDocuments);

  // Scans the WHOLE seeded collection, never the page: a read by document id
  // ignores any query cap, which is the entire reason the section uses one.
  @override
  Future<Map<String, dynamic>?> exportUserPreferencesDocument(
    String userId,
  ) async {
    if (failing.contains('preferences_document')) {
      throw StateError('permission-denied reading settings/preferences');
    }
    for (final doc in settings) {
      if (doc['id'] == 'preferences') {
        return doc['data'] as Map<String, dynamic>;
      }
    }
    return null;
  }
}

class _FakeFcmTokenRepository extends Fake
    implements FirebaseDataExportRepository {
  _FakeFcmTokenRepository(this.tokenRows);
  final List<Map<String, dynamic>> tokenRows;

  @override
  Future<List<Map<String, dynamic>>> exportFcmTokensForUser(
    String userId, {
    int maxDocuments = 50,
  }) async => tokenRows;

  // BUT-1990: `exportNotificationPreferences` derives its FCM answers from the
  // SAME device query, so the fake has to answer this one too or that section
  // cannot be exercised at all.
  @override
  Future<Map<String, dynamic>?> exportNotificationPreferences(
    String userId,
  ) async => {'pushEnabled': true};
}

Map<String, dynamic> _row(int i) => {
  'id': 'n$i',
  'data': {'type': 'social', 'title': 'Hi', 'body': 'there', 'isRead': false},
};

/// A BUT-1450 analytics record with a stable, per-index title so a trimmed
/// payload can be told apart from a re-ordered one.
Map<String, dynamic> _record(String prefix, int i) => {
  'id': '$prefix$i',
  'data': {'userId': 'user-uid', 'title': 'Notis $i'},
};

/// One of the four single-query sections migrated onto
/// [ExportPaginationHelper.fetchCapped] in BUT-1662. They share the same
/// truncation contract, so they share the same three proofs; the fixture seeds
/// only this section's rows, so a method wired to the wrong repository call
/// throws `UnimplementedError` instead of passing on a sibling's data.
class _CappedSection {
  const _CappedSection({
    required this.method,
    required this.type,
    required this.payloadKey,
    required this.idPrefix,
    required this.seed,
    required this.invoke,
  });

  final String method;
  final String type;
  final String payloadKey;
  final String idPrefix;
  final _FakeDataExportRepository Function(List<Map<String, dynamic>> rows)
  seed;
  final Future<Map<String, dynamic>> Function(PreferencesExportManager m)
  invoke;
}

final _cappedSections = <_CappedSection>[
  _CappedSection(
    method: 'exportNotificationHistory',
    type: 'notification_history',
    payloadKey: 'notification_history',
    idPrefix: 'h',
    seed: (rows) => _FakeDataExportRepository(const [], historyRows: rows),
    invoke: (m) => m.exportNotificationHistory('user-uid'),
  ),
  _CappedSection(
    method: 'exportNotificationBatches',
    type: 'notification_batches',
    payloadKey: 'notification_batches',
    idPrefix: 'b',
    seed: (rows) => _FakeDataExportRepository(const [], batchRows: rows),
    invoke: (m) => m.exportNotificationBatches('user-uid'),
  ),
  _CappedSection(
    method: 'exportNotificationEngagement',
    type: 'notification_engagement',
    payloadKey: 'notification_engagement',
    idPrefix: 'e',
    seed: (rows) => _FakeDataExportRepository(const [], engagementRows: rows),
    invoke: (m) => m.exportNotificationEngagement('user-uid'),
  ),
];

Map<String, dynamic> _deliveredRow(int i) => {
  'id': 'd$i',
  'data': {
    'type': 'win_back',
    'message': 'Vi saknar dig $i',
    'bodyShown': 'Vi saknar dig $i',
    'variant': 'b',
    'contextKey': 'ctx',
    'read': false,
  },
};

void main() {
  // BUT-1957: `users/{uid}/notifications`, the SUBCOLLECTION. The account
  // deletion cascade began erasing it in the same change, and Art. 15 must
  // reach anything Art. 17 removes — so this section exists to keep the export
  // a superset of the erasure.
  group('PreferencesExportManager.exportDeliveredNotifications (BUT-1957)', () {
    final cap = ExportPaginationHelper.getLimitForType(
      'delivered_notifications',
    );

    test(
      'routes to the delivered-notifications read, not the top-level one',
      () async {
        // Named for what it measures. It discriminates at the MANAGER seam only —
        // which repository METHOD was called — because the fixture is keyed by
        // method name. Which Firestore COLLECTION that method reads is decided a
        // layer down and is pinned in `data_export_service_test.dart`, over a
        // real repository, where a wrong collection name can actually show.
        //
        // The fixture answers both sources and they disagree: `rows` (the
        // top-level collection) holds a row that must NOT appear, `deliveredRows`
        // the one that must.
        final manager = PreferencesExportManager(
          dataExportRepository: _FakeDataExportRepository(
            [_row(99)],
            deliveredRows: [_deliveredRow(1)],
          ),
        );

        final result = await manager.exportDeliveredNotifications('user-uid');
        final rows = result['notifications'] as List<dynamic>;

        expect(result['total_count'], 1);
        expect((rows.single as Map)['notification_id'], 'd1');
      },
    );

    test('passes every field through, including the push text shown', () async {
      final manager = PreferencesExportManager(
        dataExportRepository: _FakeDataExportRepository(
          const [],
          deliveredRows: [_deliveredRow(1)],
        ),
      );

      final result = await manager.exportDeliveredNotifications('user-uid');
      final row =
          (result['notifications'] as List<dynamic>).single
              as Map<String, dynamic>;

      // These are the fields that made the collection worth erasing: the text
      // the person actually saw, and their win-back copy assignment.
      expect(row['message'], 'Vi saknar dig 1');
      expect(row['bodyShown'], 'Vi saknar dig 1');
      expect(row['variant'], 'b');
      expect(row['notification_id'], 'd1');
    });

    // The `data_minimisation` sentence is the ONLY thing in the bundle that
    // tells the data subject a third party is in these rows, and it was
    // asserted by nothing — deleting it left the suite green. It is prose in a
    // GDPR artifact, so it gets a test like any other claim.
    test('carries the data-minimisation note about the sharer name', () async {
      final manager = PreferencesExportManager(
        dataExportRepository: _FakeDataExportRepository(
          const [],
          deliveredRows: [_deliveredRow(1)],
        ),
      );

      final result = await manager.exportDeliveredNotifications('user-uid');

      expect(result['data_minimisation'], isA<String>());
      // `who shared it`, not bare `shared`: the sentence also says "a shared
      // recipe", which would satisfy a looser pin on its own and let a reword
      // of the ATTRIBUTION clause alone slip through. The Swedish it replaced
      // (`delade`) matched only the attribution.
      expect(result['data_minimisation'], contains('who shared it'));
      expect(result['data_minimisation'], contains('name of the person'));
      // `'first name'` would be an UNDERCLAIM: `firstName()` falls back to the
      // whole trimmed name when a display name has no whitespace, so a
      // single-token name is exported in full.
      expect(result['data_minimisation'], isNot(contains('first name')));
    });

    test('forwards the cap to the repository query', () async {
      final fake = _FakeDataExportRepository(
        const [],
        deliveredRows: [_deliveredRow(1)],
      );
      final manager = PreferencesExportManager(dataExportRepository: fake);

      await manager.exportDeliveredNotifications('user-uid');

      // cap + 1: the probe fetches one extra row so it can tell "exactly `cap`
      // total" from "more than `cap`, some omitted".
      expect(fake.capturedMax['exportDeliveredNotifications'], cap + 1);
    });

    test('omits the truncated flag below the cap', () async {
      final manager = PreferencesExportManager(
        dataExportRepository: _FakeDataExportRepository(
          const [],
          deliveredRows: List.generate(3, _deliveredRow),
        ),
      );

      final result = await manager.exportDeliveredNotifications('user-uid');

      expect(result['total_count'], 3);
      expect(result.containsKey('truncated'), isFalse);
      expect(result.containsKey('note'), isFalse);
    });

    test('stamps truncated + note once rows are omitted', () async {
      final manager = PreferencesExportManager(
        dataExportRepository: _FakeDataExportRepository(
          const [],
          deliveredRows: List.generate(cap + 1, _deliveredRow),
        ),
      );

      final result = await manager.exportDeliveredNotifications('user-uid');

      expect(result['truncated'], isTrue);
      expect(result['note'], contains('$cap'));
    });
  });

  group('PreferencesExportManager.exportNotifications (BUT-1562)', () {
    final cap = ExportPaginationHelper.getLimitForType('user_notifications');

    test('omits truncated flag and note when below the cap', () async {
      final manager = PreferencesExportManager(
        dataExportRepository: _FakeDataExportRepository(
          List.generate(3, _row),
        ),
      );

      final result = await manager.exportNotifications('user-uid');

      expect(result['total_count'], 3);
      expect(result.containsKey('truncated'), isFalse);
      expect(result.containsKey('note'), isFalse);
    });

    test(
      'omits truncated flag when exactly at the cap (nothing omitted)',
      () async {
        // Boundary: the manager fetches cap+1 so it can tell "exactly `cap`
        // total" from "more than `cap`, some omitted". A repo holding exactly
        // `cap` rows returns `cap` (< cap+1), so a complete export must NOT
        // claim truncation. Guards the off-by-one where `length >= cap` would
        // falsely stamp a full 500-notification GDPR export as truncated.
        final manager = PreferencesExportManager(
          dataExportRepository: _FakeDataExportRepository(
            List.generate(cap, _row),
          ),
        );

        final result = await manager.exportNotifications('user-uid');

        expect(result['total_count'], cap);
        expect(result.containsKey('truncated'), isFalse);
        expect(result.containsKey('note'), isFalse);
      },
    );

    test('sets truncated flag and note when more than the cap exist', () async {
      // Repo holds more than `cap`: the cap+1 probe returns cap+1 rows, so the
      // export declares itself truncated and trims to exactly `cap` records.
      final manager = PreferencesExportManager(
        dataExportRepository: _FakeDataExportRepository(
          List.generate(cap + 1, _row),
        ),
      );

      final result = await manager.exportNotifications('user-uid');

      expect(result['total_count'], cap);
      expect(result['truncated'], isTrue);
      expect(result['note'], contains('$cap'));
    });

    test(
      'forwards cap + 1 to the repository query (N+1 truncation probe)',
      () async {
        final repo = _FakeDataExportRepository(const []);
        final manager = PreferencesExportManager(dataExportRepository: repo);

        await manager.exportNotifications('user-uid');

        expect(repo.capturedMaxDocuments, cap + 1);
      },
    );
  });

  group('PreferencesExportManager.exportFcmTokens redaction', () {
    // The security invariant of this manager: a GDPR export must never leak the
    // raw FCM push credential. exportFcmTokens must reduce any 'token' field to
    // a short prefix followed by '...[redacted]', so the full credential never
    // reaches the user's data bundle.
    const fullToken =
        'fMNq9RtCkX_abcdefghijklmnopqrstuvwxyz0123456789-LIVEFCMTOKEN';

    // BUT-1990. Nothing pinned either of these two user-visible fields, so the
    // section could be hardcoded to `false`/null — the exact defect the ticket
    // was filed for — and every suite stayed green. The timestamp case seeds
    // `lastUpdated`, the field the WRITERS write; the old code read `updatedAt`,
    // which belongs to no writer, so it would fail this.
    test(
      'registers the devices the query returns, newest stamp wins',
      () async {
        final manager = PreferencesExportManager(
          dataExportRepository: _FakeFcmTokenRepository([
            {
              'token': 'tok-old',
              'lastUpdated': Timestamp.fromDate(DateTime(2026, 1, 2, 3)),
            },
            {
              'token': 'tok-new',
              'lastUpdated': Timestamp.fromDate(DateTime(2026, 5, 6, 7)),
            },
            // The newest sits in the MIDDLE on purpose. With it last, a mutant
            // that assigns unconditionally — last wins rather than newest wins —
            // survives, and the query has no orderBy so row order is arbitrary.
            {
              'token': 'tok-mid',
              'lastUpdated': Timestamp.fromDate(DateTime(2026, 2, 3, 4)),
            },
          ]),
        );

        final result = await manager.exportNotificationPreferences('user-uid');

        expect(result['fcm_token_registered'], isTrue);
        expect(
          result['fcm_token_updated_at'],
          DateTime(2026, 5, 6, 7).toUtc().toIso8601String(),
          reason: 'the most recent stamp across the devices',
        );
      },
    );

    test(
      'falls back to lastSeen when only the device-info write ran',
      () async {
        final manager = PreferencesExportManager(
          dataExportRepository: _FakeFcmTokenRepository([
            {
              'token': 'tok',
              'lastSeen': Timestamp.fromDate(DateTime(2026, 3, 4, 5)),
            },
          ]),
        );

        final result = await manager.exportNotificationPreferences('user-uid');

        expect(
          result['fcm_token_updated_at'],
          DateTime(2026, 3, 4, 5).toUtc().toIso8601String(),
        );
      },
    );

    test('a user with no devices is not reported as registered', () async {
      final manager = PreferencesExportManager(
        dataExportRepository: _FakeFcmTokenRepository([]),
      );

      final result = await manager.exportNotificationPreferences('user-uid');

      expect(result['fcm_token_registered'], isFalse);
      expect(result['fcm_token_updated_at'], isNull);
    });

    test(
      'redacts a real token to prefix + marker, dropping the credential',
      () async {
        final manager = PreferencesExportManager(
          dataExportRepository: _FakeFcmTokenRepository([
            {'token': fullToken, 'platform': 'android'},
          ]),
        );

        final result = await manager.exportFcmTokens('user-uid');
        final tokens = result['tokens'] as List;
        final exported = (tokens.single as Map)['token'] as String;

        // Redacted shape: exactly the 10-char prefix + the marker.
        expect(exported, endsWith('...[redacted]'));
        expect(
          exported,
          '${fullToken.substring(0, 10)}...[redacted]',
        );
        // The invariant: the raw credential must not survive anywhere in output.
        expect(exported.contains(fullToken), isFalse);
        expect(result.toString().contains(fullToken), isFalse);
        // Non-token metadata is preserved for portability.
        expect((tokens.single as Map)['platform'], 'android');
      },
    );

    test('redacts a short (<10 char) token without a RangeError', () async {
      final manager = PreferencesExportManager(
        dataExportRepository: _FakeFcmTokenRepository([
          {'token': 'abc'},
        ]),
      );

      final result = await manager.exportFcmTokens('user-uid');
      final exported =
          ((result['tokens'] as List).single as Map)['token'] as String;

      // clamp(0, len) keeps substring in range: whole short string + marker.
      expect(exported, 'abc...[redacted]');
    });

    test('leaves a row untouched when it carries no token field', () async {
      final manager = PreferencesExportManager(
        dataExportRepository: _FakeFcmTokenRepository([
          {'platform': 'ios', 'createdAt': 'unknown'},
        ]),
      );

      final result = await manager.exportFcmTokens('user-uid');
      final row = (result['tokens'] as List).single as Map;

      expect(row.containsKey('token'), isFalse);
      expect(row['platform'], 'ios');
    });
  });

  // BUT-1662: the four BUT-1450 notification-analytics sections moved onto
  // ExportPaginationHelper.fetchCapped. Before the move they derived
  // `truncated` from `rows.length >= limit`, which stamps a COMPLETE export as
  // truncated whenever the user happens to hold exactly `limit` records — a
  // false incompleteness claim on an Article 15 data-portability bundle.
  for (final section in _cappedSections) {
    group('PreferencesExportManager.${section.method} (BUT-1662)', () {
      final cap = ExportPaginationHelper.getLimitForType(section.type);

      test(
        'omits truncated when exactly at the cap (nothing was left out)',
        () async {
          final manager = PreferencesExportManager(
            dataExportRepository: section.seed(
              List.generate(cap, (i) => _record(section.idPrefix, i)),
            ),
          );

          final result = await section.invoke(manager);

          expect(result.containsKey('error'), isFalse);
          expect((result[section.payloadKey] as List).length, cap);
          expect(result['total_count'], cap);
          expect(
            result.containsKey('truncated'),
            isFalse,
            reason:
                'the bundle holds every record the user has, so it must not '
                'declare itself clipped',
          );
        },
      );

      test(
        'flags truncated and trims the payload to exactly the cap',
        () async {
          // Source holds cap + 1: the N+1 probe returns cap + 1 rows, so the
          // section declares truncation AND ships only the first `cap`.
          final manager = PreferencesExportManager(
            dataExportRepository: section.seed(
              List.generate(cap + 1, (i) => _record(section.idPrefix, i)),
            ),
          );

          final result = await section.invoke(manager);

          final records = (result[section.payloadKey] as List)
              .cast<Map<String, dynamic>>();
          expect(result['truncated'], isTrue);
          expect(records.length, cap);
          // The probe row itself must not reach the bundle...
          expect(
            records.map((r) => r['id']),
            isNot(contains('${section.idPrefix}$cap')),
          );
          // ...and the records that DID ship carry their payload verbatim.
          expect((records.first['data'] as Map)['title'], 'Notis 0');
        },
      );

      test(
        'total_count counts the included records, not the N+1 probe fetch',
        () async {
          // A CappedExport.length regression (counting the pre-trim fetch) would
          // ship `cap` records while claiming cap + 1 — a bundle whose own
          // manifest disagrees with its contents.
          final manager = PreferencesExportManager(
            dataExportRepository: section.seed(
              List.generate(cap + 1, (i) => _record(section.idPrefix, i)),
            ),
          );

          final result = await section.invoke(manager);

          expect(
            result['total_count'],
            (result[section.payloadKey] as List).length,
          );
          expect(result['total_count'], isNot(cap + 1));
        },
      );
    });
  }

  group('PreferencesExportManager.exportNotificationDelivery (BUT-1662)', () {
    // Two independent legs (sender + target) that each carry the cap, so the
    // section is truncated when EITHER leg clipped. An N-leg OR needs a
    // positive test per leg, or a collapse to one leg ships silently.
    final cap = ExportPaginationHelper.getLimitForType('notification_delivery');

    PreferencesExportManager managerWith({
      required int sent,
      required int received,
    }) => PreferencesExportManager(
      dataExportRepository: _FakeDataExportRepository(
        const [],
        deliverySentRows: List.generate(sent, (i) => _record('s', i)),
        deliveryReceivedRows: List.generate(received, (i) => _record('r', i)),
      ),
    );

    test('omits truncated when both legs sit exactly at the cap', () async {
      final result = await managerWith(
        sent: cap,
        received: cap,
      ).exportNotificationDelivery('user-uid');

      expect(result.containsKey('error'), isFalse);
      expect(result['sent_count'], cap);
      expect(result['received_count'], cap);
      expect(result['total_count'], cap * 2);
      expect(result.containsKey('truncated'), isFalse);
    });

    test('flags truncated when only the SENT leg is over the cap', () async {
      final result = await managerWith(
        sent: cap + 1,
        received: 3,
      ).exportNotificationDelivery('user-uid');

      final records = (result['notification_delivery'] as List)
          .cast<Map<String, dynamic>>();
      expect(result['truncated'], isTrue);
      expect(result['sent_count'], cap, reason: 'the sent leg is trimmed');
      expect(result['received_count'], 3);
      expect(records.length, cap + 3);
      expect(result['total_count'], records.length);
      expect(records.map((r) => r['id']), isNot(contains('s$cap')));
    });

    test(
      'flags truncated when only the RECEIVED leg is over the cap',
      () async {
        final result = await managerWith(
          sent: 3,
          received: cap + 1,
        ).exportNotificationDelivery('user-uid');

        final records = (result['notification_delivery'] as List)
            .cast<Map<String, dynamic>>();
        expect(result['truncated'], isTrue);
        expect(
          result['received_count'],
          cap,
          reason: 'the received leg is trimmed',
        );
        expect(result['sent_count'], 3);
        expect(records.length, cap + 3);
        expect(result['total_count'], records.length);
        expect(records.map((r) => r['id']), isNot(contains('r$cap')));
      },
    );

    test(
      'omits truncated when the two legs COMBINED exceed the cap but neither leg does',
      () async {
        // The regression this section exists to prevent: comparing the MERGED
        // length against a single cap. Each leg carries the cap independently, so
        // a user with 666 sent + 666 received notifications has a complete export
        // even though 1332 > 1000 records ship.
        final perLeg = (cap * 2) ~/ 3;
        expect(perLeg <= cap, isTrue, reason: 'premise: neither leg clips');
        expect(
          perLeg * 2 > cap,
          isTrue,
          reason: 'premise: the merge exceeds cap',
        );

        final result = await managerWith(
          sent: perLeg,
          received: perLeg,
        ).exportNotificationDelivery('user-uid');

        expect(result['total_count'], perLeg * 2);
        expect(
          result.containsKey('truncated'),
          isFalse,
          reason:
              'both legs returned every record they had; the export is complete',
        );
      },
    );

    test(
      'de-dupes a self-targeted record while the leg counts stay per-leg',
      () async {
        // A notification the user sent to themselves matches BOTH queries. It
        // must be exported once, so total_count is below sent + received — the
        // manifest describes the bundle, the leg counts describe the queries.
        final manager = PreferencesExportManager(
          dataExportRepository: _FakeDataExportRepository(
            const [],
            deliverySentRows: [_record('s', 0), _record('s', 1)],
            deliveryReceivedRows: [_record('s', 1), _record('r', 0)],
          ),
        );

        final result = await manager.exportNotificationDelivery('user-uid');

        final ids = (result['notification_delivery'] as List)
            .cast<Map<String, dynamic>>()
            .map((r) => r['id'])
            .toList();
        expect(ids, ['s0', 's1', 'r0']);
        expect(result['total_count'], 3);
        expect(result['sent_count'], 2);
        expect(result['received_count'], 2);
        expect(result.containsKey('truncated'), isFalse);
      },
    );
  });

  group('BUT-1662 rewired sections forward the N+1 probe size', () {
    // The cap only bounds the Firestore query if it actually reaches the
    // repository. The fake defaults `maxDocuments` to a sentinel -1 no real
    // caller would pass, so a dropped forward fails here instead of
    // coincidentally matching the real default.
    test('each section asks its repository for its own cap + 1', () async {
      final repo = _FakeDataExportRepository(
        const [],
        historyRows: const [],
        batchRows: const [],
        engagementRows: const [],
        deliverySentRows: const [],
        deliveryReceivedRows: const [],
      );
      final manager = PreferencesExportManager(dataExportRepository: repo);

      await manager.exportNotificationHistory('user-uid');
      await manager.exportNotificationBatches('user-uid');
      await manager.exportNotificationEngagement('user-uid');
      await manager.exportNotificationDelivery('user-uid');

      int capOf(String type) => ExportPaginationHelper.getLimitForType(type);
      expect(repo.capturedMax, {
        'exportNotificationHistory': capOf('notification_history') + 1,
        'exportNotificationBatches': capOf('notification_batches') + 1,
        'exportNotificationEngagement': capOf('notification_engagement') + 1,
        'exportNotificationDeliverySent': capOf('notification_delivery') + 1,
        'exportNotificationDeliveryReceived':
            capOf('notification_delivery') + 1,
      });
    });
  });

  /// BUT-1760: all nine sections used to fail with `{'error': e.toString()}`.
  ///
  /// Two defects in one line. The raw string lands in an Article-15 artifact
  /// the data subject downloads and may forward to a supervisory authority,
  /// and a Firestore refusal string routinely names ANOTHER person's uid (a
  /// notification counterparty ends up in composite doc ids), an internal
  /// document path, or a `create_composite` URL embedding field paths and the
  /// project id. And with no `error_code`, the section could only be named at
  /// bundle level by `DataExportService`'s derived fallback — the manager
  /// itself said nothing about WHICH read failed.
  group('PreferencesExportManager failure envelopes (BUT-1760)', () {
    // A realistic refusal, not a bare Exception: the message is the payload
    // under test. `uid-bob` is a second data subject, so its presence anywhere
    // in the returned map is the leak itself.
    final leaky = FirebaseException(
      plugin: 'cloud_firestore',
      code: 'permission-denied',
      message:
          'Missing or insufficient permissions: '
          'users/uid-alice/notification_delivery/uid-alice_uid-bob',
    );

    // (section phrase used in the authored sentence, error_code, call).
    final cases =
        <
          (
            String,
            String,
            Future<Map<String, dynamic>> Function(PreferencesExportManager),
          )
        >[
          (
            'preferences',
            'preferences-export-failed',
            (m) => m.exportPreferences('alice'),
          ),
          (
            'notifications',
            'notifications-export-failed',
            (m) => m.exportNotifications('alice'),
          ),
          // BUT-1957. In the TABLE rather than in a test of its own: a
          // standalone `completion(isA<Map>())` was satisfied by a mutant that
          // returned the raw exception string, which is the BUT-1760 leak this
          // table exists to deny.
          (
            'delivered notifications',
            'delivered-notifications-export-failed',
            (m) => m.exportDeliveredNotifications('alice'),
          ),
          (
            'notification preferences',
            'notification-preferences-export-failed',
            (m) => m.exportNotificationPreferences('alice'),
          ),
          (
            'FCM tokens',
            'fcm-tokens-export-failed',
            (m) => m.exportFcmTokens('alice'),
          ),
          (
            'category preferences',
            'category-preferences-export-failed',
            (m) => m.exportCategoryPreferences('alice'),
          ),
          (
            'notification history',
            'notification-history-export-failed',
            (m) => m.exportNotificationHistory('alice'),
          ),
          (
            'notification batches',
            'notification-batches-export-failed',
            (m) => m.exportNotificationBatches('alice'),
          ),
          (
            'notification engagement',
            'notification-engagement-export-failed',
            (m) => m.exportNotificationEngagement('alice'),
          ),
          (
            'notification delivery',
            'notification-delivery-export-failed',
            (m) => m.exportNotificationDelivery('alice'),
          ),
          // BUT-1992. Its three reads are the ones a rules refusal actually
          // stops, so a raw-leak mutant in that catch would otherwise ship.
          // BUT-2004: the reads are isolated now, so `error` — and this
          // token — appear only when EVERY leg fails, which is what this
          // fixture does. A partial failure carries
          // `account-subcollections-partial-export-failure` instead.
          (
            'account subcollections',
            'account-subcollections-export-failed',
            (m) => m.exportAccountSubcollections('alice'),
          ),
        ];

    for (final (section, code, call) in cases) {
      test('$section returns an authored sentence + $code, never the raw '
          'exception', () async {
        final result = await call(
          PreferencesExportManager(
            dataExportRepository: _ThrowingDataExportRepository(leaky),
          ),
        );

        expect(
          result['error'],
          'Could not export $section.',
          reason: 'an authored sentence, not e.toString()',
        );
        expect(
          result['error_code'],
          code,
          reason:
              'the token DataExportService names the failing section by in '
              'export_metadata.warnings',
        );
        // The whole map, not just `error`: a leak anywhere in the section is
        // still a leak in the bundle.
        final encoded = jsonEncode(result);
        expect(
          encoded,
          isNot(contains('uid-bob')),
          reason: "another data subject's uid must never reach the bundle",
        );
        expect(
          encoded,
          isNot(contains('users/uid-alice/notification_delivery')),
          reason: 'internal document paths must never reach the bundle',
        );
        expect(encoded, isNot(contains('permission-denied')));
      });
    }

    // The two sections that also carry a human-readable `note` must keep it —
    // replacing the envelope must not silently drop the sentence the data
    // subject actually reads.
    test('the notification sections keep their explanatory note', () async {
      final manager = PreferencesExportManager(
        dataExportRepository: _ThrowingDataExportRepository(leaky),
      );

      expect(
        (await manager.exportNotifications('alice'))['note'],
        'Notifications may not be available',
      );
      expect(
        (await manager.exportNotificationPreferences('alice'))['note'],
        'Notification preferences may not be available',
      );
    });

    test('every section carries its OWN token', () {
      final codes = cases.map((c) => c.$2).toList();
      expect(
        codes.toSet(),
        hasLength(codes.length),
        reason:
            'a shared token would make the bundle-level warning unable to say '
            'which read failed — the reason the codes are authored at all',
      );
    });
  });

  // BUT-1992. An exemption is only a minimisation decision if the data subject
  // can SEE it; unseen, it is an undisclosed gap
  // (Art. 12(1), the BUT-1971 precedent). So the names are asserted literally —
  // a generic "some technical data" sentence would satisfy a looser test and
  // tell the reader nothing they could act on.
  group('PreferencesExportManager account subcollections (BUT-1992)', () {
    test('the bundle names every withheld collection', () async {
      final manager = PreferencesExportManager(
        dataExportRepository: _FakeAccountSubsRepository(),
      );

      final result = await manager.exportAccountSubcollections('user-uid');
      final note = result['data_minimisation'] as String;

      expect(note, contains('rate_limits'));
      expect(note, contains('counters'));
      expect(note, contains('report_throttle'));
      expect(note, contains('member_recipes'));
    });

    // BUT-2243: `rate_limits` now also holds the server-written AI cost
    // ledger. The exemption inherits BUT-2040's verdict, so the sentence is
    // what tells the data subject that a cost figure exists at all.
    test('the rate_limits exemption names the AI cost counters', () async {
      final manager = PreferencesExportManager(
        dataExportRepository: _FakeAccountSubsRepository(),
      );

      final result = await manager.exportAccountSubcollections('user-uid');
      final note = result['data_minimisation'] as String;

      expect(note, contains('import and AI usage counters'));
      expect(
        note,
        contains('what your AI use has cost today and this month'),
      );
    });

    test('the three included collections reach the bundle', () async {
      final manager = PreferencesExportManager(
        dataExportRepository: _FakeAccountSubsRepository(
          ingredients: [
            {
              'id': 'saffran',
              'data': <String, dynamic>{'name': 'Saffran'},
            },
          ],
          onboarding: [
            {
              'id': 'progress',
              'data': <String, dynamic>{'step': 4},
            },
          ],
          acquisition: [
            {
              'id': 'current',
              'data': <String, dynamic>{'campaign': 'host-2026'},
            },
          ],
        ),
      );

      final result = await manager.exportAccountSubcollections('user-uid');

      String idOf(Object? section) =>
          ((section as List).single as Map)['id'] as String;

      // Ids, not lengths: all three reads return the same SHAPE, so lengths
      // alone leave a production swap of two of them invisible.
      expect(idOf(result['ingredients']), 'saffran');
      expect(idOf(result['onboarding']), 'progress');
      expect(idOf(result['acquisition']), 'current');
      // The campaign field again at the MANAGER layer: every redaction in this
      // codebase is implemented in a manager, so a projection dropping it —
      // the exact reversal ADR-0011 forbids — would not be caught by the
      // repository-level pin alone.
      final acquisition =
          ((result['acquisition'] as List).single as Map)['data'] as Map;
      expect(acquisition['campaign'], 'host-2026');
    });

    // P5-U26b: the cascade erases users/{uid}/overwritten_versions, so the
    // bundle carries it first (Art. 15 ⊇ Art. 17).
    test('overwritten versions are exported in the section', () async {
      final manager = PreferencesExportManager(
        dataExportRepository: _FakeAccountSubsRepository(
          overwrittenVersions: [
            {
              'id': 'kept-1',
              'data': <String, dynamic>{'entity': 'weekMenu'},
            },
          ],
        ),
      );

      final result = await manager.exportAccountSubcollections('user-uid');

      final rows = result['overwritten_versions'] as List;
      expect((rows.single as Map)['id'], 'kept-1');
      expect(result.containsKey('error_code'), isFalse);
    });

    // BUT-907: the cascade erases users/{uid}/trash, so the bundle carries
    // it (Art. 15 ⊇ Art. 17).
    test('the trash is exported in the section', () async {
      final manager = PreferencesExportManager(
        dataExportRepository: _FakeAccountSubsRepository(
          trash: [
            {
              'id': 'recipe-1',
              'data': <String, dynamic>{'kind': 'recipe', 'title': 'Gryta'},
            },
          ],
        ),
      );

      final result = await manager.exportAccountSubcollections('user-uid');

      final rows = result['trash'] as List;
      expect((rows.single as Map)['id'], 'recipe-1');
      expect(result.containsKey('error_code'), isFalse);
      expect(result.containsKey('trash_truncated'), isFalse);
    });

    // Steg 10E: the cascade erases users/{uid}/public_recipes, so the bundle
    // carries the profile copies too (Art. 15 ⊇ Art. 17).
    test('the profile copies are exported in the section', () async {
      final manager = PreferencesExportManager(
        dataExportRepository: _FakeAccountSubsRepository(
          publicRecipes: [
            {
              'id': 'recipe-1',
              'data': <String, dynamic>{'title': 'Kanelbullar'},
            },
          ],
        ),
      );

      final result = await manager.exportAccountSubcollections('user-uid');

      final rows = result['public_recipes'] as List;
      expect((rows.single as Map)['id'], 'recipe-1');
      expect(result.containsKey('error_code'), isFalse);
    });

    // BUT-2525: the cascade erases the document, so the bundle carries it.
    test('how many have saved each recipe is exported as stored', () async {
      final saves = {
        'id': 'saves',
        'data': <String, dynamic>{'recipe-1': 3},
      };
      final manager = PreferencesExportManager(
        dataExportRepository: _FakeAccountSubsRepository(
          publicRecipeStats: [saves],
        ),
      );

      final result = await manager.exportAccountSubcollections('user-uid');

      expect(result['public_recipe_stats'], [saves]);
      expect(result.containsKey('error_code'), isFalse);
    });

    test(
      'a failed trash read is a partial failure, not a lost section',
      () async {
        final manager = PreferencesExportManager(
          dataExportRepository: _FakeAccountSubsRepository(
            acquisition: [
              {
                'id': 'current',
                'data': <String, dynamic>{'campaign': 'host-2026'},
              },
            ],
            failing: const {'trash'},
          ),
        );

        final result = await manager.exportAccountSubcollections('user-uid');

        expect(result.containsKey('trash'), isFalse);
        expect(result['trash_error_code'], 'trash-export-failed');
        expect(
          result['error_code'],
          'account-subcollections-partial-export-failure',
        );
        expect(result.containsKey('error'), isFalse);
        expect(
          ((result['acquisition'] as List).single as Map)['id'],
          'current',
        );
      },
    );

    test('the fridge and freezer boxes are exported in the section', () async {
      final manager = PreferencesExportManager(
        dataExportRepository: _FakeAccountSubsRepository(
          mealBoxes: [
            {
              'id': 'box-1',
              'data': <String, dynamic>{'recipeTitle': 'Gryta', 'count': 3},
            },
          ],
        ),
      );

      final result = await manager.exportAccountSubcollections('user-uid');

      final rows = result['meal_boxes'] as List;
      expect((rows.single as Map)['id'], 'box-1');
      expect(result.containsKey('error_code'), isFalse);
      expect(result.containsKey('meal_boxes_truncated'), isFalse);
    });

    test('the stored page texts are exported in the section', () async {
      final manager = PreferencesExportManager(
        dataExportRepository: _FakeAccountSubsRepository(
          recipeSourceTexts: [
            {
              'id': 'recipe-1',
              'data': <String, dynamic>{'text': 'Laxpudding\n600 g potatis'},
            },
          ],
        ),
      );

      final result = await manager.exportAccountSubcollections('user-uid');

      final rows = result['recipe_source_texts'] as List;
      expect((rows.single as Map)['id'], 'recipe-1');
      expect(
        ((rows.single as Map)['data'] as Map)['text'],
        'Laxpudding\n600 g potatis',
      );
      expect(result.containsKey('error_code'), isFalse);
      expect(result.containsKey('recipe_source_texts_truncated'), isFalse);
    });

    test(
      'a failed recipe_source_texts read does not take the other legs down',
      () async {
        final manager = PreferencesExportManager(
          dataExportRepository: _FakeAccountSubsRepository(
            trash: [
              {'id': 'recipe-1', 'data': <String, dynamic>{}},
            ],
            failing: const {'recipe_source_texts'},
          ),
        );

        final result = await manager.exportAccountSubcollections('user-uid');

        expect(result.containsKey('recipe_source_texts'), isFalse);
        expect(
          result['recipe_source_texts_error_code'],
          'recipe_source_texts-export-failed',
        );
        expect(((result['trash'] as List).single as Map)['id'], 'recipe-1');
      },
    );

    test(
      'a failed meal_boxes read does not take the other legs down',
      () async {
        final manager = PreferencesExportManager(
          dataExportRepository: _FakeAccountSubsRepository(
            trash: [
              {'id': 'recipe-1', 'data': <String, dynamic>{}},
            ],
            failing: const {'meal_boxes'},
          ),
        );

        final result = await manager.exportAccountSubcollections('user-uid');

        expect(result.containsKey('meal_boxes'), isFalse);
        expect(result['meal_boxes_error_code'], 'meal_boxes-export-failed');
        expect(
          result['error_code'],
          'account-subcollections-partial-export-failure',
        );
        expect(((result['trash'] as List).single as Map)['id'], 'recipe-1');
      },
    );

    test('a trash past its cap says so', () async {
      final cap = ExportPaginationHelper.getLimitForType('user_trash');
      final manager = PreferencesExportManager(
        dataExportRepository: _FakeAccountSubsRepository(
          trash: List.generate(
            cap + 1,
            (i) => {'id': 'r-$i', 'data': <String, dynamic>{}},
          ),
        ),
      );

      final result = await manager.exportAccountSubcollections('user-uid');

      expect(result['trash'], hasLength(cap));
      expect(result['trash_truncated'], isTrue);
    });

    // ── BUT-2003: the section may not clip in silence ──
    //
    // The three reads used to go through a plain `.limit(n).get()`, so a user
    // whose library outgrew the cap received a short list that read as their
    // whole library. An Art. 15 bundle that misdescribes its own completeness
    // is the defect, not the cap itself.
    group('truncation (BUT-2003)', () {
      Map<String, dynamic> row(String id) => {
        'id': id,
        'data': <String, dynamic>{'n': id},
      };

      test('a clipped collection says so, and says WHICH one', () async {
        final cap = ExportPaginationHelper.getLimitForType('user_onboarding');
        final manager = PreferencesExportManager(
          dataExportRepository: _FakeAccountSubsRepository(
            ingredients: [row('saffran')],
            onboarding: List.generate(cap + 1, (i) => row('step-$i')),
            acquisition: [row('current')],
          ),
        );

        final result = await manager.exportAccountSubcollections('user-uid');

        expect(result['onboarding_truncated'], isTrue);
        expect(result['onboarding'], hasLength(cap));
        expect(result['onboarding_note'], contains('first $cap rows'));
        // Per collection. A single section-level flag would tell the subject
        // that something was cut without saying what, and the three
        // collections here grow at completely different rates.
        expect(result.containsKey('ingredients_truncated'), isFalse);
        expect(result.containsKey('acquisition_truncated'), isFalse);
      });

      test(
        'a collection holding exactly its cap is NOT called clipped',
        () async {
          final cap = ExportPaginationHelper.getLimitForType('user_onboarding');
          final manager = PreferencesExportManager(
            dataExportRepository: _FakeAccountSubsRepository(
              onboarding: List.generate(cap, (i) => row('step-$i')),
            ),
          );

          final result = await manager.exportAccountSubcollections('user-uid');

          expect(result['onboarding'], hasLength(cap));
          expect(
            result.containsKey('onboarding_truncated'),
            isFalse,
            reason:
                'a complete bundle stamped incomplete is a false claim in the '
                'other direction — the reason the probe reads one past the cap',
          );
        },
      );

      test('every read asks for one past its cap', () async {
        final repo = _FakeAccountSubsRepository();
        await PreferencesExportManager(
          dataExportRepository: repo,
        ).exportAccountSubcollections('user-uid');

        // Named types, not literals: the caps live in `exportLimits`, and a
        // test restating them would keep passing after that map changed.
        expect(
          repo.capturedMax['ingredients'],
          ExportPaginationHelper.getLimitForType('user_ingredients') + 1,
        );
        expect(
          repo.capturedMax['onboarding'],
          ExportPaginationHelper.getLimitForType('user_onboarding') + 1,
        );
        expect(
          repo.capturedMax['acquisition'],
          ExportPaginationHelper.getLimitForType('user_acquisition') + 1,
        );
        expect(
          repo.capturedMax['overwritten_versions'],
          ExportPaginationHelper.getLimitForType('user_overwritten_versions') +
              1,
        );
        expect(
          repo.capturedMax['trash'],
          ExportPaginationHelper.getLimitForType('user_trash') + 1,
        );
        expect(
          repo.capturedMax['public_recipes'],
          ExportPaginationHelper.getLimitForType('user_public_recipes') + 1,
        );
        expect(
          repo.capturedMax['public_recipe_stats'],
          ExportPaginationHelper.getLimitForType('user_public_recipe_stats') +
              1,
        );
      });
    });

    // ── BUT-2004: one refused read is not three ──
    group('read isolation (BUT-2004)', () {
      test('a refused read keeps the two that returned', () async {
        final manager = PreferencesExportManager(
          dataExportRepository: _FakeAccountSubsRepository(
            ingredients: [
              {
                'id': 'saffran',
                'data': <String, dynamic>{'name': 'Saffran'},
              },
            ],
            acquisition: [
              {
                'id': 'current',
                'data': <String, dynamic>{'campaign': 'host-2026'},
              },
            ],
            failing: const {'onboarding'},
          ),
        );

        final result = await manager.exportAccountSubcollections('user-uid');

        String idOf(Object? section) =>
            ((section as List).single as Map)['id'] as String;
        expect(idOf(result['ingredients']), 'saffran');
        expect(idOf(result['acquisition']), 'current');

        // No empty list for the refused leg: `onboarding: []` beside a failure
        // marker reads as "you completed no onboarding steps", a claim this
        // section cannot make when the read never returned.
        expect(result.containsKey('onboarding'), isFalse);
        expect(result['onboarding_error_code'], 'onboarding-export-failed');

        // `error_code` without `error`: `DataExportService` renders the first
        // as "may be incomplete" and the second as "could not be exported".
        // The second would be false about two collections the subject has.
        expect(
          result['error_code'],
          'account-subcollections-partial-export-failure',
        );
        expect(result.containsKey('error'), isFalse);
      });

      test('the refused leg never carries the raw exception', () async {
        final manager = PreferencesExportManager(
          dataExportRepository: _FakeAccountSubsRepository(
            failing: const {'acquisition'},
          ),
        );

        final result = await manager.exportAccountSubcollections('user-uid');

        expect(result['acquisition_error'], 'Could not export acquisition.');
        expect(jsonEncode(result), isNot(contains('permission-denied')));
      });
    });

    // BUT-1992: `deleteUserPreferences` sweeps the whole collection, so a second
    // settings document was erasable but not exportable.
    test('a second settings document reaches the bundle', () async {
      final manager = PreferencesExportManager(
        dataExportRepository: _FakeAccountSubsRepository(
          settings: [
            {
              'id': 'preferences',
              'data': <String, dynamic>{'theme': 'dark'},
            },
            {
              'id': 'experimental',
              'data': <String, dynamic>{'beta': true},
            },
          ],
        ),
      );

      final result = await manager.exportPreferences('user-uid');

      expect((result['preferences'] as Map)['theme'], 'dark');
      expect(result['preferences_exist'], isTrue);
      final others = result['other_settings'] as List;
      expect(others, hasLength(1));
      expect((others.single as Map)['setting_id'], 'experimental');
    });

    // BUT-2607: both stamps are stored without a zone, and the bundle promises
    // UTC.
    test('what is kept from a shared recipe is exported in UTC', () async {
      final local = DateTime(2026, 10, 8, 12);
      final manager = PreferencesExportManager(
        dataExportRepository: _FakeAccountSubsRepository(
          settings: [
            {
              'id': 'shared_recipe_r1',
              'data': <String, dynamic>{
                'recipeId': 'r1',
                'core': {
                  'sourceArtefact': {'fetchedAt': local.toIso8601String()},
                  'tagOverrides': {'lastEditedAt': local.toIso8601String()},
                },
              },
            },
          ],
        ),
      );

      final result = await manager.exportPreferences('user-uid');

      final row = (result['other_settings'] as List).single as Map;
      final utc = local.toUtc().toIso8601String();
      expect(utc, endsWith('Z'));
      expect(row['core']['sourceArtefact']['fetchedAt'], utc);
      expect(row['core']['tagOverrides']['lastEditedAt'], utc);
    });

    test('confirmed allergen corrections are exported (BUT-2607)', () async {
      final manager = PreferencesExportManager(
        dataExportRepository: _FakeAccountSubsRepository(
          settings: [
            {
              'id': 'allergen_confirmations',
              'data': <String, dynamic>{
                'recipes': {
                  'r1': {'gluten': 'abc'},
                },
              },
            },
          ],
        ),
      );

      final result = await manager.exportPreferences('user-uid');

      final row = (result['other_settings'] as List).single as Map;
      expect(row['setting_id'], 'allergen_confirmations');
      expect(row['recipes'], {
        'r1': {'gluten': 'abc'},
      });
    });

    test('no settings at all is reported as absent, not invented', () async {
      final manager = PreferencesExportManager(
        dataExportRepository: _FakeAccountSubsRepository(),
      );

      final result = await manager.exportPreferences('user-uid');

      expect(result['preferences_exist'], isFalse);
      expect(result.containsKey('other_settings'), isFalse);
    });

    // BUT-2003. The settings query has no `orderBy`, so past its cap the
    // `preferences` document can fall outside the page. Picking it out of that
    // page made the bundle state `preferences_exist: false` about a user who
    // has preferences — an export ASSERTING absence, which is the one failure
    // worse than admitting a list was clipped.
    test('preferences survive a settings collection past its cap', () async {
      final cap = ExportPaginationHelper.getLimitForType('user_settings');
      final manager = PreferencesExportManager(
        dataExportRepository: _FakeAccountSubsRepository(
          settings: [
            // `cap` other documents first, so the page is full before the one
            // that matters is reached — exactly the ordering the live query
            // gives no guarantee against.
            for (var i = 0; i < cap; i++)
              {
                'id': 'extra-$i',
                'data': <String, dynamic>{'n': i},
              },
            {
              'id': 'preferences',
              'data': <String, dynamic>{'theme': 'dark'},
            },
          ],
        ),
      );

      final result = await manager.exportPreferences('user-uid');

      expect(result['preferences_exist'], isTrue);
      expect((result['preferences'] as Map)['theme'], 'dark');
      // And the clipped remainder says so rather than passing as the whole set.
      expect(result['other_settings_truncated'], isTrue);
      expect(
        result['other_settings_note'],
        contains('first $cap settings documents'),
      );
    });

    test(
      'a refused preferences read fails the section, not silently',
      () async {
        final manager = PreferencesExportManager(
          dataExportRepository: _FakeAccountSubsRepository(
            failing: const {'preferences_document'},
          ),
        );

        final result = await manager.exportPreferences('user-uid');

        // Deliberately NOT the per-leg isolation the account-subcollections
        // section got: `preferences_exist` is a claim about the user, and there
        // is no honest value for it when the read did not return. The section
        // fails outright instead.
        expect(result['error_code'], 'preferences-export-failed');
        expect(result.containsKey('preferences_exist'), isFalse);
        expect(jsonEncode(result), isNot(contains('permission-denied')));
      },
    );

    // The other side of the skip: when `preferences` DOES land inside the
    // page, it must be dropped from `other_settings` rather than appearing
    // twice — once in its own key and once as an ordinary settings row.
    test('a preferences row inside the page is not exported twice', () async {
      final cap = ExportPaginationHelper.getLimitForType('user_settings');
      final manager = PreferencesExportManager(
        dataExportRepository: _FakeAccountSubsRepository(
          settings: [
            {
              'id': 'preferences',
              'data': <String, dynamic>{'theme': 'dark'},
            },
            for (var i = 0; i < cap; i++)
              {
                'id': 'extra-$i',
                'data': <String, dynamic>{'n': i},
              },
          ],
        ),
      );

      final result = await manager.exportPreferences('user-uid');

      expect(result['preferences_exist'], isTrue);
      final others = result['other_settings'] as List;
      expect(
        others.map((o) => (o as Map)['setting_id']),
        isNot(contains('preferences')),
      );
      // The page held `cap` rows and one of them was the skipped
      // `preferences`, so this is the case where `other_settings` carries
      // one fewer than the cap.
      expect(others, hasLength(cap - 1));
      expect(result['other_settings_truncated'], isTrue);
    });

    // BUT-2004, the same shape one section over: `get` and `list` are
    // separately evaluated verbs, so a refused COLLECTION read must not throw
    // away the preferences document the by-id read already returned.
    test(
      'a refused settings collection keeps the preferences it has',
      () async {
        final manager = PreferencesExportManager(
          dataExportRepository: _FakeAccountSubsRepository(
            settings: [
              {
                'id': 'preferences',
                'data': <String, dynamic>{'theme': 'dark'},
              },
            ],
            failing: const {'settings'},
          ),
        );

        final result = await manager.exportPreferences('user-uid');

        expect(result['preferences_exist'], isTrue);
        expect((result['preferences'] as Map)['theme'], 'dark');
        expect(
          result['other_settings_error_code'],
          'other-settings-export-failed',
        );
        // Partial, not outright — the subject DID receive their preferences.
        expect(result['error_code'], 'preferences-partial-export-failure');
        expect(result.containsKey('error'), isFalse);
        expect(jsonEncode(result), isNot(contains('permission-denied')));
      },
    );
  });
}
