import 'dart:async';

import 'package:clock/clock.dart';
import 'package:cloud_firestore/cloud_firestore.dart' show FirebaseException;

import 'package:butlery/core/mixins/error_handling_mixin.dart';
import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/repositories/interfaces/week_review_repository.dart';
import 'package:butlery/services/menu/next_week_service.dart';
import 'package:butlery/services/menu/dish_portions.dart';
import 'package:butlery/services/menu/week_review/week_review_next_week.dart';
import 'package:butlery/services/menu/week_review/week_review_plan.dart';
import 'package:butlery/services/menu/week_review/week_review_store.dart';
import 'package:butlery/services/menu/week_review/week_review_window.dart';
import 'package:butlery/services/shopping/cooked_portions.dart';
import 'package:butlery/services/shopping/lunchbox_shopping_portions.dart';
import 'package:butlery/services/tagging/swapped_rows.dart';

export 'package:butlery/services/menu/week_review/week_review_plan.dart'
    show WeekReviewDinner;

/// What Hem shows for "Hur gick veckan".
sealed class WeekReviewState {
  const WeekReviewState();
}

class WeekReviewNone extends WeekReviewState {
  const WeekReviewNone();
}

/// The card: last week's dinners, the ones already cooked locked.
class WeekReviewCard extends WeekReviewState {
  final WeeklyMenuPlan week;
  final List<WeekReviewDinner> dinners;

  /// A settling the server refused after the card had gone (K10): the card
  /// says so in a short line.
  final bool refusedBefore;

  const WeekReviewCard({
    required this.week,
    required this.dinners,
    this.refusedBefore = false,
  });

  int get openCount => dinners.where((d) => !d.alreadyCooked).length;
}

/// The week is settled, shown for three days. [canUndo] only on the phone that
/// settled it (Malin's card P3).
class WeekReviewBand extends WeekReviewState {
  final String weekKey;
  final bool canUndo;

  /// Whether the band may say that groceries were deducted. False also when
  /// this phone cannot tell, so its words must be true either way (BUT-2723).
  final bool groceriesTaken;

  const WeekReviewBand({
    required this.weekKey,
    required this.canUndo,
    required this.groceriesTaken,
  });
}

/// "Hur gick veckan" (hushållet del 8, BUT-2538): which week to settle,
/// the card's answer, the silent settling from Thursday and Ångra.
/// Not a `BaseService`: like `HouseholdTripService` it reads and writes
/// through injected closures and a repository, and its caller needs the
/// outcome (a late refusal reopens the card) rather than a wrapped error.
class WeekReviewService with ErrorHandlingMixin {
  WeekReviewService({
    required WeekReviewRepository repository,
    required String? Function() currentUserId,
    required Future<String?> Function(String userId) weekHouseholdIdFor,
    required Future<String?> Function(String userId) pantryHouseholdIdFor,
    required Future<List<PantryItem>> Function(String userId) readPantry,
    required Recipe? Function(String recipeId) libraryRecipe,
    required Future<Recipe?> Function(String ownerId, String recipeId)
    otherRecipe,
    required bool Function() enabled,
    int? Function(WeeklyMenuPlan week)? householdSize,
    Future<PortionHousehold?> Function(WeeklyMenuPlan week)? portionHousehold,
    NextWeekService Function()? nextWeek,
    WeekReviewStore store = const WeekReviewStore(),
  }) : _repository = repository,
       _enabled = enabled,
       _householdSize = householdSize,
       _portionHousehold = portionHousehold,
       _nextWeek = WeekReviewNextWeekTaker(nextWeek, store),
       _currentUserId = currentUserId,
       _weekHouseholdIdFor = weekHouseholdIdFor,
       _pantryHouseholdIdFor = pantryHouseholdIdFor,
       _readPantry = readPantry,
       _libraryRecipe = libraryRecipe,
       _otherRecipe = otherRecipe,
       _store = store;

  final WeekReviewRepository _repository;

  /// `enable_week_review`.
  final bool Function() _enabled;

  bool get isEnabled => _enabled();

