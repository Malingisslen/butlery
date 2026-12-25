/// Centralized Firestore collection path constants.
///
/// All collection and subcollection names used across the app.
/// Prevents typos and enables global collection renaming.
abstract final class FirestoreCollections {
  // ── Top-level collections ──

  static const String users = 'users';
  static const String recipes = 'recipes';
  static const String menus = 'menus';
  static const String publicProfiles = 'public_profiles';
  static const String sharedContent = 'shared_content';
  static const String blocks = 'blocks';
  static const String socialRequests = 'social_requests';
  static const String conversations = 'conversations';
  static const String messages = 'messages';

  /// Subcollection of `messages/{messageId}` — one row per voter, doc id ==
  /// voter uid (BUT-1832). Named here rather than inline in the two modules
  /// that speak it, because the writer, the reader and the Art. 17 sweep must
  /// agree on the spelling and a typo in any of them is a query that matches
  /// nothing and throws nothing.
  static const String pollVotes = 'poll_votes';

  static const String ingredients = 'ingredients';
  static const String ingredientSuggestions = 'ingredient_suggestions';
  static const String auditLogs = 'audit_logs';
  static const String deletionAuditLogs = 'deletion_audit_logs';
  static const String feedback = 'feedback';
  static const String ingredientChangeRequests = 'ingredient_change_requests';
  static const String presence = 'presence';
  static const String realtimeResources = 'realtime_resources';

  /// Subcollection of `realtime_resources/{menuId}`: one ballot document per
  /// person, doc id == uid (BUT-2118). The Art. 17 sweep queries it as a
  /// collection group under the same name (`Collections.liveMenuVotes`).
  static const String liveMenuVotes = 'votes';
  static const String recipeComments = 'recipe_comments';
  static const String recipeRatings = 'recipe_ratings';
  static const String recipeSocialStats = 'recipe_social_stats';
  // Pooled ratings "Butlery-betyget": server-authoritative aggregate keyed by
  // poolKey (count + average across every user who rated the same dish).
  // Read-only for signed-in users; written only by the Stage-B aggregator CF.
  static const String canonicalRecipeStats = 'canonical_recipe_stats';
  // Family-rating feature (household-scoped, shared across household members).
  static const String households = 'households';
  // `households/{hid}/weeks/{YYYY-Www}`: the household's shared week.
  static const String householdWeeks = 'weeks';
  // Hushållet del 4: `households/{hid}/lists/main/household_list_items/{id}`
  // and `households/{hid}/household_pantry/{id}`. The server spellings are
  // `Collections.householdLists`, `.householdListItems` and `.householdPantry`.
  static const String householdLists = 'lists';
  static const String householdMainList = 'main';
  static const String householdListItems = 'household_list_items';
  static const String householdPantry = 'household_pantry';
  // `households/{hid}/household_meal_boxes/{boxId}`, the household's fridge
  // and freezer. The server spelling is `Collections.householdMealBoxes`.
  static const String householdMealBoxes = 'household_meal_boxes';
  // `households/{hid}/dish_wishes/{recipeOwnerId}_{recipeId}`, the dishes
  // members wish for the household's next week. The server spelling is
  // `Collections.householdDishWishes`.
  static const String householdDishWishes = 'dish_wishes';
  // `households/{hid}/household_away/{uid}`, a member's own trip. The server
  // spelling is `Collections.householdAway`.
  static const String householdAway = 'household_away';
  static const String dinerProfiles = 'diner_profiles';

  /// One household member's own allergen list, shared with their household by
  /// explicit consent (BUT-1693). Household-scoped read, owner-only write.
  static const String householdAllergenShares = 'household_allergen_shares';
  static const String familyRatings = 'family_ratings';
  static const String userNotifications = 'user_notifications';

  /// The `users/{uid}/notifications` SUBCOLLECTION (BUT-1957) — not
  /// [userNotifications], which is the top-level collection one word away.
  /// Written only by the Admin SDK (win-back job, activity digest); read by the
  /// GDPR export and erased by the account-deletion cascade.
  static const String userDeliveredNotifications = 'notifications';

  /// The moderation strike record, keyed on the REPORTED user's uid. The
  /// reports themselves live in its `report_history` subcollection, which no
  /// client may read (BUT-2046).
  static const String userModeration = 'user_moderation';

