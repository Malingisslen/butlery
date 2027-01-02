// The phone outlives the account: a SharedPreferences value that is about a
// person and is stored under a key without their uid is read by the next one.
// Every key lib/ declares must therefore be classified here.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

enum _Scope { perAccount, clearedAtSignOut, phoneSetting }

/// Keys built from a prefix are listed by the prefix.
const Map<String, (_Scope, String)> _classified = {
  'butlery_search_history': (_Scope.perAccount, 'about one account'),
  'butlery_recipe_time_filters': (_Scope.perAccount, 'about one account'),
  'butlery_recipe_mealtype_filters': (_Scope.perAccount, 'about one account'),
  'butlery_recipe_rating_filters': (_Scope.perAccount, 'about one account'),
  'butlery_recipe_allergen_filters': (_Scope.perAccount, 'about one account'),
  'butlery_recipe_dietary_filters': (_Scope.perAccount, 'about one account'),
  'butlery_recipe_personaltag_filters': (
    _Scope.perAccount,
    'about one account',
  ),
  'butlery_recipe_excluded_personaltag_filters': (
    _Scope.perAccount,
    'about one account',
  ),
  'butlery_recipe_favorites_only': (_Scope.perAccount, 'about one account'),
  'butlery_recipe_list_scroll_offset': (_Scope.perAccount, 'about one account'),
  'menu_shopping_last_options': (_Scope.perAccount, 'about one account'),
  'menu_two_week_pair': (_Scope.perAccount, 'about one account'),
  'butlery_onboarding_banner_dismissed': (
    _Scope.perAccount,
    'about one account',
  ),
  'butlery_onboarding_welcome_dismissed': (
    _Scope.perAccount,
    'about one account',
  ),
  'sessions_revoked_seen_ms_v1': (_Scope.perAccount, 'about one account'),
  'ai_reading_no_v1': (_Scope.perAccount, 'about one account'),
  'sessions_revoked_checked_signin_ms_v1': (
    _Scope.perAccount,
    'about one account',
  ),
  'acquisition_firestore_v1_': (_Scope.perAccount, 'uid in the key'),
  'acquisition_user_props_v1_': (_Scope.perAccount, 'uid in the key'),
  'first_recipe_source_v1_': (_Scope.perAccount, 'uid in the key'),
  'has_commented_v1_': (_Scope.perAccount, 'uid in the key'),
  'has_friend_v1_': (_Scope.perAccount, 'uid in the key'),
  'has_group_v1_': (_Scope.perAccount, 'uid in the key'),
  'social_onboarding_started_v1_': (_Scope.perAccount, 'uid in the key'),
  'menu_party_ask_v1_': (_Scope.perAccount, 'uid in the key'),
  'guest_allergy_card_done_': (_Scope.perAccount, 'uid in the key'),
  'guest_imports_used_': (_Scope.perAccount, 'uid in the key'),
  'guest_upgrade_retried_': (_Scope.perAccount, 'uid in the key'),
  'starter_recipes_seeded_': (_Scope.perAccount, 'uid in the key'),
  'household_meal_boxes_skipped_v1_': (_Scope.perAccount, 'uid in the key'),
  'household_pantry_skipped_v1_': (_Scope.perAccount, 'uid in the key'),
  'household_none_v1_': (_Scope.perAccount, 'uid in the key'),
  'retag_checked_v1_': (_Scope.perAccount, 'uid in the key'),
  'menu_dinner_days_v1_': (_Scope.perAccount, 'uid in the key'),
  'menu_leftover_dinners_v1_': (_Scope.perAccount, 'uid in the key'),
  'menu_lunchbox_days_v1_': (_Scope.perAccount, 'uid in the key'),
  'menu_seen_changes_v1_': (_Scope.perAccount, 'uid in the key'),
  'menu_week_wish_v1_': (_Scope.perAccount, 'uid in the key'),
  'own_trip_v1_': (_Scope.perAccount, 'uid in the key'),
  'week_review_v1_': (_Scope.perAccount, 'uid in the key'),
  'shopping_hint_dismissed_v1_': (_Scope.perAccount, 'uid in the key'),
  'recipe_comments_seen_v1_': (_Scope.perAccount, 'uid in the key'),
  'deleted_source_texts_v1_': (_Scope.perAccount, 'uid in the key'),
  'sent_corrections_v1_': (_Scope.perAccount, 'uid in the key'),
  'reminder_checked_week_v1_': (_Scope.perAccount, 'uid in the key'),
  'reminder_planned_weeks_v1_': (_Scope.perAccount, 'uid in the key'),
  'reminder_settings_v1_': (_Scope.perAccount, 'uid in the key'),
  'reminder_thaw_synced_v1_': (_Scope.perAccount, 'uid in the key'),
  'notification_preferences_': (_Scope.perAccount, 'uid in the key'),
  'pending_import_v1_': (_Scope.perAccount, 'uid in the key'),
  'waiting_import_links_v1_': (_Scope.perAccount, 'uid in the key'),
  'weekly_menu_draft_v1:': (_Scope.perAccount, 'uid in the key'),
  'weekly_menu_overflow_tray_v1:': (_Scope.perAccount, 'uid in the key'),
  'photo_import_draft_v1': (
    _Scope.clearedAtSignOut,
    'a draft or trace of what the person did',
  ),
  'text_import_draft_v1': (
    _Scope.clearedAtSignOut,
    'a draft or trace of what the person did',
  ),
  'group_creation_draft_v1': (
    _Scope.clearedAtSignOut,
    'a draft or trace of what the person did',
  ),
  'butlery_pending_import_url': (
    _Scope.clearedAtSignOut,
    'a draft or trace of what the person did',
  ),
  'comment_draft_v1_': (
    _Scope.clearedAtSignOut,
    'a draft or trace of what the person did',
  ),
  'recipe_draft_': (
    _Scope.clearedAtSignOut,
    'a draft or trace of what the person did',
  ),
  'recipe_drafts_metadata': (
    _Scope.clearedAtSignOut,
    'a draft or trace of what the person did',
  ),
  'cooking_step_memory_v1': (
    _Scope.clearedAtSignOut,
    'a draft or trace of what the person did',
  ),
  'store_order_pairs_v1': (
    _Scope.clearedAtSignOut,
    'a draft or trace of what the person did',
  ),
  'week_list_follow_notices_v1': (
    _Scope.clearedAtSignOut,
    'a draft or trace of what the person did',
  ),
  'butlery_recipes': (
    _Scope.clearedAtSignOut,
    'written by removed code; nothing reads it',
  ),
  'butlery_current_menu': (
    _Scope.clearedAtSignOut,
    'written by removed code; nothing reads it',
  ),
  'butlery_last_updated': (
    _Scope.clearedAtSignOut,
    'written by removed code; nothing reads it',
  ),
  'theme_mode': (_Scope.phoneSetting, 'how this phone shows the app'),
  'preferred_locale': (_Scope.phoneSetting, 'how this phone shows the app'),
  'butlery_view_mode': (_Scope.phoneSetting, 'how this phone shows the app'),
  'veckomeny_view_mode': (_Scope.phoneSetting, 'how this phone shows the app'),
  'veckomeny_view_mode_v2': (
    _Scope.phoneSetting,
    'how this phone shows the app',
  ),
  'butlery_sort_criteria': (
    _Scope.phoneSetting,
    'how this phone shows the app',
  ),
  'butlery_sort_ascending': (
    _Scope.phoneSetting,
    'how this phone shows the app',
  ),
  'butlery_default_portions': (
    _Scope.phoneSetting,
    'how this phone shows the app',
  ),
  'butlery_cooking_font_scale': (
    _Scope.phoneSetting,
    'how this phone shows the app',
  ),
  'butlery_hint_cooking_step_seen_v2': (
    _Scope.phoneSetting,
    'a hint or prompt this phone has shown',
  ),
  'butlery_hint_recipe_swipe_seen': (
    _Scope.phoneSetting,
    'a hint or prompt this phone has shown',
  ),
  'butlery_hint_shopping_claim_seen': (
    _Scope.phoneSetting,
    'a hint or prompt this phone has shown',
  ),
  'feedback_fab_hint_shown': (
    _Scope.phoneSetting,
    'a hint or prompt this phone has shown',
  ),
  'exact_alarm_offer_shown': (
    _Scope.phoneSetting,
    'a hint or prompt this phone has shown',
  ),
  'whats_new_last_seen_version_v1': (
    _Scope.phoneSetting,
    'a hint or prompt this phone has shown',
  ),
  'in_app_review_first_seen_at_v1': (
    _Scope.phoneSetting,
    'a hint or prompt this phone has shown',
  ),
  'in_app_review_happy_cook_count_v1': (
    _Scope.phoneSetting,
    'a hint or prompt this phone has shown',
  ),
  'in_app_review_last_prompt_at_v1': (
    _Scope.phoneSetting,
    'a hint or prompt this phone has shown',
  ),
  'last_in_app_review_prompt_at': (
    _Scope.phoneSetting,
    'a hint or prompt this phone has shown',
  ),
  'session_count': (_Scope.phoneSetting, 'about the install, not the person'),
  'butlery_pwa_session_count': (
    _Scope.phoneSetting,
    'about the install, not the person',
  ),
  'butlery_pwa_install_dismissed': (
    _Scope.phoneSetting,
    'about the install, not the person',
  ),
  'acquisition_referrer_read_v1': (
    _Scope.phoneSetting,
    'about the install, not the person',
  ),
  'analytics_pii_salt_v1': (
    _Scope.phoneSetting,
    'about the install, not the person',
  ),
  'butlery_fallback_device_id': (
    _Scope.phoneSetting,
    'about the install, not the person',
  ),
  'tag_config_cache': (
    _Scope.phoneSetting,
    'about the install, not the person',
  ),
  'tag_config_version': (
    _Scope.phoneSetting,
    'about the install, not the person',
  ),
  'offline_purge_owed': (
    _Scope.phoneSetting,
    'work the phone still owes; must outlive sign-out',
  ),
  'butlery_wipe_firestore_cache': (
    _Scope.phoneSetting,
    'work the phone still owes; must outlive sign-out',
  ),
  'push_token_owner_v1': (
    _Scope.phoneSetting,
    'work the phone still owes; must outlive sign-out',
  ),
  'pending_retention_notice': (
    _Scope.phoneSetting,
    'Art. 12(4) notice shown after the account is gone',
  ),
  'fcm_token': (
    _Scope.phoneSetting,
    'old plain-text push token, removed on first read',
  ),
  'fcm_token_timestamp': (
    _Scope.phoneSetting,
    'old plain-text push token, removed on first read',
  ),
  'fcm_token_sp_migration_done': (
    _Scope.phoneSetting,
    'old plain-text push token, removed on first read',
  ),
};