  /// `permissionService.currentUserId`: the writer and the device key only.
  final String? Function() _currentUserId;
  final Future<String?> Function(String userId) _weekHouseholdIdFor;
  final Future<String?> Function(String userId) _pantryHouseholdIdFor;
  final Future<List<PantryItem>> Function(String userId) _readPantry;
  final Recipe? Function(String recipeId) _libraryRecipe;
  final Future<Recipe?> Function(String ownerId, String recipeId) _otherRecipe;
  final WeekReviewStore _store;

  /// How many eat a middag of the week whose day says nothing about it.
  final int? Function(WeeklyMenuPlan week)? _householdSize;

  /// Whose portion had another food, so the pantry gives up what was cooked.
  final Future<PortionHousehold?> Function(WeeklyMenuPlan week)?
  _portionHousehold;

  /// "Ta med nästa vecka" on a dinner that was not cooked.
  final WeekReviewNextWeekTaker _nextWeek;

  final StreamController<String> _refusals = StreamController.broadcast();

  /// The week key of a settling the server refused after the caller had
  /// moved on: Hem checks again and shows the card with a line.
  Stream<String> get lateRefusals => _refusals.stream;

  final Set<String> _refused = {};

  /// What to show now. Reads nothing once this phone has settled, put away
  /// or seen the week settled (S-66); otherwise the week from the server and
  /// the person's cook events in it. From Thursday it settles silently.
  Future<WeekReviewState> check({required bool sundayDinnerCooked}) async {
    final uid = _currentUserId();
    if (uid == null || !isEnabled) return const WeekReviewNone();
    final now = clock.now();
    final window = weekReviewWindow(
      now,
      sundayDinnerCooked: sundayDinnerCooked,
    );
    final weekKey = IsoWeekUtils.weekKeyOf(window.weekStart);

    final undo = await _store.readUndo(uid);
    if (undo != null) {
      return WeekReviewBand(
        weekKey: undo.weekKey,
        canUndo: true,
        groceriesTaken: undo.takes.isNotEmpty,
      );
    }
    final band = await _store.band(uid, weekKey);
    if (band != null && now.isBefore(band.until)) {
      return WeekReviewBand(
        weekKey: weekKey,
        canUndo: false,
        groceriesTaken: band.groceriesTaken,
      );
    }
    if (window.mode == WeekReviewMode.none ||
        await _store.isDone(uid, weekKey)) {
      return const WeekReviewNone();
    }
    final refused = _refused.contains(weekKey);
    if (window.mode == WeekReviewMode.card &&
        !refused &&
        await _store.isHidden(uid, weekKey)) {
      return const WeekReviewNone();
    }

    final householdId = await _weekHouseholdIdFor(uid);
    final WeeklyMenuPlan? week;
    try {
      week = await _repository.readWeekFromServer(
        householdId: householdId,
        ownerId: householdId ?? uid,
        weekKey: weekKey,
      );
    } on Object catch (e) {
      // Offline or refused: nothing is shown or taken until it can be read.
      AppLogger.info('Week review: week not read ($e)');
      return const WeekReviewNone();
    }
    if (week == null) {
      await _store.markDone(uid, weekKey);
      return const WeekReviewNone();
    }
    final review = week.review;
    if (review != null) {
      await _store.markDone(uid, weekKey);
      final until = review.at.add(kWeekReviewBandFor);
      if (!review.undone && now.isBefore(until)) {
        // The week does not say what was taken, so this phone claims nothing.
        await _store.setBand(uid, weekKey, until, groceriesTaken: false);
        return WeekReviewBand(
          weekKey: weekKey,
          canUndo: false,
          groceriesTaken: false,
        );
      }
      return const WeekReviewNone();
    }

    final start = window.weekStart;
    final List<({String recipeId, DateTime cookedAt})> events;
    try {
      events = await _repository.cookEventsBetween(
        uid,
        start,
        DateTime(start.year, start.month, start.day + 7),
      );
    } on Object catch (e) {
      AppLogger.info('Week review: cook events not read ($e)');
      return const WeekReviewNone();
    }
    final dinners = weekReviewDinners(week, events);
    if (dinners.isEmpty) {
      await _store.markDone(uid, weekKey);
      return const WeekReviewNone();
    }
    if (window.mode == WeekReviewMode.auto) {
      // Two checks at once (resume and refresh) settle once.
      if (!_settling.add(weekKey)) return const WeekReviewNone();
      final bool groceriesTaken;
      try {
        groceriesTaken = await _settle(
          uid,
          week,
          dinners,
          ticked: const [],
          auto: true,
        );
      } on Object catch (e) {
        AppLogger.info('Week review: silent settling refused ($e)');
        return const WeekReviewNone();
      } finally {
        _settling.remove(weekKey);
      }
      return WeekReviewBand(
        weekKey: weekKey,
        canUndo: true,
        groceriesTaken: groceriesTaken,
      );
    }
    return WeekReviewCard(week: week, dinners: dinners, refusedBefore: refused);
  }