  static const String userNotificationPreferences =
      'user_notification_preferences';
  static const String userFcmTokens = 'user_fcm_tokens';
  static const String unifiedShoppingLists = 'unified_shopping_lists';
  static const String unifiedSharedShoppingLists =
      'unified_shared_shopping_lists';
  static const String siteConfigs = 'site_configs';
  static const String tagConfigs = 'tag_configs';
  static const String parsingCorrections = 'parsing_corrections';
  // Admin-dashboard read surfaces. Written server-side by scheduled functions;
  // read by the admin app (rules-gated to isAdmin). See firestore.rules.
  static const String analytics = 'analytics';
  // Nameless corrections of what a food is (BUT-2483), counted server-side.
  static const String foodCorrections =
      '$analytics/ingredients/food_corrections';
  static const String metrics = 'metrics';
  static const String systemEvents = 'system_events';
  static const String signupAllowlist = 'signup_allowlist';
  static const String deepLinks = 'deep_links';
  static const String connectivityTest = 'connectivity_test';
  static const String butleryArchive = 'butlery_archive';
  static const String reports = 'reports';
  // BUT-1842: server-written text copy of reported content; admin read only.
  static const String reportEvidence = 'report_evidence';
  static const String notificationHistory = 'notification_history';
  static const String notificationBatches = 'notification_batches';
  static const String notificationDelivery = 'notification_delivery';
  static const String notificationEngagement = 'notification_engagement';
  static const String ingredientSubstitutions = 'ingredient_substitutions';
  static const String cookSnaps = 'cook_snaps';
  // BUT-838: per-user cook-event log. Events live in an `events`
  // subcollection under recipe_cook_events/{userId} (a virtual doc that is
  // never written — Firestore paths must alternate collection/document).
  static const String recipeCookEvents = 'recipe_cook_events';
  static const String recipeCookEventEntries = 'events';
  static const String activityEvents = 'activity_events';
  static const String weeklyMenuPlans = 'weekly_menu_plans';
  static const String groupWeeklyMenuPlans = 'group_weekly_menu_plans';
  static const String menuLexicon = 'menu_lexicon';

  static const String categoryOverrides = 'category_overrides';

  // ── User subcollections (under users/{userId}/) ──

  static const String userRecipes = 'recipes';

  /// DEAD PATH — kept only so a future reader recognises the name.
  ///
  /// Nothing writes `users/{uid}/shopping_lists`: the client routes every
  /// personal list through `FirebaseShoppingRepository`, whose `collectionName`
  /// is [unifiedShoppingLists], and `firestore.rules` grants no match for this
  /// name at all. Two constants for one concept is what broke the GDPR export
  /// and the erasure cascade (BUT-1697) — do not reintroduce it as a live path.
  ///
  /// BUT-1724 cleared the two broken readers this comment used to list:
  /// `getRecentShoppingCollaborators()` (which queried a ROOT `shopping_lists`
  /// and was denied on every call) is deleted, and the `shopped` probe in
  /// `functions/src/analytics/compute-feature-retention.ts` now reads
  /// [unifiedShoppingLists]. No client code reads this name any more.
  ///
  /// Two Admin-SDK readers sweep it DELIBERATELY and correctly no-op:
  /// `functions/src/account/account-deletion-cascade.ts` (a legacy safety net
  /// for accounts predating the rename) and `functions/src/admin/
  /// reset-user-data.ts`. Both hard-code the string, so a grep for this
  /// constant does not find them. The one remaining Dart reference is a test
  /// asserting the GDPR export does NOT read this path.
  static const String userShoppingLists = 'shopping_lists';
  static const String userFriends = 'friends';
  static const String userFriendCategories = 'friend_categories';
  static const String userPersonalTags = 'personal_tags';
  static const String userPersonalTagGroups = 'personal_tag_groups';
  static const String userSettings = 'settings';

