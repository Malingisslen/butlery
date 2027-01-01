import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/bootstrap/firestore_cache_wipe.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/repositories/household_absence_store.dart';
import 'package:butlery/services/family/own_trip_store.dart';
import 'package:butlery/services/import/pending_import_store.dart';
import 'package:butlery/services/import/waiting_links_store.dart';
import 'package:butlery/services/offline/deleted_source_texts_store.dart';
import 'package:butlery/services/tagging/retag_checked_store.dart';
import 'package:butlery/services/tagging/sent_food_corrections_store.dart';
import 'package:butlery/services/offline/recipe_comment_seen_store.dart';
import 'package:butlery/services/menu/lunchbox_days_store.dart';
import 'package:butlery/services/menu/party_ask_store.dart';
import 'package:butlery/services/menu/week_wish_store.dart';
import 'package:butlery/services/cooking/cooking_step_memory.dart';
import 'package:butlery/services/menu/seen_changes_store.dart';
import 'package:butlery/services/menu/weekly_menu_draft_store.dart';
import 'package:butlery/services/menu/week_review/week_review_store.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/notifications/reminder_settings_store.dart';
import 'package:butlery/services/persistence/account_pref_keys.dart';
import 'package:butlery/services/persistence/auto_save_manager.dart';
import 'package:butlery/services/shopping/dismissed_dietary_hints_store.dart';
import 'package:butlery/services/shopping/store_order_learner.dart';
import 'package:butlery/services/shopping/week_list_follow_notice.dart';
import 'package:butlery/viewmodels/photo_import/draft_image_store_stub.dart'
    if (dart.library.io) 'package:butlery/viewmodels/photo_import/draft_image_store_io.dart'
    if (dart.library.js_interop) 'package:butlery/viewmodels/photo_import/draft_image_store_web.dart'
    as image_store;
import 'package:butlery/viewmodels/recipe_form/recipe_auto_save_manager.dart';

/// Whether a sign-out is one the user made or one the app made.
///
/// PQ-12 = A: drafts go when the user logs out herself and stay at an
/// automatic logout, so she can finish what she was typing when a token
/// expires. Their owner id keeps another account from reading them.
enum DeviceCleanupReason { explicitSignOut, automaticSignOut }

/// The device drafts that hold a person's text, outside the offline database,
/// and the clearing a sign-out does on them.
///
/// The offline write queue is not here: only `SignOutGuard` may throw it away.
class LocalUserDataRegistry {
  const LocalUserDataRegistry._();

  static const String photoImportDraftKey = 'photo_import_draft_v1';
  static const String textImportDraftKey = 'text_import_draft_v1';
  static const String groupCreationDraftKey = 'group_creation_draft_v1';
  static const String pendingImportUrlKey = WaitingLinksStore.singleLinkKey;

  /// One comment draft per recipe, so the key carries the recipe id.
  static const String commentDraftKeyPrefix = 'comment_draft_v1_';
  static String commentDraftKey(String recipeId) =>
      '$commentDraftKeyPrefix$recipeId';

  /// Keys written through [AutoSaveManager], each with a sibling owner key.
  static const List<String> autoSavedKeys = [
    photoImportDraftKey,
    textImportDraftKey,
    groupCreationDraftKey,
    pendingImportUrlKey,
  ];

  /// Written by the removed `PersistenceService` recipe and menu cache, which
  /// held a person's recipes and menu in plain text. Nothing writes them now,
  /// but installs from before the removal may still carry them.
  static const String legacyRecipesCacheKey = 'butlery_recipes';
  static const String legacyCurrentMenuKey = 'butlery_current_menu';
  static const String legacyLastUpdatedKey = 'butlery_last_updated';

  static const List<String> legacyUserPrefsKeys = [
    legacyRecipesCacheKey,
    legacyCurrentMenuKey,
    legacyLastUpdatedKey,
  ];

  /// Clears what [reason] allows, and, once [firestoreWritesSettled], asks a later
  /// start to empty Firestore's own cache. Every store it calls logs its own errors
  /// and does not throw, so a sign-out cannot fail on it.
  static Future<void> clearDrafts({
    required String? userId,
    required DeviceCleanupReason reason,
    bool firestoreWritesSettled = false,
  }) async {
    // Health-adjacent and worthless to keep, so it goes on every sign-out,
    // the automatic one included (BUT-2494).
    await DismissedDietaryHintsStore.clearAll();
    // Who changed which dish is another member's activity: it goes on every
    // sign-out too.
    await SeenChangesStore.clearAll();
    // Where the person is away is about their whereabouts: it goes on every
    // sign-out too (hushållet del 5b).
    await OwnTripStore.clearAll();
    await HouseholdAbsenceStore.clearAll();
    // What last week's settling took from the pantry, kept for Ångra: it goes
    // on every sign-out (hushållet del 8, K11).
    await WeekReviewStore.clearAll();
    await _clearAccountPrefs(AccountPrefKeys.clearedOnEverySignOut);
    if (reason == DeviceCleanupReason.automaticSignOut) {
      await _clearLegacyPrefs();
      await FirestoreCacheWipe.cancel();
      return;
    }
    await _clearPrefs();
    await _clearAccountPrefs(AccountPrefKeys.clearedOnExplicitSignOut);
    // Not awaited: a temp-file delete must not hold a sign-out up.
    unawaited(image_store.clearStagedDraftImage());
    await WeeklyMenuOverflowTrayStore.clearAll(userId: userId);
    await WeeklyMenuDraftStore.clearAll(userId: userId);
    await LunchboxDaysStore.clearAll();
    await PartyAskStore.clearAll();
    await WeekWishStore.clearAll();
    await CookingStepMemory.clearAll();
    await DeletedSourceTextsStore.clearAll();
    await RetagCheckedStore.clearAll();
    await SentFoodCorrectionsStore.clearAll();
    await RecipeCommentSeenStore.clearAll();
    await ReminderSettingsStore.clearAll();
    await WaitingLinksStore.clearAll();
    await PendingImportStore.clearAll();
    await RecipeFormAutoSaveManager.clearDraftsFor(userId);
    if (firestoreWritesSettled) {
      await FirestoreCacheWipe.request();
    } else {
      await FirestoreCacheWipe.cancel();
    }
  }

  static Future<void> _clearLegacyPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      for (final key in legacyUserPrefsKeys) {
        await prefs.remove(key);
      }
    } catch (e) {
      AppLogger.warning(
        'LocalUserDataRegistry: could not clear legacy prefs ($e)',
      );
    }
  }

  /// Every account's, as the stores beside it do.
  static Future<void> _clearAccountPrefs(List<String> bases) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final doomed = AccountPrefKeys.matching(prefs.getKeys(), bases).toList();
      for (final key in doomed) {
        await prefs.remove(key);
      }
    } catch (e) {
      AppLogger.warning(
        'LocalUserDataRegistry: could not clear account prefs ($e)',
      );
    }
  }

  static Future<void> _clearPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final doomed = <String>{
        for (final key in autoSavedKeys) ...[
          key,
          AutoSaveManager.ownerKeyFor(key),
        ],
        ...prefs.getKeys().where((k) => k.startsWith(commentDraftKeyPrefix)),
        WeekListFollowNoticeStore.storageKey,
        StoreOrderLearner.storageKey,
        ...legacyUserPrefsKeys,
      };
      for (final key in doomed) {
        await prefs.remove(key);
      }
    } catch (e) {
      AppLogger.warning('LocalUserDataRegistry: could not clear drafts ($e)');
    }
  }
}