  /// The card's answer: [cookedEntryIds] are the dinners kept ticked.
  /// Ticked dinners get a cook event and are taken from the pantry; the
  /// rest are let go, but for [nextWeekEntryIds], which are asked for next
  /// week (BUT-2541). Returns how each of those ended.
  Future<List<NextWeekMark>> answer(
    WeekReviewCard card,
    Set<String> cookedEntryIds, {
    Set<String> nextWeekEntryIds = const {},
  }) async {
    final uid = _currentUserId();
    if (uid == null) return const [];
    final weekKey = IsoWeekUtils.weekKeyOf(card.week.weekStartDate);
    // A second tap, or a card shown before another answer here, takes nothing.
    if (!_settling.add(weekKey)) return const [];
    try {
      if (await _store.isDone(uid, weekKey)) return const [];
      await _answer(uid, card, cookedEntryIds);
      return await _nextWeek.take(uid, card.week, [
        for (final d in card.dinners)
          if (nextWeekEntryIds.contains(d.entry.id) &&
              !cookedEntryIds.contains(d.entry.id) &&
              canTakeNextWeek(card, d))
            d.entry,
      ]);
    } finally {
      _settling.remove(weekKey);
    }
  }

  final Set<String> _settling = {};

  /// Whether the sheet offers "Ta med nästa vecka" on [dinner] while it is
  /// unticked. Evenings of leftovers are not among the card's dinners.
  bool canTakeNextWeek(WeekReviewCard card, WeekReviewDinner dinner) =>
      !dinner.alreadyCooked && _nextWeek.canTake(card.week, dinner.entry);

  Future<void> _answer(
    String uid,
    WeekReviewCard card,
    Set<String> cookedEntryIds,
  ) async {
    final ticked = [
      for (final d in card.dinners)
        if (!d.alreadyCooked && cookedEntryIds.contains(d.entry.id)) d,
    ];
    await _settle(uid, card.week, card.dinners, ticked: ticked, auto: false);
  }

  /// The card's cross (Malin's card P2): the card goes on this phone and
  /// nothing is taken; from Thursday the week is settled silently.
  Future<void> hide(WeekReviewCard card) async {
    final uid = _currentUserId();
    if (uid == null) return;
    final weekKey = IsoWeekUtils.weekKeyOf(card.week.weekStartDate);
    _refused.remove(weekKey);
    await _store.hide(uid, weekKey);
  }

  Future<void> closeBand(WeekReviewBand band) async {
    final uid = _currentUserId();
    if (uid == null) return;
    await _store.clearUndo(uid);
    await _store.setBand(uid, band.weekKey, clock.now());
  }

