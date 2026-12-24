import 'package:clock/clock.dart';
import 'package:butlery/core/base/base_service.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/repositories/interfaces/cook_event_repository.dart';

/// Service coordinating the "mark recipe as cooked" action.
///
/// Owns two responsibilities the model layer cannot:
/// 1. Atomic Firestore write via [CookEventRepository.logCookEvent] — one
///    WriteBatch carrying both the append-only cook-event document and the
///    recipe's `FieldValue.increment(1)` counter bump (BUT-838), no
///    read-modify-write race and no event/counter drift.
/// 2. Per-session idempotency — rapid double-taps on the same recipe within
///    the same calendar day count once. Guard is process-local; a fresh app
///    launch on the next day naturally counts again.
/// 3. Ångra: [undoCooked] takes one cook record back and reopens its day.
class RecipeCookingService extends BaseService {
  final CookEventRepository _cookEventRepository;

  /// `recipeId|YYYY-MM-DD` → the event id that day's cook wrote. Presence =
  /// already counted today; the id lets [undoCooked] reopen only its own day.
  final Map<_CookEventKey, String> _cookedThisSession = {};

  RecipeCookingService({required CookEventRepository cookEventRepository})
    : _cookEventRepository = cookEventRepository;

  @override
  String get serviceName => 'RecipeCookingService';

  /// Atomically log a cook event + increment cook count / lastCookedAt.
  /// Returns the undo token if the write happened; null when rejected by the
  /// session guard (already cooked today) or an underlying write failure.
  ///
  /// [attendeeMemberIds] records who was eating (the "who's eating today" pick);
  /// defaults to empty, leaving the historical no-attendance behavior intact.
  /// [previousLastCookedAt] is the recipe's time as the caller showed it
  /// before the cook; the token carries it so Ångra can put it back.
  /// [invitedCopyId] is set for a recipe the user is invited to, whose count is
  /// kept on their copy of it (BUT-2660); the token carries that too.
  /// [ownsRecipe] as in [CookEventRepository.logCookEvent].
  Future<CookUndoToken?> markAsCooked(
    String recipeId, {
    List<String> attendeeMemberIds = const [],
    DateTime? previousLastCookedAt,
    String? invitedCopyId,
    bool ownsRecipe = true,
  }) async {
    if (recipeId.isEmpty) return null;

    final now = clock.now();
    final key = _CookEventKey(recipeId, now);

    // Session guard: rapid double-tap protection. Day-bucketed so the
    // counter can legitimately move again after midnight.
    if (_cookedThisSession.containsKey(key)) {
      AppLogger.info(
        'markAsCooked debounced: $recipeId already counted for ${key.day}',
      );
      return null;
    }

    final receipt = await _cookEventRepository.logCookEvent(
      recipeId,
      now,
      attendeeMemberIds: attendeeMemberIds,
      invitedCopyId: invitedCopyId,
      ownsRecipe: ownsRecipe,
    );
    if (receipt == null) return null;
    _cookedThisSession[key] = receipt.eventId;
    return CookUndoToken(
      eventId: receipt.eventId,
      recipeId: receipt.recipeId,
      cookedAt: receipt.cookedAt,
      previousLastCookedAt: previousLastCookedAt,
      invitedCopyId: invitedCopyId,
    );
  }

  /// Takes back the cook record [token] names (Ångra). When the record is
  /// gone, the day guard [markAsCooked] set for it is lifted so the recipe
  /// can be marked again; a guard a different event set stays.
  Future<CookUndoOutcome> undoCooked(CookUndoToken token) async {
    final outcome = await _cookEventRepository.undoCookEvent(
      token.eventId,
      token.recipeId,
      previousLastCookedAt: token.previousLastCookedAt,
      invitedCopyId: token.invitedCopyId,
    );
    if (outcome.isUndone) {
      final key = _CookEventKey(token.recipeId, token.cookedAt);
      if (_cookedThisSession[key] == token.eventId) {
        _cookedThisSession.remove(key);
      }
    }
    return outcome;
  }

  /// Attaches the after-cook details to the event [markAsCooked] just wrote.
  /// Returns false when nothing was logged this session or the write failed.
  /// [ownRecipeId] as in [CookEventRepository.updateCookEventDetails].
  Future<bool> saveCookDetails({
    int? rating,
    String? note,
    String? snapId,
    String? ownRecipeId,
  }) {
    final id = _cookEventRepository.lastLoggedEventId;
    if (id == null) return Future.value(false);
    return _cookEventRepository.updateCookEventDetails(
      id,
      rating: rating,
      note: note,
      snapId: snapId,
      ownRecipeId: ownRecipeId,
    );
  }

  /// Test-only: reset the in-memory dedup set.
  void resetSessionGuardForTesting() {
    _cookedThisSession.clear();
  }

  @override
  Future<void> onDispose() async {
    _cookedThisSession.clear();
  }
}

/// One cook record as [RecipeCookingService.markAsCooked] wrote it, with the
/// recipe's state before it, so Ångra can take exactly this cook back.
class CookUndoToken {
  final String eventId;
  final String recipeId;
  final DateTime cookedAt;
  final DateTime? previousLastCookedAt;

  /// The user's copy the cook was counted on, for a recipe they are invited to.
  final String? invitedCopyId;

  const CookUndoToken({
    required this.eventId,
    required this.recipeId,
    required this.cookedAt,
    this.previousLastCookedAt,
    this.invitedCopyId,
  });
}

/// Composite key for the session dedup set — recipe id plus calendar day.
class _CookEventKey {
  final String recipeId;
  final String day; // YYYY-MM-DD

  _CookEventKey(this.recipeId, DateTime at)
    : day =
          '${at.year.toString().padLeft(4, '0')}-'
          '${at.month.toString().padLeft(2, '0')}-'
          '${at.day.toString().padLeft(2, '0')}';

  @override
  bool operator ==(Object other) =>
      other is _CookEventKey && other.recipeId == recipeId && other.day == day;

  @override
  int get hashCode => Object.hash(recipeId, day);
}