final _declaration = RegExp(
  r"(?:const|final)\s+(?:String\s+)?\w*(?:key|prefix)\w*\s*=\s*'([^']*)'",
  caseSensitive: false,
);
final _access = RegExp(
  r'\.(?:get|set)(?:String|StringList|Bool|Int|Double)\??\(\s*'
  r"(?:'([^']*)'|([A-Za-z_]\w*)\s*[,)])",
);
final _removal = RegExp(r"\.remove\(\s*'([^']*)'");
final _keyFunction = RegExp(
  r"\w*(?:key|prefix)\w*\([^)]*\)\s*=>\s*'([^']*)'",
  caseSensitive: false,
);

/// What a literal names: the part before its first interpolation.
String _stem(String literal) => literal.split(r'$').first;

Set<String> _keysIn(String path, String source) {
  final code = source
      .split('\n')
      .where((line) => !line.trimLeft().startsWith('//'))
      .join('\n');
  final found = <String>[
    for (final m in _declaration.allMatches(code)) m[1]!,
    for (final m in _removal.allMatches(code)) m[1]!,
    for (final m in _keyFunction.allMatches(code)) m[1]!,
  ];
  for (final m in _access.allMatches(code)) {
    if (m[1] != null) {
      found.add(m[1]!);
    } else {
      // A key held in a constant whose name does not say it is one.
      final declared = RegExp(
        "\\b${m[2]}\\s*=\\s*'([^']*)'",
      ).firstMatch(code);
      if (declared != null) found.add(declared[1]!);
    }
  }
  if (path.endsWith('account_pref_keys.dart')) {
    found.addAll(
      RegExp(
        r"const String \w+\s*=\s*'([^']*)'",
      ).allMatches(code).map((m) => m[1]!),
    );
  }
  return found.map(_stem).where((key) => key.isNotEmpty).toSet();
}

Map<String, Set<String>> _scan() {
  final keys = <String, Set<String>>{};
  for (final file in Directory('lib').listSync(recursive: true)) {
    if (file is! File || !file.path.endsWith('.dart')) continue;
    final source = file.readAsStringSync();
    // PersistenceService writes preferences for the callers that hand it a key.
    if (!source.contains('SharedPreferences') &&
        !source.contains('PersistenceService')) {
      continue;
    }
    for (final key in _keysIn(file.path, source)) {
      keys.putIfAbsent(key, () => {}).add(file.path);
    }
  }
  return keys;
}

void main() {
  final found = _scan();

  test('every preference key in lib/ is classified', () {
    final unclassified = {
      for (final entry in found.entries)
        if (!_classified.containsKey(entry.key)) entry.key: entry.value,
    };

    expect(
      unclassified,
      isEmpty,
      reason:
          'New key. If it says anything about a person, store it under their '
          'uid (AccountPrefKeys) or clear it at sign-out '
          '(LocalUserDataRegistry), then classify it in this file.',
    );
  });

  test('no classification outlives its key', () {
    expect(_classified.keys.where((key) => !found.containsKey(key)), isEmpty);
  });
}