  /// Whether anything was taken from the pantry.
  Future<bool> _settle(
    String uid,
    WeeklyMenuPlan week,
    List<WeekReviewDinner> dinners, {
    required List<WeekReviewDinner> ticked,
    required bool auto,
  }) async {
    final weekKey = IsoWeekUtils.weekKeyOf(week.weekStartDate);
    final taking = auto
        ? [
            for (final d in dinners)
              // Nothing was bought for a dish nobody was home for (BUT-2730).
              if (!d.alreadyCooked && !cooksNothing(week, d.entry)) d,
          ]
        : ticked;
    final dishes =
        <({Recipe recipe, List<EntryVariant> variants, int? portions})>[];
    final household = await _portionHousehold?.call(week);
    for (final d in taking) {
      final recipe = await _recipeOf(uid, d.entry);
      if (recipe != null) {
        // Whose portion had the swap is not known, so what was used is not.
        if (household == null &&
            SwappedRows.portionsIn(recipe, d.entry.variants).isNotEmpty) {
          throw StateError('Week review: the household could not be read');
        }
        // With nobody home the list bought for the lunchboxes alone (BUT-2733).
        final portions = week.nobodyHome(d.entry.day, d.entry.meal)
            ? cookedPortionsFor(
                week,
                d.entry,
                recipe,
                LunchboxShoppingPortions.of(
                  week,
                  (_) => null,
                  householdSize: null,
                ),
              )
            : leftoverBatchPortions(
                week,
                d.entry,
                recipe,
                householdSize: _householdSize?.call(week),
              );
        dishes.add((
          recipe: recipe,
          variants: (household ?? PortionHousehold.off)
              .portionsAt(week, d.entry, recipe, total: portions)
              .shown,
          portions: portions,
        ));
      }
    }
    final pantryHouseholdId = await _pantryHouseholdIdFor(uid);
    final pantry = dishes.isEmpty
        ? const <PantryItem>[]
        : await _readPantry(uid);
    final takes = weekReviewTakes(dishes, pantry);
    final cooks = auto
        ? const <WeekReviewCook>[]
        : weekReviewCooks(
            weekKey: weekKey,
            ticked: ticked,
            now: clock.now(),
            libraryRecipe: _libraryRecipe,
          );
    final marks = weekReviewMarks(week, ticked, writer: uid);
    // Not in the undo record: Ångra takes back the settling, not a cook that
    // was recorded before it.
    final allMarks = [
      ...marks,
      ...weekReviewMissedMarks(week, dinners, writer: uid, marks: marks),
    ];
    final target = WeekReviewTarget(
      householdId: week.householdId,
      ownerId: week.userId,
      weekKey: weekKey,
      storedRevId: week.revId,
    );
    final undo = WeekReviewUndo(
      weekKey: weekKey,
      weekStart: week.weekStartDate,
      householdId: week.householdId,
      pantryHouseholdId: pantryHouseholdId,
      takenAt: clock.now(),
      takes: takes,
      cooks: [for (final c in cooks) WeekReviewUndo.cookRecord(c)],
      marks: marks,
    );
    _refused.remove(weekKey);
    try {
      await _write(
        uid,
        target,
        auto,
        pantryHouseholdId,
        takes,
        allMarks,
        cooks,
      );
    } on FirebaseException catch (e) {
      // A recipe deleted, or an invitation ended (refused, not not-found), since
      // it was loaded: settle without raising those counts.
      final lost = {
        for (final c in cooks)
          if (c.bumpsRecipe &&
              (e.code == 'not-found' ||
                  (e.code == 'permission-denied' && c.invitedCopyId != null)))
            c.eventId,
      };
      if (lost.isEmpty) rethrow;
      await _write(uid, target, auto, pantryHouseholdId, takes, allMarks, [
        for (final c in cooks) lost.contains(c.eventId) ? c.eventOnly : c,
      ]);
      for (final c in undo.cooks) {
        if (lost.contains(c['eventId'])) c['bumped'] = false;
      }
    }
    await _store.markDone(uid, weekKey);
    await _store.writeUndo(uid, undo);
    return takes.isNotEmpty;
  }

  Future<void> _write(
    String uid,
    WeekReviewTarget target,
    bool auto,
    String? pantryHouseholdId,
    List<WeekReviewPantryTake> takes,
    List<String> marks,
    List<WeekReviewCook> cooks,
  ) => _repository.settle(
    userId: uid,
    week: target,
    auto: auto,
    pantryHouseholdId: pantryHouseholdId,
    takes: takes,
    cooks: cooks,
    marks: marks,
    onLateRefusal: (e) => unawaited(_onLateRefusal(uid, target.weekKey, e)),
  );

  /// Offline, then refused: nothing was taken, so the week opens again here
  /// and no Ångra stays that would put back what never went.
  Future<void> _onLateRefusal(String uid, String weekKey, Object e) async {
    AppLogger.warning('Week review refused when sent ($e)');
    await _store.forget(uid, weekKey);
    _refused.add(weekKey);
    if (!_refusals.isClosed) _refusals.add(weekKey);
  }

  Future<Recipe?> _recipeOf(String uid, WeeklyMenuPlanEntry entry) async {
    final recipeId = entry.recipeId;
    final known = _libraryRecipe(recipeId);
    if (known != null) return known;
    final ownerId = entry.recipeOwnerId;
    if (ownerId == null || ownerId == uid) return null;
    try {
      return await _otherRecipe(ownerId, recipeId);
    } on Object catch (e) {
      AppLogger.info('Week review: recipe not read ($e)');
      return null;
    }
  }

