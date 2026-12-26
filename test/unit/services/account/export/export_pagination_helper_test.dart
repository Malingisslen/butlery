/// Direct unit tests for the export helpers (BUT-1149 coverage burndown —
/// previously zero direct coverage).
///
/// Covers the pure pieces that don't need a live Firestore: [sanitizeForJson]
/// (turns Firestore-native types into JSON-safe values for GDPR exports) and
/// ExportPaginationHelper.getLimitForType (per-content-type export caps). The
/// cursor-pagination methods (paginatedQuery etc.) drive real Query/get() calls
/// and are out of scope here — they belong in an emulator-backed test.
library;

import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/services/account/export/export_pagination_helper.dart';

void main() {
  group('sanitizeForJson', () {
    test('passes primitives and null through unchanged', () {
      expect(sanitizeForJson(null), isNull);
      expect(sanitizeForJson('text'), 'text');
      expect(sanitizeForJson(42), 42);
      expect(sanitizeForJson(3.5), 3.5);
      expect(sanitizeForJson(true), true);
    });

    test('converts a UTC DateTime to an ISO-8601 string', () {
      expect(
        sanitizeForJson(DateTime.utc(2026, 1, 1)),
        '2026-01-01T00:00:00.000Z',
      );
    });

    test('converts a Timestamp to a string', () {
      final result = sanitizeForJson(Timestamp.fromDate(DateTime.utc(2026)));
      expect(result, isA<String>());
    });

    test(
      'converts a LOCAL DateTime to UTC, so the printed instant carries Z',
      () {
        // Expected side is computed, never a literal: a literal would pin the
        // host's offset and pass or fail by where the suite runs.
        final local = DateTime(2026, 1, 1, 9);
        expect(
          local.isUtc,
          isFalse,
          reason: 'the fixture must be local to bite',
        );
        expect(sanitizeForJson(local), local.toUtc().toIso8601String());
      },
    );

    test('converts a LOCAL Timestamp to UTC', () {
      final local = DateTime(2026, 1, 1, 9);
      expect(
        sanitizeForJson(Timestamp.fromDate(local)),
        local.toUtc().toIso8601String(),
      );
    });

    test('converts a GeoPoint to a lat/long map', () {
      expect(sanitizeForJson(const GeoPoint(59.3, 18.0)), {
        'latitude': 59.3,
        'longitude': 18.0,
      });
    });

    test('converts a DocumentReference to its path', () {
      final ref = FakeFirebaseFirestore().collection('recipes').doc('r1');
      expect(sanitizeForJson(ref), 'recipes/r1');
    });

    test('converts a Blob to a byte-count placeholder', () {
      final blob = Blob(Uint8List.fromList([1, 2, 3]));
      expect(sanitizeForJson(blob), '[binary data: 3 bytes]');
    });

    test('recurses into maps, stringifying keys and sanitizing values', () {
      final result = sanitizeForJson({
        1: 'one',
        'when': DateTime.utc(2026, 1, 2),
      });
      expect(result, {
        '1': 'one',
        'when': '2026-01-02T00:00:00.000Z',
      });
    });

    test('recurses into lists', () {
      final result = sanitizeForJson([1, DateTime.utc(2026, 1, 3), 'x']);
      expect(result, [1, '2026-01-03T00:00:00.000Z', 'x']);
    });

    test('GDPR completeness (PR #211, criterion 15): a nested ingredient '
        'section survives the recipe export — no field allowlist drops it', () {
      // The recipe export dumps the whole document through sanitizeForJson;
      // there is no field allowlist, so structuredIngredients[].section is
      // included (Art. 15 completeness).
      final recipeData = {
        'title': 'Kanelbullar',
        'ingredients': ['5 dl vetemjöl', '75 g smör'],
        'structuredIngredients': [
          {'name': 'vetemjöl', 'raw': '5 dl vetemjöl', 'section': 'Deg'},
          {'name': 'smör', 'raw': '75 g smör', 'section': 'Fyllning'},
        ],
      };
      final exported = sanitizeForJson(recipeData) as Map<String, dynamic>;
      final structured = exported['structuredIngredients'] as List<dynamic>;
      expect((structured[0] as Map)['section'], 'Deg');
      expect((structured[1] as Map)['section'], 'Fyllning');
    });
  });

  group('sanitizeTimestamp', () {
    test('leaves a string that already carries Z alone', () {
      expect(
        sanitizeTimestamp('2026-05-06T09:00:00.000Z'),
        '2026-05-06T09:00:00.000Z',
      );
    });

    test('reads a zone-less string as local and prints it as UTC', () {
      final local = DateTime(2026, 5, 6, 9);
      expect(
        sanitizeTimestamp(local.toIso8601String()),
        local.toUtc().toIso8601String(),
      );
    });

    test('returns null for anything it cannot render as an instant', () {
      // The null arm is what lets a caller keep its own fallback: the
      // audit-log chain is `sanitizeTimestamp(..) ?? raw ?? 'unknown'`, so a
      // value this cannot parse must be passed through rather than replaced.
      expect(sanitizeTimestamp('inte ett datum'), isNull);
      expect(sanitizeTimestamp(''), isNull);
      expect(sanitizeTimestamp(42), isNull);
      expect(sanitizeTimestamp(null), isNull);
    });
  });

  group('getLimitForType', () {
    test('returns the configured limit for a known type', () {
      expect(ExportPaginationHelper.getLimitForType('recipes'), 2000);
      expect(ExportPaginationHelper.getLimitForType('shopping_lists'), 500);
    });

    test('falls back to the default batch size for an unknown type', () {
      expect(
        ExportPaginationHelper.getLimitForType('not_a_type'),
        ExportPaginationHelper.defaultBatchSize,
      );
    });

    // BUT-2003. The account-subcollection tests derive their expected cap from
    // `getLimitForType`, so both sides of every assertion there move together:
    // deleting one of these entries makes the type unknown, the cap silently
    // becomes `defaultBatchSize`, and every one of those tests stays green
    // while `onboarding` and `acquisition` widen from 50 to 500. The literal
    // has to be pinned somewhere, and this is the file that owns the map.
    test('the account-subcollection caps are declared, not fallen back to', () {
      expect(ExportPaginationHelper.getLimitForType('user_ingredients'), 500);
      expect(ExportPaginationHelper.getLimitForType('user_onboarding'), 50);
      expect(ExportPaginationHelper.getLimitForType('user_acquisition'), 50);
      // Equal to the fallback, so only the map entry can show it is declared.
      expect(ExportPaginationHelper.exportLimits['user_settings'], 500);
      // The two 50s would also pass if the entry were missing and the fallback
      // happened to be 50, so the fallback is asserted to be something else.
      expect(ExportPaginationHelper.defaultBatchSize, isNot(50));
    });

    // BUT-2028. The cap equals `defaultBatchSize` today, so `getLimitForType`
    // cannot tell a declared entry from the fallback. Reading the map directly
    // can: a deleted entry is null, a widened one is not 500.
    test('the ingredient-suggestions cap is declared, not fallen back to', () {
      expect(
        ExportPaginationHelper.exportLimits['ingredient_suggestions'],
        500,
      );
    });

    test('the household-allergen-shares cap is declared', () {
      expect(
        ExportPaginationHelper.exportLimits['household_allergen_shares'],
        50,
      );
    });

    test('the comment-likes cap is declared', () {
      expect(ExportPaginationHelper.exportLimits['comment_likes'], 1000);
    });

    test('the live-menu-votes cap is declared', () {
      expect(ExportPaginationHelper.exportLimits['live_menu_votes'], 500);
    });

    test('the trash cap is declared', () {
      expect(ExportPaginationHelper.exportLimits['user_trash'], 200);
    });

    test('the open recipe links share the recipes\' own cap', () {
      expect(
        ExportPaginationHelper.exportLimits['user_recipe_links'],
        ExportPaginationHelper.exportLimits['recipes'],
      );
    });

    test('the profile-copy cap is declared', () {
      expect(ExportPaginationHelper.exportLimits['user_public_recipes'], 200);
    });

    test('the cap for the saves count is declared', () {
      expect(
        ExportPaginationHelper.exportLimits['user_public_recipe_stats'],
        10,
      );
    });

    test('the recipe-suggestion caps are declared per direction', () {
      expect(
        ExportPaginationHelper.exportLimits['recipe_suggestions_made'],
        200,
      );
      expect(
        ExportPaginationHelper.exportLimits['recipe_suggestions_received'],
        200,
      );
    });

    // BUT-1701. Read off the map rather than through `getLimitForType`: a
    // deleted entry falls back to `defaultBatchSize` (500), which would keep
    // every cap-derived assertion in the manager suites moving in step with it.
    // The three caps that differ from that fallback are the ones a deleted
    // entry changes; the 500s are only pinned by this map read.
    test('the BUT-1701 caps are declared at the repository defaults', () {
      const expected = {
        'friend_categories': 100,
        'outgoing_blocks': 500,
        'reports_filed': 500,
        'category_preferences': 200,
        'list_category_orders': 200,
      };
      for (final entry in expected.entries) {
        expect(
          ExportPaginationHelper.exportLimits[entry.key],
          entry.value,
          reason: entry.key,
        );
      }
    });
  });

  // BUT-1662: fetchCapped is the single primitive every GDPR export section
  // now routes its capped read through, so its boundary contract is asserted
  // here once rather than re-proved per section. The dangerous direction is a
  // clipped bundle that does NOT declare itself truncated — the user believes
  // the Art. 15 export is complete — so both sides of the flip point are
  // pinned, plus the trim of the probe row.
  group('fetchCapped (BUT-1662)', () {
    // 'personal_tag_groups' == 100: small enough to build fixtures for, and
    // derived (never hardcoded) so re-tuning the cap can't fail this suite.
    const type = 'personal_tag_groups';
    final cap = ExportPaginationHelper.getLimitForType(type);

    /// Records the requested size and echoes exactly [available] rows, so the
    /// test drives "how many rows the source holds" independently of what the
    /// helper asked for.
    ({Future<List<int>> Function(int) fetch, List<int> requested}) source(
      int available,
    ) {
      final requested = <int>[];
      return (
        fetch: (max) async {
          requested.add(max);
          return List<int>.generate(available, (i) => i);
        },
        requested: requested,
      );
    }

    test(
      'probes one past the cap so "exactly cap" stays distinguishable',
      () async {
        // If the helper asked for `cap`, a full source and a clipped source
        // both return `cap` rows and the truncation flag becomes a coin flip.
        expect(cap, greaterThan(0), reason: 'fixture premise');
        final s = source(0);
        await ExportPaginationHelper.fetchCapped<int>(
          type: type,
          fetch: s.fetch,
        );
        expect(s.requested, [cap + 1]);
      },
    );

    test('an unknown type probes one past the default batch size', () async {
      final s = source(0);
      await ExportPaginationHelper.fetchCapped<int>(
        type: 'not_a_type',
        fetch: s.fetch,
      );
      expect(s.requested, [ExportPaginationHelper.defaultBatchSize + 1]);
    });

    test('below the cap: every row kept, not truncated', () async {
      final result = await ExportPaginationHelper.fetchCapped<int>(
        type: type,
        fetch: source(3).fetch,
      );
      expect(result.items, hasLength(3));
      expect(result.length, 3);
      expect(result.truncated, isFalse);
    });

    test('exactly at the cap: complete, so NOT truncated', () async {
      // The flip point. `length >= cap` would stamp this complete export as
      // truncated — a false incompleteness claim on a GDPR bundle (BUT-1562).
      final result = await ExportPaginationHelper.fetchCapped<int>(
        type: type,
        fetch: source(cap).fetch,
      );
      expect(result.items, hasLength(cap));
      expect(result.truncated, isFalse);
    });

    test('one past the cap: truncated, and the probe row is trimmed', () async {
      final result = await ExportPaginationHelper.fetchCapped<int>(
        type: type,
        fetch: source(cap + 1).fetch,
      );
      expect(result.truncated, isTrue);
      expect(result.items, hasLength(cap));
      // The trimmed row is the last one — the retained rows are the leading
      // `cap`, which for ordered queries (e.g. notification_history's
      // sentAt-desc) means the most recent are what survive.
      expect(result.items.last, cap - 1);
    });

    test('propagates a source failure instead of reporting an empty '
        'complete export', () async {
      // A swallowed read error here would surface as `total_count: 0` with no
      // truncation flag — an export that looks complete and empty. The callers
      // own the try/catch that turns this into a section-level {'error': ...}.
      await expectLater(
        ExportPaginationHelper.fetchCapped<int>(
          type: type,
          fetch: (_) async => throw StateError('permission-denied'),
        ),
        throwsA(isA<StateError>()),
      );
    });
  });

  // BUT-1701. A cap below the batch size used to be overshot by the batch, so
  // a section capped at 7 with 10-row batches shipped 10 rows.
  //
  // Every case here finishes within ONE batch: `FakeFirebaseFirestore` applies
  // `limit` before `startAfterDocument`, so it cannot serve a second page, and
  // the clamp of a later batch is therefore not exercised by this suite.
  group('paginatedQuery clamps its batch to the allowance', () {
    late FakeFirebaseFirestore firestore;

    setUp(() async {
      firestore = FakeFirebaseFirestore();
      for (var i = 0; i < 12; i++) {
        await firestore.collection('rows').doc('r$i').set({'n': i});
      }
    });

    Query<Map<String, dynamic>> ordered() =>
        firestore.collection('rows').orderBy('n');

    test('an allowance below the batch size is not overshot', () async {
      final docs = await ExportPaginationHelper.paginatedQuery(
        query: ordered(),
        batchSize: 10,
        maxDocuments: 7,
      );

      expect(docs, hasLength(7));
      // The leading rows survive: a clamp that dropped the wrong end would
      // still return seven.
      expect(docs.map((d) => d.id), [for (var i = 0; i < 7; i++) 'r$i']);
    });

    test(
      'an allowance equal to the batch size returns exactly one batch',
      () async {
        final docs = await ExportPaginationHelper.paginatedQuery(
          query: ordered(),
          batchSize: 10,
          maxDocuments: 10,
        );

        expect(docs, hasLength(10));
      },
    );

    test('a collection smaller than the allowance is returned whole', () async {
      final docs = await ExportPaginationHelper.paginatedQuery(
        query: ordered(),
        batchSize: 20,
        maxDocuments: 100,
      );

      expect(docs, hasLength(12));
    });
  });
}
