// Every device draft is cleared by the registry, and none is added behind it.

import 'dart:io';
import 'dart:typed_data';

import 'package:butlery/core/bootstrap/firestore_cache_wipe.dart';
import 'package:butlery/repositories/household_absence_store.dart';
import 'package:butlery/services/auth/local_user_data_registry.dart';
import 'package:butlery/services/cooking/cooking_step_memory.dart';
import 'package:butlery/services/family/own_trip_store.dart';
import 'package:butlery/services/import/waiting_links_store.dart';
import 'package:butlery/services/menu/lunchbox_days_store.dart';
import 'package:butlery/services/menu/party_ask_store.dart';
import 'package:butlery/services/menu/week_wish_store.dart';
import 'package:butlery/services/offline/deleted_source_texts_store.dart';
import 'package:butlery/services/offline/recipe_comment_seen_store.dart';
import 'package:butlery/services/notifications/push_token_ownership.dart';
import 'package:butlery/services/persistence/account_pref_keys.dart';
import 'package:butlery/services/notifications/reminder_settings_store.dart';
import 'package:butlery/services/menu/seen_changes_store.dart';
import 'package:butlery/services/menu/week_review/week_review_store.dart';
import 'package:butlery/services/persistence/auto_save_manager.dart';
import 'package:butlery/services/shopping/dismissed_dietary_hints_store.dart';
import 'package:butlery/services/shopping/store_order_learner.dart';
import 'package:butlery/services/shopping/week_list_follow_notice.dart';
import 'package:butlery/viewmodels/photo_import/draft_image_store_io.dart'
    as image_store;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, Object> _everyDraft() {
  final values = <String, Object>{};
  for (final key in LocalUserDataRegistry.autoSavedKeys) {
    values[key] = 'text';
    values[AutoSaveManager.ownerKeyFor(key)] = 'alice';
  }
  final commentKey = LocalUserDataRegistry.commentDraftKey('r1');
  values[commentKey] = 'text';
  values[AutoSaveManager.ownerKeyFor(commentKey)] = 'alice';
  // The notice of what the week menu did to a list names the user's rows.
  values[WeekListFollowNoticeStore.storageKey] = '{}';
  // What the phone learned about the order the user shops a store in.
  values[StoreOrderLearner.storageKey] = '{}';
  // The recipes whose stored page text the owner deleted, not yet answered.
  values['${DeletedSourceTextsStore.keyPrefix}alice'] = ['r1'];
  // When the owner last had a recipe's comments open, per account.
  values['${RecipeCommentSeenStore.keyPrefix}alice'] = '{"r1":1}';
  // The step each recipe was left on in cooking mode.
  values[CookingStepMemory.prefsKey] = '{"r1":2}';
  // The links waiting to be imported, per account.
  values['${WaitingLinksStore.keyPrefix}alice'] = ['x'];
  values['${WaitingLinksStore.keyPrefix}bob'] = ['x'];
  values['unrelated_setting'] = 'keep';
  return values;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues(_everyDraft()));

  test('an explicit sign-out clears every draft and owner key', () async {
    await LocalUserDataRegistry.clearDrafts(
      userId: 'alice',
      reason: DeviceCleanupReason.explicitSignOut,
    );

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getKeys(), {'unrelated_setting'});
  });

  test('an automatic sign-out keeps the waiting links', () async {
    await LocalUserDataRegistry.clearDrafts(
      userId: 'alice',
      reason: DeviceCleanupReason.automaticSignOut,
    );

    final prefs = await SharedPreferences.getInstance();
    expect(
      prefs.getStringList('${WaitingLinksStore.keyPrefix}alice'),
      isNotNull,
    );
  });

  group('values kept per account', () {
    // Written out, not read from the list under test: a key that falls off
    // that list must leave something behind here.
    const health = [
      'butlery_recipe_allergen_filters',
      'butlery_recipe_dietary_filters',
    ];
    const bases = [
      ...health,
      'butlery_search_history',
      'butlery_recipe_time_filters',
      'butlery_recipe_mealtype_filters',
      'butlery_recipe_rating_filters',
      'butlery_recipe_personaltag_filters',
      'butlery_recipe_excluded_personaltag_filters',
      'butlery_recipe_favorites_only',
      'butlery_recipe_list_scroll_offset',
      'menu_shopping_last_options',
      'menu_two_week_pair',
      'butlery_onboarding_banner_dismissed',
      'butlery_onboarding_welcome_dismissed',
      'sessions_revoked_checked_signin_ms_v1',
    ];
    const revokedNoticeSeen = 'sessions_revoked_seen_ms_v1_alice';

    Set<String> keysFor(Iterable<String> bases) => {
      for (final base in bases) ...[base, '${base}_alice', '${base}_bob'],
    };

    setUp(
      () => SharedPreferences.setMockInitialValues({
        for (final key in keysFor(bases)) key: 'x',
        PushTokenOwnership.ownerKey: 'alice',
        revokedNoticeSeen: 1,
      }),
    );

    test('the list of keys to clear is the one written out here', () {
      expect(AccountPrefKeys.clearedOnExplicitSignOut.toSet(), bases.toSet());
    });

    test('an explicit sign-out removes every account\'s and the old un-keyed '
        'ones, but not whose push token the phone holds or that a notice was '
        'read', () async {
      await LocalUserDataRegistry.clearDrafts(
        userId: 'alice',
        reason: DeviceCleanupReason.explicitSignOut,
      );

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getKeys(), {
        PushTokenOwnership.ownerKey,
        revokedNoticeSeen,
      });
    });

    test(
      'an automatic sign-out removes only the allergen and diet filters',
      () async {
        await LocalUserDataRegistry.clearDrafts(
          userId: 'alice',
          reason: DeviceCleanupReason.automaticSignOut,
        );

        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getKeys(), {
          ...keysFor(bases).difference(keysFor(health)),
          PushTokenOwnership.ownerKey,
          revokedNoticeSeen,
        });
      },
    );
  });

  test('the deleted-texts list goes on an explicit sign-out, not an automatic '
      'one', () async {
    const store = DeletedSourceTextsStore();
    await store.add('alice', 'r1');

    await LocalUserDataRegistry.clearDrafts(
      userId: 'alice',
      reason: DeviceCleanupReason.automaticSignOut,
    );
    expect(await store.contains('alice', 'r1'), isTrue);

    await LocalUserDataRegistry.clearDrafts(
      userId: 'alice',
      reason: DeviceCleanupReason.explicitSignOut,
    );
    expect(await store.contains('alice', 'r1'), isFalse);
  });

  test('the comment-seen markers go on an explicit sign-out, not an automatic '
      'one', () async {
    const store = RecipeCommentSeenStore();
    final at = DateTime(2026, 12, 12, 9);
    await store.markSeen('alice', 'r1', at);

    await LocalUserDataRegistry.clearDrafts(
      userId: 'alice',
      reason: DeviceCleanupReason.automaticSignOut,
    );
    expect(await store.lastSeen('alice', 'r1'), at);

    await LocalUserDataRegistry.clearDrafts(
      userId: 'alice',
      reason: DeviceCleanupReason.explicitSignOut,
    );
    expect(await store.lastSeen('alice', 'r1'), isNull);
  });

  test(
    'an explicit sign-out whose writes were sent asks for the cache wipe',
    () async {
      await LocalUserDataRegistry.clearDrafts(
        userId: 'alice',
        reason: DeviceCleanupReason.explicitSignOut,
        firestoreWritesSettled: true,
      );

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(FirestoreCacheWipe.requestKey), isTrue);
    },
  );

  test('unsent Firestore writes mean no cache wipe is requested', () async {
    await LocalUserDataRegistry.clearDrafts(
      userId: 'alice',
      reason: DeviceCleanupReason.explicitSignOut,
    );

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.containsKey(FirestoreCacheWipe.requestKey), isFalse);
  });

  test(
    'a sign-out that leaves writes unsent withdraws an earlier wipe request',
    () async {
      for (final reason in DeviceCleanupReason.values) {
        SharedPreferences.setMockInitialValues({
          FirestoreCacheWipe.requestKey: true,
        });

        await LocalUserDataRegistry.clearDrafts(
          userId: 'alice',
          reason: reason,
        );

        final prefs = await SharedPreferences.getInstance();
        expect(
          prefs.containsKey(FirestoreCacheWipe.requestKey),
          isFalse,
          reason: '$reason',
        );
      }
    },
  );

  test('the legacy recipe and menu cache keys are registered', () {
    expect(LocalUserDataRegistry.legacyUserPrefsKeys, [
      'butlery_recipes',
      'butlery_current_menu',
      'butlery_last_updated',
    ]);
  });

  for (final reason in DeviceCleanupReason.values) {
    test('a $reason clears the legacy recipe and menu cache', () async {
      SharedPreferences.setMockInitialValues({
        ..._everyDraft(),
        'butlery_recipes': '[]',
        'butlery_current_menu': '[]',
        'butlery_last_updated': '2025-01-01T00:00:00.000',
      });

      await LocalUserDataRegistry.clearDrafts(userId: 'alice', reason: reason);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey('butlery_recipes'), isFalse);
      expect(prefs.containsKey('butlery_current_menu'), isFalse);
      expect(prefs.containsKey('butlery_last_updated'), isFalse);
      expect(prefs.containsKey('unrelated_setting'), isTrue);
    });
  }

  // Who changed which household dish is another member's activity, so the
  // device's seen posts go on every sign-out, the automatic one included.
  for (final reason in DeviceCleanupReason.values) {
    test('a $reason clears every account\'s seen household changes', () async {
      SharedPreferences.setMockInitialValues({
        ..._everyDraft(),
        '${SeenChangesStore.keyPrefix}alice': ['e1|1'],
        '${SeenChangesStore.keyPrefix}bob': ['e2|2'],
      });

      await LocalUserDataRegistry.clearDrafts(userId: 'alice', reason: reason);

      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getKeys().where((k) => k.startsWith(SeenChangesStore.keyPrefix)),
        isEmpty,
      );
      expect(prefs.containsKey('unrelated_setting'), isTrue);
    });
  }

  // Where a person is away is personal, so the device copy of their own trip
  // goes on every sign-out, the automatic one included (del 5b).
  for (final reason in DeviceCleanupReason.values) {
    test('a $reason clears every account\'s own trip', () async {
      SharedPreferences.setMockInitialValues({
        ..._everyDraft(),
        '${OwnTripStore.keyPrefix}alice': '{"from":"2026-12-23"}',
        '${OwnTripStore.keyPrefix}bob': '{"from":"2026-12-24"}',
      });

      await LocalUserDataRegistry.clearDrafts(userId: 'alice', reason: reason);

      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getKeys().where((k) => k.startsWith(OwnTripStore.keyPrefix)),
        isEmpty,
      );
      expect(prefs.containsKey('unrelated_setting'), isTrue);
    });
  }

  // Which household someone is in, or that they are in none, goes with them.
  for (final reason in DeviceCleanupReason.values) {
    test('a $reason clears every account\'s "no household"', () async {
      SharedPreferences.setMockInitialValues({
        ..._everyDraft(),
        '${HouseholdAbsenceStore.keyPrefix}week_alice': true,
        '${HouseholdAbsenceStore.keyPrefix}pantry_bob': true,
      });

      await LocalUserDataRegistry.clearDrafts(userId: 'alice', reason: reason);

      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getKeys().where(
          (k) => k.startsWith(HouseholdAbsenceStore.keyPrefix),
        ),
        isEmpty,
      );
      expect(prefs.containsKey('unrelated_setting'), isTrue);
    });
  }

  // What last week's settling took is kept for Ångra on this phone; it goes
  // on every sign-out (hushållet del 8).
  for (final reason in DeviceCleanupReason.values) {
    test('a $reason clears every account\'s week review state', () async {
      SharedPreferences.setMockInitialValues({
        ..._everyDraft(),
        '${WeekReviewStore.keyPrefix}done_alice': ['2026-W51'],
        '${WeekReviewStore.keyPrefix}hidden_bob': ['2026-W51'],
      });

      await LocalUserDataRegistry.clearDrafts(userId: 'alice', reason: reason);

      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getKeys().where((k) => k.startsWith(WeekReviewStore.keyPrefix)),
        isEmpty,
      );
      expect(prefs.containsKey('unrelated_setting'), isTrue);
    });
  }

  test('an automatic sign-out keeps the drafts (PQ-12 = A)', () async {
    await LocalUserDataRegistry.clearDrafts(
      userId: 'alice',
      reason: DeviceCleanupReason.automaticSignOut,
    );

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getKeys(), _everyDraft().keys.toSet());
    expect(prefs.containsKey(FirestoreCacheWipe.requestKey), isFalse);
  });

  // Which allergy reminders a person dismissed says what their household
  // avoids, so it must not outlive the account on a shared phone (BUT-2494).
  for (final reason in DeviceCleanupReason.values) {
    test(
      'a $reason clears every account\'s dismissed shopping reminders',
      () async {
        SharedPreferences.setMockInitialValues({
          ..._everyDraft(),
          '${DismissedDietaryHintsStore.keyPrefix}alice': ['i1|laktos'],
          '${DismissedDietaryHintsStore.keyPrefix}bob': ['i2|gluten'],
        });

        await LocalUserDataRegistry.clearDrafts(
          userId: 'alice',
          reason: reason,
        );

        final prefs = await SharedPreferences.getInstance();
        expect(
          prefs.getKeys().where(
            (k) => k.startsWith(DismissedDietaryHintsStore.keyPrefix),
          ),
          isEmpty,
        );
        expect(prefs.containsKey('unrelated_setting'), isTrue);
      },
    );
  }

  // The lunchbox weekdays are a convenience, cleared with the drafts on an
  // explicit sign-out and kept through an automatic one (BUT-2486 part 6).
  for (final reason in DeviceCleanupReason.values) {
    final clears = reason != DeviceCleanupReason.automaticSignOut;
    test(
      'a $reason ${clears ? 'clears' : 'keeps'} every account\'s lunchbox days',
      () async {
        SharedPreferences.setMockInitialValues({
          ..._everyDraft(),
          '${LunchboxDaysStore.keyPrefix}alice': ['mon', 'tue'],
          '${LunchboxDaysStore.keyPrefix}bob': ['fri'],
          '${LunchboxDaysStore.dinnerKeyPrefix}alice': ['mon'],
          '${LunchboxDaysStore.dinnerKeyPrefix}bob': <String>[],
          '${LunchboxDaysStore.leftoverKeyPrefix}bob': false,
        });

        await LocalUserDataRegistry.clearDrafts(
          userId: 'alice',
          reason: reason,
        );

        final prefs = await SharedPreferences.getInstance();
        expect(
          prefs.getKeys().where(
            (k) =>
                k.startsWith(LunchboxDaysStore.keyPrefix) ||
                k.startsWith(LunchboxDaysStore.dinnerKeyPrefix) ||
                k.startsWith(LunchboxDaysStore.leftoverKeyPrefix),
          ),
          clears ? isEmpty : hasLength(5),
        );
        expect(prefs.containsKey('unrelated_setting'), isTrue);
      },
    );
  }

  // A week wish and a food taken away can tell of an allergy, so they leave
  // with an explicit sign-out (BUT-2628, BUT-2674).
  for (final reason in DeviceCleanupReason.values) {
    final clears = reason != DeviceCleanupReason.automaticSignOut;
    test(
      'a $reason ${clears ? 'clears' : 'keeps'} every account\'s week wishes',
      () async {
        SharedPreferences.setMockInitialValues({
          ..._everyDraft(),
          '${WeekWishStore.keyPrefix}alice_2026-12-21': ['utan nötter'],
          '${WeekWishStore.keyPrefix}bob_2026-12-21': ['vegetariskt'],
          '${WeekWishStore.keyPrefix}alice_2026-12-21_foods': ['laxen'],
          '${WeekWishStore.keyPrefix}bob_2026-12-28_foods': ['ansjovisen'],
        });

        await LocalUserDataRegistry.clearDrafts(
          userId: 'alice',
          reason: reason,
        );

        final prefs = await SharedPreferences.getInstance();
        expect(
          prefs.getKeys().where((k) => k.startsWith(WeekWishStore.keyPrefix)),
          clears ? isEmpty : hasLength(4),
        );
        expect(prefs.containsKey('unrelated_setting'), isTrue);
      },
    );
  }

  test(
    'an explicit sign-out clears every account\'s party questions',
    () async {
      SharedPreferences.setMockInitialValues({
        ..._everyDraft(),
        '${PartyAskStore.keyPrefix}alice': ['2026-W52|sat|ask'],
        '${PartyAskStore.keyPrefix}bob': ['2026-W52|sun|done'],
      });

      await LocalUserDataRegistry.clearDrafts(
        userId: 'alice',
        reason: DeviceCleanupReason.explicitSignOut,
      );

      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getKeys().where((k) => k.startsWith(PartyAskStore.keyPrefix)),
        isEmpty,
      );
      expect(prefs.containsKey('unrelated_setting'), isTrue);
    },
  );

  // The reminder choices are per account and local, so they go with the
  // drafts on an explicit sign-out and stay through an automatic one.
  for (final reason in DeviceCleanupReason.values) {
    final clears = reason != DeviceCleanupReason.automaticSignOut;
    test(
      'a $reason ${clears ? 'clears' : 'keeps'} the reminder choices',
      () async {
        SharedPreferences.setMockInitialValues({
          ..._everyDraft(),
          '${ReminderSettingsStore.settingsKeyPrefix}alice': '{}',
          '${ReminderSettingsStore.plannedWeeksKeyPrefix}alice': ['2026-12-21'],
          '${ReminderSettingsStore.checkedWeekKeyPrefix}bob': '2026-12-21',
        });

        await LocalUserDataRegistry.clearDrafts(
          userId: 'alice',
          reason: reason,
        );

        final prefs = await SharedPreferences.getInstance();
        expect(
          prefs.getKeys().where((k) => k.startsWith('reminder_')),
          clears ? isEmpty : hasLength(3),
        );
        expect(prefs.containsKey('unrelated_setting'), isTrue);
      },
    );
  }

  test('an explicit sign-out deletes the staged photo draft file', () async {
    final dir = Directory.systemTemp.createTempSync('draft_img_');
    image_store.debugDraftImageDirOverride = dir;
    addTearDown(() {
      image_store.debugDraftImageDirOverride = null;
      dir.deleteSync(recursive: true);
    });
    final path = await image_store.stageDraftImage(
      Uint8List.fromList([1, 2, 3]),
    );
    expect(File(path!).existsSync(), isTrue);

    await LocalUserDataRegistry.clearDrafts(
      userId: 'alice',
      reason: DeviceCleanupReason.explicitSignOut,
    );
    for (var i = 0; i < 100 && File(path).existsSync(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }

    expect(File(path).existsSync(), isFalse);
  });

  test('no draft key is written outside the registry', () {
    final literal = RegExp(r"'[a-z_]+_draft_v1[a-z_]*'");
    final offenders = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      if (entity.path.endsWith('local_user_data_registry.dart')) continue;
      final hits = literal.allMatches(entity.readAsStringSync());
      if (hits.isNotEmpty) offenders.add(entity.path);
    }
    expect(
      offenders,
      isEmpty,
      reason:
          'Take a draft key from LocalUserDataRegistry so a sign-out clears it',
    );
  });
}