  /// Ångra on this phone: the pantry gets back what the settling took, its
  /// cook events go, and the week keeps `review` with `undone` so the card
  /// does not come back. Throws when it cannot be written.
  Future<void> undo() async {
    final uid = _currentUserId();
    if (uid == null) return;
    final undo = await _store.readUndo(uid);
    if (undo == null) return;
    final week = await _repository.readWeekFromServer(
      householdId: undo.householdId,
      ownerId: undo.householdId ?? uid,
      weekKey: undo.weekKey,
    );
    final review = week?.review;
    if (review == null) {
      // The settling has not reached the server yet: keep Ångra for later.
      throw StateError('week review not on the server yet');
    }
    if (review.undone) {
      await _store.clearUndo(uid);
      return;
    }
    await _repository.undo(
      userId: uid,
      week: WeekReviewTarget(
        householdId: undo.householdId,
        ownerId: undo.householdId ?? uid,
        weekKey: undo.weekKey,
        storedRevId: week!.revId,
      ),
      pantryHouseholdId: undo.pantryHouseholdId,
      takes: undo.takes,
      eventIds: undo.eventIds,
      unbumps: undo.unbumps,
      marks: undo.marks,
    );
    await _nextWeek.undo(uid, week, undo.nextWeek);
    await _store.clearUndo(uid);
    await _store.setBand(uid, undo.weekKey, clock.now());
  }

  /// Card P4: "Lagat idag" on a dish of the household's week marks it
  /// cooked there, so the card never takes it again whoever answers. The
  /// dish is the recipe's on today, else the nearest earlier day this week
  /// not yet marked. Returns what to take off on Ångra, or null when
  /// nothing was marked (no household week, offline, not in the week).
  Future<WeekCookedMarkRef?> markCooked(String recipeId) async {
    final uid = _currentUserId();
    if (uid == null || !_enabled()) return null;
    try {
      final householdId = await _weekHouseholdIdFor(uid);
      if (householdId == null) return null;
      final now = clock.now();
      final weekKey = IsoWeekUtils.weekKeyOf(now);
      final week = await _repository.readWeekFromServer(
        householdId: householdId,
        ownerId: householdId,
        weekKey: weekKey,
      );
      if (week == null) return null;
      final today = now.weekday - 1;
      WeeklyMenuPlanEntry? pick;
      for (final e in week.entries) {
        if (e.recipeId != recipeId || week.cooked.isCooked(e.id)) continue;
        if (e.day.index > today) continue;
        if (pick == null || e.day.index > pick.day.index) pick = e;
      }
      if (pick == null) return null;
      await _repository.setCookedMark(
        week: WeekReviewTarget(
          householdId: householdId,
          ownerId: householdId,
          weekKey: weekKey,
          storedRevId: week.revId,
        ),
        entryId: pick.id,
        cooked: true,
      );
      return WeekCookedMarkRef(householdId, weekKey, pick.id);
    } on Object catch (e) {
      // The cook is recorded either way; only the household mark is missing.
      AppLogger.info('Week review: cooked mark not written ($e)');
      return null;
    }
  }

  /// Ångra after "Lagat idag": takes [mark] off again.
  Future<void> unmarkCooked(WeekCookedMarkRef mark) async {
    try {
      final week = await _repository.readWeekFromServer(
        householdId: mark.householdId,
        ownerId: mark.householdId,
        weekKey: mark.weekKey,
      );
      if (week == null || !week.cooked.isCooked(mark.entryId)) return;
      await _repository.setCookedMark(
        week: WeekReviewTarget(
          householdId: mark.householdId,
          ownerId: mark.householdId,
          weekKey: mark.weekKey,
          storedRevId: week.revId,
        ),
        entryId: mark.entryId,
        cooked: false,
      );
    } on Object catch (e) {
      AppLogger.info('Week review: cooked mark not taken off ($e)');
    }
  }

  void dispose() {
    unawaited(_refusals.close());
  }
}

/// Where "Lagat idag" put a household week's cooked mark.
class WeekCookedMarkRef {
  final String householdId;
  final String weekKey;
  final String entryId;

  const WeekCookedMarkRef(this.householdId, this.weekKey, this.entryId);
}