  /// The document in [userSettings] with the "free from" corrections of others
  /// the user has confirmed (BUT-2607).
  static const String allergenConfirmationsDoc = 'allergen_confirmations';
  static const String userConsent = 'consent';
  static const String userRateLimits = 'rate_limits';
  // BUT-1992: the export repository reads these through the constants so the
  // export⊇deletion drift guard resolves them. Their WRITERS still hold their
  // own literals (`onboarding_progress_service.dart`,
  // `firebase_acquisition_repository.dart`), which the guard resolves too.
  static const String userOnboarding = 'onboarding';
  static const String userAcquisition = 'acquisition';
  // P5-U26b: a user's own versions that another person's save overwrote,
  // kept 30 days behind "Återställ". Owner-only.
  static const String overwrittenVersions = 'overwritten_versions';
  // BUT-907: users/{uid}/trash, the user's deleted own recipes, kept 30 days
  // behind "Återställ" before the TTL policy on `expireAt` removes them.
  static const String userTrash = 'trash';
  // Steg 10E: users/{uid}/public_recipes, the profile copy of each recipe the
  // owner chose to show. Written only by the `syncPublicRecipe` function.
  static const String userPublicRecipes = 'public_recipes';

  // BUT-2525: users/{uid}/public_recipe_stats/saves, how many people have saved
  // each recipe on the profile. Written by the server only.
  static const String userPublicRecipeStats = 'public_recipe_stats';

  // BUT-2651: users/{uid}/member_recipes, what the people a recipe is shared
  // with read of it. Server-written; `Collections.memberRecipes` in functions.
  static const String userMemberRecipes = 'member_recipes';
  // users/{uid}/invited_recipes/{ownerId}_{recipeId}: the copy of a recipe
  // someone else invited this user to. The server keeps it in step; only its
  // `mine` map is the user's to write.
  static const String invitedRecipes = 'invited_recipes';
  // Who holds a copy of a recipe, readable by its owner only.
  static const String recipeInviteMembers = 'recipe_invite_members';
  // P5-U27b: a change to someone else's shared recipe, kept 7 days as a
  // suggestion the owner accepts or dismisses.
  // Top-level: the suggester and the owner both read it.
  static const String recipeSuggestions = 'recipe_suggestions';
  static const String userSharedMenus = 'user_shared_menus';
  static const String userSharedShoppingLists = 'user_shared_shopping_lists';
  static const String categoryPreferences = 'category_preferences';
  static const String listCategoryOrders = 'list_category_orders';
  static const String pantry = 'pantry';
  // BUT-2486 part 5: cooked food kept as boxes in the fridge or freezer.
  static const String mealBoxes = 'meal_boxes';
  // users/{uid}/recipe_source_texts/{recipeId}: the page text a link import
  // read, readable by the owner only (källtext, Malin 2026-12-09).
  static const String recipeSourceTexts = 'recipe_source_texts';
  // BUT-781: per-(reporter, contentOwner) brigade-rate-limit sentinel
  // doc id is the contentOwnerId; field is `lastReportAt: serverTimestamp()`.
  static const String userReportThrottle = 'report_throttle';
  // Pooled ratings ("Butlery-betyget"): one frozen pool event per pool the user
  // has voted in (doc-id = poolKey). Server-only writes (CF mirror, Admin SDK);
  // owner-read for GDPR export. Pseudonymous, not anonymous.
  static const String canonicalRatingEvents = 'canonical_rating_events';

  // ── Shared content subcollections ──

  static const String members = 'members';
  static const String collaborators = 'collaborators';
  static const String receivedMenus = 'received_menus';
  static const String receivedLists = 'received_lists';
  static const String counters = 'counters';
  static const String engagements = 'engagements';

  // ── Other subcollections ──

  static const String items = 'items';

  /// BUT-1838: the shared group a group chat hangs off. Named `chat_groups`
  /// because `friend_categories` and `group_invitations` already claim the word
  /// "group" for an unrelated feature (recipe sharing).
  static const String chatGroups = 'chat_groups';
  static const String activeUsers = 'activeUsers';
  static const String recipePresence = 'recipePresence';
  // BUT-238: collaborative shopping presence (per-list, 30s TTL).
  static const String shoppingPresence = 'shoppingPresence';
  static const String likes = 'likes';
  static const String ratings = 'ratings';
  static const String comments = 'comments';
  static const String activities = 'activities';
  static const String deletions = 'deletions';

  // ── Firebase system collections ──

  static const String firebaseInfo = '.info';
}
