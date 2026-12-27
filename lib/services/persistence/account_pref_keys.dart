/// SharedPreferences values that belong to one account, not to the phone.
///
/// Each is stored under `<base>_<uid>`, so the next account on the same phone
/// reads nothing of the previous one's, whatever order the auth change, the
/// views and the clearing run in. The bare base name is what the app wrote
/// before the uid was added: never read.
class AccountPrefKeys {
  const AccountPrefKeys._();

  static const String searchHistory = 'butlery_search_history';
  static const String recipeTimeFilters = 'butlery_recipe_time_filters';
  static const String recipeMealTypeFilters = 'butlery_recipe_mealtype_filters';
  static const String recipeRatingFilters = 'butlery_recipe_rating_filters';
  static const String recipeAllergenFilters = 'butlery_recipe_allergen_filters';
  static const String recipeDietaryFilters = 'butlery_recipe_dietary_filters';
  static const String recipePersonalTagFilters =
      'butlery_recipe_personaltag_filters';
  static const String recipeExcludedPersonalTagFilters =
      'butlery_recipe_excluded_personaltag_filters';
  static const String recipeFavoritesOnly = 'butlery_recipe_favorites_only';
  static const String recipeListScrollOffset =
      'butlery_recipe_list_scroll_offset';
  static const String menuShoppingOptions = 'menu_shopping_last_options';
  static const String menuTwoWeekPair = 'menu_two_week_pair';
  static const String onboardingBannerDismissed =
      'butlery_onboarding_banner_dismissed';
  static const String onboardingWelcomeDismissed =
      'butlery_onboarding_welcome_dismissed';
  static const String sessionsRevokedSeen = 'sessions_revoked_seen_ms_v1';
  static const String sessionsRevokedCheckedSignIn =
      'sessions_revoked_checked_signin_ms_v1';
  static const String aiReadingNo = 'ai_reading_no_v1';

  /// What the person filtered on says something about their health, so it goes
  /// on every sign-out, the automatic one included (BUT-2494).
  static const List<String> clearedOnEverySignOut = [
    recipeAllergenFilters,
    recipeDietaryFilters,
  ];

  /// [sessionsRevokedSeen] stays: without it the same notice would come back
  /// at the next sign-in, also on the phone where the button was pressed.
  /// [aiReadingNo] stays for the same reason: a no would be asked about again.
  static const List<String> clearedOnExplicitSignOut = [
    ...clearedOnEverySignOut,
    searchHistory,
    recipeTimeFilters,
    recipeMealTypeFilters,
    recipeRatingFilters,
    recipePersonalTagFilters,
    recipeExcludedPersonalTagFilters,
    recipeFavoritesOnly,
    recipeListScrollOffset,
    menuShoppingOptions,
    menuTwoWeekPair,
    onboardingBannerDismissed,
    onboardingWelcomeDismissed,
    sessionsRevokedCheckedSignIn,
  ];

  /// Null when nobody is signed in: then nothing is read or written.
  static String? forAccount(String base, String? userId) =>
      userId == null || userId.isEmpty ? null : '${base}_$userId';

  /// The keys in [stored] that hold any of [bases], for whichever account.
  static Iterable<String> matching(Set<String> stored, List<String> bases) =>
      stored.where(
        (key) => bases.any((base) => key == base || key.startsWith('${base}_')),
      );
}
