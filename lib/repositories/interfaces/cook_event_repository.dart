import 'package:butlery/models/cook_event.dart';
import 'package:butlery/repositories/interfaces/repository.dart';

/// What [CookEventRepository.logCookEvent] wrote, enough to take it back.
class CookEventReceipt {
  final String eventId;
  final String recipeId;
  final DateTime cookedAt;

  const CookEventReceipt({
    required this.eventId,
    required this.recipeId,
    required this.cookedAt,
  });
}

enum CookUndoOutcome {
  undone,

  /// The event was deleted before this call; nothing was written.
  alreadyGone,
  denied,
  failed;

  /// The cook record is gone either way, so the caller may show the undo.
  bool get isUndone => this == undone || this == alreadyGone;
}

/// Per-user cook-event log (BUT-838).
///
/// Replaces the in-memory distinct-recipe proxy for `cooksLast14Days`:
/// every confirmed "mark as cooked" appends an event document, so repeat
/// cooks of the SAME recipe within a window each count (the proxy
/// collapsed them to 1, making `lifecycle_stage == habitual` unreachable
/// for repeat cookers).
abstract class CookEventRepository extends Repository<CookEvent> {
  /// Atomically appends a cook event for the current user AND bumps the
  /// recipe's denormalized `core.cookCount` / `core.lastCookedAt` in the
  /// same WriteBatch — either both land or neither does, so the event log
  /// and the counter can never drift.
  ///
  /// Returns the written event's receipt on commit, null on auth-missing /
  /// write failure (`RecipeCookingService` builds its retry-safe session
  /// guard on that distinction, and the receipt is what [undoCookEvent] needs).
  ///
  /// [attendeeMemberIds] records who was eating (the "who's eating today" pick,
  /// roster member ids). Defaults to empty — when empty the stored doc keeps its
  /// original `{recipeId, cookedAt}` shape.
  ///
  /// [invitedCopyId] is set for a recipe the user is invited to (BUT-2660):
  /// the count is then the user's own on that copy, and the owner's recipe is
  /// not touched. The event names [recipeId] as for any recipe.
  ///
  /// [ownsRecipe] is false for a recipe another household member owns: only
  /// the event is written here, and the owner's count follows the household
  /// week's mark on the server.
  Future<CookEventReceipt?> logCookEvent(
    String recipeId,
    DateTime cookedAt, {
    List<String> attendeeMemberIds = const [],
    String? invitedCopyId,
    bool ownsRecipe = true,
  });

  /// Document id of the event the latest successful [logCookEvent] on this
  /// repository wrote, so the after-cook details can be attached to it.
  /// Cleared when [undoCookEvent] removes that event.
  String? get lastLoggedEventId;

  /// Takes back one cook (Ångra): deletes the signed-in user's event
  /// [eventId] and, in the same WriteBatch, lowers [recipeId]'s
  /// `core.cookCount` by one. `core.lastCookedAt` goes back to
  /// [previousLastCookedAt] (removed when null) only while the recipe still
  /// shows the undone event's `cookedAt`; a later cook keeps its time.
  ///
  /// An event that is already gone writes nothing and returns
  /// [CookUndoOutcome.alreadyGone], so a second tap cannot lower the count
  /// twice. An event of another recipe is refused ([CookUndoOutcome.denied]).
  ///
  /// [invitedCopyId] is the one [logCookEvent] was given. When that copy is
  /// gone the event goes alone.
  Future<CookUndoOutcome> undoCookEvent(
    String eventId,
    String recipeId, {
    DateTime? previousLastCookedAt,
    String? invitedCopyId,
  });

  /// Adds the after-cook details to the signed-in user's own event
  /// [eventId]. Only the fields passed are written; the rules refuse any
  /// other key. Returns false on a write failure or an out-of-range value.
  ///
  /// With [ownRecipeId], the user's own recipe the event belongs to, [rating]
  /// also becomes that recipe's `core.ownLatestStars` in the same write. A
  /// recipe that is gone does not cost the event its details.
  Future<bool> updateCookEventDetails(
    String eventId, {
    int? rating,
    String? note,
    String? snapId,
    String? ownRecipeId,
  });

  /// The signed-in user's newest cook events, newest first, one page.
  /// Pass the last row's `cookedAt` as [before] for the next page. Rides the
  /// automatic single-field index on `cookedAt`.
  Future<List<CookEvent>> fetchRecent({int limit = 30, DateTime? before});

  /// The attendee set of [userId]'s most recent cook event that recorded
  /// attendance — the "remember last time" default for the who's-eating picker.
  ///
  /// Attendance was added late and is written only when non-empty, so most
  /// historical events carry no attendee field and there is no server-side
  /// "has attendees" filter without a new index. This scans the newest
  /// [scanLimit] events and returns the first non-empty `attendeeMemberIds`;
  /// it returns an empty list when no recent event recorded attendance (the
  /// picker then falls back to everyone-selected). A convenience default, not
  /// a correctness-critical read.
  ///
  /// Owner-only — throws `PermissionDeniedException` when [userId] is not the
  /// authenticated user. Index-backed by the automatic single-field index on
  /// `cookedAt` (no composite).
  Future<List<String>> recentAttendeeMemberIds(
    String userId, {
    int scanLimit = 20,
  });

  /// Number of cook events for [userId] with `cookedAt >= since`
  /// (boundary inclusive). Owner-only — throws `PermissionDeniedException`
  /// when [userId] is not the authenticated user.
  ///
  /// Index-backed: a server-side `count()` aggregate over a single-field
  /// range on `cookedAt` — no documents are downloaded.
  Future<int> countSince(String userId, DateTime since);

  /// GDPR Article 15/20: export [userId]'s cook events as raw
  /// `{id, data}` maps for the user data export bundle.
  ///
  /// Owner-only — throws `PermissionDeniedException` when [userId] is not
  /// the authenticated user. A null [limit] fetches the whole event log.
  Future<List<Map<String, dynamic>>> exportCookEventsByUser(
    String userId, {
    int? limit,
  });
}
