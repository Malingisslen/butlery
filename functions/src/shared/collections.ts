/**
 * Firestore collection name constants.
 * Single source of truth — use these instead of string literals.
 */

export const Collections = {
  users: "users",
  publicProfiles: "public_profiles",
  recipes: "recipes",
  // Steg 10E: `users/{uid}/public_recipes`, the profile copy written by
  // `syncPublicRecipe`. The Dart reader is `FirestoreCollections.userPublicRecipes`.
  publicRecipes: "public_recipes",
  // BUT-2651: `users/{uid}/member_recipes`, what the people a recipe is shared
  // with read of it. The Dart reader is `FirestoreCollections.userMemberRecipes`.
  memberRecipes: "member_recipes",
  // BUT-2525: `users/{uid}/public_recipe_stats/saves`, how many people have
  // saved each recipe on the owner's profile. Server-written, owner-read.
  publicRecipeStats: "public_recipe_stats",
  // BUT-2525: the social feed. The app writes `cooked` and `shared` rows, the
  // server the `published` ones.
  activityEvents: "activity_events",
  // `users/{uid}/invited_recipes/{ownerId}_{recipeId}`: the reading copy an
  // invited person holds. Server-written, except the holder's own `mine`.
  invitedRecipes: "invited_recipes",
  // `{ownerId}_{recipeId}`: who holds such a copy. Server-written.
  recipeInviteMembers: "recipe_invite_members",
  // BUT-681: the open link to a recipe. Both `recipe_links/{code}`, which no
  // client reads, and `users/{uid}/recipe_links/{recipeId}`, the owner's own
  // row. Written by `recipes/recipe-link-store.ts` only.
  recipeLinks: "recipe_links",
  // A change suggested to someone else's recipe, kept 7 days. The Dart writer
  // is `FirestoreCollections.recipeSuggestions`.
  recipeSuggestions: "recipe_suggestions",
  ingredients: "ingredients",
  // Every share the app makes (recipe, menu, shopping list), told apart by
  // `contentType`.
  sharedContent: "shared_content",
  realtimeMenus: "realtime_menus",
  realtimeResources: "realtime_resources",
  messages: "messages",
  conversations: "conversations",
  // BUT-1832: one row per voter under `messages/{messageId}`, doc id == voter
  // uid. Votes moved off the message document because only a message's SENDER
  // may update it, which denied the vote to everyone but the poll's author. The
  // cascade sweeps this as a COLLECTION GROUP keyed on `voterId` (BUT-1835), so
  // the Dart writer (`FirestoreCollections.pollVotes`) and this constant must
  // stay the same string — a mismatch is a query that matches nothing and
  // throws nothing.
  pollVotes: "poll_votes",
  // BUT-2118: one ballot document per person under
  // `realtime_resources/{menuId}`, doc id == voter uid, with a `userId` field.
  // The id is shared with the legacy `realtime_menus/{id}/votes`. The Dart writer
  // (`FirestoreCollections.liveMenuVotes`) must use the same string.
  liveMenuVotes: "votes",
  // BUT-1838: the shared group object a group chat now hangs off. Named
  // `chat_groups`, not `groups`, because this repo already calls three unrelated
  // things a "group": `friend_categories` (a user's own list of friends, used for
  // recipe sharing), `group_invitations` below (invitations into THOSE), and the
  // old `isGroup: true` conversation this replaces. A bare `groups` would make
  // every future grep ambiguous.
  chatGroups: "chat_groups",
  // BUT-1979: a group's weekly menu plans, doc id `{groupId}_{ISO week}`. Swept
  // whole by the group-collapse path in `remove-chat-group-member.ts`, and
  // scrubbed per-user by the account cascade. The Dart
  // writer is `FirestoreCollections.groupWeeklyMenuPlans`; the two must stay the
  // same string, since a mismatch is a query that matches nothing and throws
  // nothing.
  groupWeeklyMenuPlans: "group_weekly_menu_plans",
  // A user's own list of friends, at `users/{ownerId}/friend_categories/{id}`.
  // Read server-side only by BUT-1856's `ensureCategoryChat`, which resolves the
  // roster of a meal-vote chat from it. The document id is a client-chosen UUID
  // with no uniqueness across accounts, so anything keyed on it must carry the
  // owner too.
  friendCategories: "friend_categories",
  // BUT-2267: the shared household and its members' allergen shares. The Dart
  // spellings are `FirestoreCollections.households` and
  // `FirestoreCollections.householdAllergenShares`.
  households: "households",
  householdAllergenShares: "household_allergen_shares",
  dinerProfiles: "diner_profiles",
  // Hushållet del 1: a household's shared weekly menu, at
  // `households/{hid}/weeks/{YYYY-Www}`.
  householdWeeks: "weeks",
  // Hushållet del 4: the household's one shopping list,
  // `households/{hid}/lists/main`, its rows in `household_list_items` below
  // it, and the household's pantry, `households/{hid}/household_pantry`. The
  // Dart spellings are `FirestoreCollections.householdLists`,
  // `.householdListItems` and `.householdPantry`. The item and pantry names
  // are used nowhere else, for the collection-group queries on them.
  householdLists: "lists",
  householdListItems: "household_list_items",
  householdPantry: "household_pantry",
  // The household's fridge and freezer boxes,
  // `households/{hid}/household_meal_boxes/{boxId}`. The Dart spelling is
  // `FirestoreCollections.householdMealBoxes`.
  householdMealBoxes: "household_meal_boxes",
  // Hushållet del 6: dishes members wish for the household's next week,
  // `households/{hid}/dish_wishes/{recipeOwnerId}_{recipeId}`. The Dart
  // spelling is `FirestoreCollections.householdDishWishes`.
  householdDishWishes: "dish_wishes",
  // Hushållet del 5b: a member's own trip,
  // `households/{hid}/household_away/{uid}`. The Dart spelling is
  // `FirestoreCollections.householdAway`. The name is used nowhere else, for
  // the collection-group query on it.
  householdAway: "household_away",
  // Hushållet del 3a: server-only read grants for recipes in a household's
  // week, at `recipe_household_access/{ownerId}/household_recipe_grants/{recipeId}`.
  recipeHouseholdAccess: "recipe_household_access",
  householdRecipeGrants: "household_recipe_grants",
  // Hushållet del 3b: server-only, per owner who shares their recipes with
  // their households: `recipe_household_share/{ownerId}` (who reads, which
  // recipes changed) and `recipe_household_index/{ownerId}` (the rows the
  // household's adults read for suggestions).
  recipeHouseholdShare: "recipe_household_share",
  recipeHouseholdIndex: "recipe_household_index",
  recipeComments: "recipe_comments",
  unifiedShoppingLists: "unified_shopping_lists",
  unifiedSharedShoppingLists: "unified_shared_shopping_lists",
  groupInvitations: "group_invitations",
  // BUT-772: collection renamed friend_requests → social_requests in BUT-761
  // (clients + rules already migrated). The const name follows the same path
  // so that a stale `Collections.friendRequests` lookup is a compile error,
  // not a silent zero-results read.
  socialRequests: "social_requests",
  notifications: "notifications",
  feedback: "feedback",
  // BUT-1917: user block relationships, doc id `{blockerId}_{blockedId}`.
  // The CLIENT is its only creator (`FirebaseBlockRepository`), but not its
  // only writer — `deleteBlocks` erases rows here through the Admin SDK. This
  // constant was added because account deletion never reached the collection. The Dart writer is `FirestoreCollections.blocks` and the
  // two must stay the same string — a mismatch is a query that matches nothing
  // and throws nothing.
  blocks: "blocks",
  // BUT-1917: the server-written mirror of who has blocked a given user, at
  // `users/{uid}/block_mirror/current`. Every writer is the Admin SDK — the
  // `syncBlockMirror` trigger and the account cascade;
  // `firestore.rules` denies every client write, because `blocks` itself is
  // client-written and a forgeable mirror would let the blocked party empty
  // their own. Under `users/{uid}` so the account cascade's probe and its
  // subcollection sweep reach it without a bespoke step.
  blockMirror: "block_mirror",
  // The single document id inside that subcollection. One document rather than
  // one per blocker: rules read it with a single `get()`, and the whole point
  // is turning N lookups into one.
  blockMirrorDoc: "current",
  // BUT-2046 follow-up: one document per erasure held under GDPR Art. 17(3)(e).
  // The SOLE spelling among this collection's callers — two on an erasure path
  // is drift this repo has already paid for. (`admin/reset-collection-lists.ts`
  // carries a literal like every other entry in that register, which is a list
  // of names rather than a caller.)
  erasureHolds: "erasure_holds",
  // BUT-2169: one document per account erasure while its cascade runs, keyed on
  // the uid being erased. `holdSharesOnBlock` declines to release a share while
  // one names either person. Removed by a TTL on `expireAt`. Admin SDK only; no
  // rules block, so clients are denied by the catch-all.
  erasuresInProgress: "erasures_in_progress",
  // BUT-950: one document per account waiting out its deletion grace period,
  // keyed on the uid. Deleted by the erasure itself or by a cancel. Admin SDK
  // only; no rules block, so clients are denied by the catch-all.
  accountDeletionRequests: "account_deletion_requests",
  // One document per group id that `handOverGroup` has moved, holding only
  // `movedAt`. The owner create rule on `friend_categories` refuses that id, so
  // an older app's `set()` cannot recreate the group under the account it left.
  // Admin SDK only; no rules block, so clients are denied by the catch-all.
  groupMoves: "group_moves",
  // BUT-920: one document per guest (anonymous) uid counting its AI imports.
  // Admin SDK only; firestore.rules denies every client read and write.
  guestQuotas: "guest_quotas",
  // BUT-2463: the short links `createShortUrl` stores, keyed on the short code
  // and carrying the creator's uid in `createdBy` and in `longUrl`.
  deepLinks: "deep_links",
  // Admin proposals to change an ingredient row. The Dart writer is
  // `FirestoreCollections.ingredientChangeRequests`.
  ingredientChangeRequests: "ingredient_change_requests",
  // The one-run-at-a-time lock of `createIngredientChangePr`, one document
  // (`singleton`) holding a run id and an expiry. Admin SDK only.
  ingredientChangeLocks: "ingredient_change_locks",
  // One record per `createIngredientChangePr` run: hashed admin uid, PR
  // number and counts. Admin SDK only.
  ingredientChangeRuns: "ingredient_change_runs",
  // Admin-only reference documents; `naring_lv` holds Livsmedelsverket's
  // portion weights, written by the seed workflow only.
  adminData: "admin_data",
} as const;

/** The id of a household's shopping list. */
export const HOUSEHOLD_MAIN_LIST = "main";

/**
 * Every collection directly under `households/{hid}`, which a household's
 * deletion takes with it. `lists` holds `household_list_items` one level
 * further down; a recursive delete of `lists` reaches them.
 */
export const HOUSEHOLD_SUBCOLLECTIONS = [
  Collections.householdWeeks,
  Collections.householdLists,
  Collections.householdPantry,
  Collections.householdMealBoxes,
  Collections.householdDishWishes,
  Collections.householdAway,
] as const;
