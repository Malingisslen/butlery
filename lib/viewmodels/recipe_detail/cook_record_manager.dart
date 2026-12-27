import 'dart:async';

import 'package:clock/clock.dart';

import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/repositories/interfaces/cook_event_repository.dart';
import 'package:butlery/services/menu/week_review/week_review_service.dart';
import 'package:butlery/services/recipe/recipe_cooking_service.dart';
import 'package:butlery/services/social/activity_feed_service.dart';

/// The cook record behind Klart and its Ångra, for [RecipeDetailViewModel].
///
/// Both directions update the shown recipe without waiting for the recipe
/// stream, and both skip that when the stream's echo of the write landed
/// while it was awaited: applying on top of the echo would count the cook
/// (or its undo) twice.
class CookRecordManager {
  CookRecordManager(
    this._cookingService, {
    WeekReviewService? weekReview,
    ActivityFeedService? feed,
  }) : _weekReview = weekReview ?? ServiceLocator.tryGet<WeekReviewService>(),
       _feed = feed ?? ServiceLocator.tryGet<ActivityFeedService>();

  final RecipeCookingService _cookingService;

  /// BUT-2647: the friends' feed. Null where the service is not registered.
  final ActivityFeedService? _feed;
  _FeedRow? _feedRow;

  /// Hushållet del 8, card P4: marks the dish cooked in the household's
  /// week. Null where the service is not registered.
  final WeekReviewService? _weekReview;
  Future<WeekCookedMarkRef?>? _mark;
  Future<bool> _markChange = Future.value(false);

  /// Completes when the last cook or Ångra has written the household week's
  /// mark, true when there was a mark to set or take off. Neither call waits
  /// for it, since offline it would hold up the screen.
  Future<bool> get weekMarkChange => _markChange;

  CookUndoToken? _undoToken;

  /// The latest cook this screen recorded and has not taken back.
  CookUndoToken? get undoToken => _undoToken;

  /// Records a cook of the recipe [current] returns. Returns the recipe to
  /// show afterwards, or null when nothing was recorded. With [ownsRecipe]
  /// false the friends' feed gets no row: the recipe is open to the household,
  /// not to the cook's friends.
  Future<Recipe?> markAsCooked(
    Recipe Function() current, {
    List<String> attendeeMemberIds = const [],
    bool ownsRecipe = true,
  }) async {
    final before = current();
    final invited = before.invitation != null;
    final row = _FeedRow(ownsRecipe || invited ? _feed : null, before);
    final token = await _besideQueued(
      _cookingService.markAsCooked(
        before.id,
        attendeeMemberIds: attendeeMemberIds,
        previousLastCookedAt: before.lastCookedAt,
        invitedCopyId: before.invitation?.copyId,
        ownsRecipe: ownsRecipe,
      ),
      row.show,
    );
    if (token == null) {
      row.takeBack();
      return null;
    }
    row.show();
    _feedRow = row;
    _undoToken = token;
    // Not awaited: the cook stands whether or not the mark is written.
    _mark = _weekReview?.markCooked(before.id);
    _markChange = _mark?.then((m) => m != null) ?? Future.value(false);

    final now = current();
    if (now.core.cookCount != before.core.cookCount) return now;
    // Legacy recipes (cookCount == null) show 1, as the rules' null -> 1.
    return now.copyWith(
      lastCookedAt: token.cookedAt,
      cookCount: (now.core.cookCount ?? 0) + 1,
    );
  }

  /// Takes back [undoToken] (Ångra). Returns the recipe to show afterwards,
  /// or null when there was nothing to take back or the write failed.
  Future<Recipe?> undo(Recipe Function() current) async {
    final token = _undoToken;
    if (token == null) return null;
    final countAtStart = current().core.cookCount;

    final row = _feedRow;
    final outcome = await _besideQueued(
      _cookingService.undoCooked(token),
      () => row?.takeBack(),
    );
    if (!outcome.isUndone) return null;
    row?.takeBack();
    _feedRow = null;
    _undoToken = null;
    final mark = _mark;
    _mark = null;
    if (mark != null) {
      _markChange = mark.then((m) async {
        if (m != null) await _weekReview?.unmarkCooked(m);
        return m != null;
      });
    }

    final now = current();
    final count = now.core.cookCount;
    // Already gone means this call wrote nothing, so there is no change of
    // ours to show; the echo guard covers a decrement that already landed.
    if (outcome != CookUndoOutcome.undone ||
        count != countAtStart ||
        count == null ||
        count < 1) {
      return now;
    }
    final shown = now.lastCookedAt;
    final previous = token.previousLastCookedAt;
    final restore =
        shown != null &&
        shown.microsecondsSinceEpoch == token.cookedAt.microsecondsSinceEpoch &&
        (previous == null || !previous.isAfter(token.cookedAt));
    return now.copyWith(
      cookCount: count - 1,
      lastCookedAt: restore ? previous : shown,
    );
  }
}

/// How long a cook write may wait for the server before the feed's write is
/// queued beside it.
const Duration _serverPatience = Duration(seconds: 2);

/// Awaits [write], and calls [queueBeside] if the server has not answered in
/// [_serverPatience]. Without a connection the answer comes only once it is
/// back; a feed write that waited for it would be lost if the app was closed
/// meanwhile, while the cook itself sits in Firestore's queue.
Future<T> _besideQueued<T>(Future<T> write, void Function() queueBeside) async {
  final patience = Timer(_serverPatience, queueBeside);
  try {
    return await write;
  } finally {
    patience.cancel();
  }
}

/// One cook's row in the friends' feed: shown once and taken back once.
/// Nothing is awaited, since the cook stands whatever becomes of the row.
class _FeedRow {
  _FeedRow(this._feed, this._recipe);

  final ActivityFeedService? _feed;
  final Recipe _recipe;
  final DateTime _cookedAt = clock.now();

  bool _shown = false;
  bool _takenBack = false;

  /// Null until the server has answered.
  bool? _written;

  void show() {
    final feed = _feed;
    if (feed == null || _shown) return;
    _shown = true;
    unawaited(
      _apart(() async {
        _written = await feed.emitCooked(_recipe, cookedAt: _cookedAt);
      }),
    );
  }

  /// A row known not to be written is left alone: the feed may be off, or the
  /// day's row is the one a photo made before this cook was marked.
  void takeBack() {
    final feed = _feed;
    if (feed == null || !_shown || _takenBack || _written == false) return;
    _takenBack = true;
    unawaited(
      _apart(() => feed.retractCooked(_recipe.id, cookedAt: _cookedAt)),
    );
  }

  /// A fault in the feed must never fail the cook or its Ångra.
  static Future<void> _apart(Future<void> Function() feedWrite) async {
    try {
      await feedWrite();
    } on Object catch (e) {
      AppLogger.warning('Feed row of a cook failed: $e');
    }
  }
}
