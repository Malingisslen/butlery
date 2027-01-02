// lib/services/shopping/menu_shopping_list_generator.dart

import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/base/base_service.dart';
import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/shopping/menu_shopping_generation_result.dart';
import 'package:butlery/services/shopping/menu_shopping_links.dart';
import 'package:butlery/services/shopping/menu_shopping_list_writer.dart';
import 'package:butlery/services/shopping/menu_shopping_merge.dart';
import 'package:butlery/services/shopping/menu_shopping_source_reader.dart';
import 'package:butlery/services/shopping/two_week_source.dart';
import 'package:butlery/services/shopping/week_list_follow_notice.dart';
import 'package:butlery/services/shopping/week_list_follower.dart';
import 'package:butlery/services/shopping/week_list_reconciler.dart';
import 'package:butlery/services/unified/unified_shopping_service.dart';

export 'package:butlery/services/shopping/menu_shopping_generation_result.dart';
export 'package:butlery/services/shopping/menu_shopping_list_writer.dart'
    show MenuShoppingListTargets;
export 'package:butlery/services/shopping/menu_shopping_merge.dart';
export 'package:butlery/services/shopping/menu_shopping_source_reader.dart'
    show MenuWeekOverlay;
export 'package:butlery/services/shopping/week_list_follow_notice.dart'
    show WeekListFollowNotice;
export 'package:butlery/services/shopping/week_list_reconciler.dart'
    show ShoppingRowOrigin;

/// BUT-956: generates a shopping list from the weekly menu. Deterministic,
/// zero LLM.
///
/// Contract (BUT-956 + BUT-1234):
/// - One generated list per ISO week, identified by the `generatedForWeek`
///   marker (e.g. "2026-W24") — NOT by name. A renamed generated list still
///   receives the week's rows, and a user list that merely shares the
///   generated name but lacks the marker is never touched.
///
/// P6-U02 changed what happens inside that list. Flow 02
/// and the merge sheet
/// are the only way from the week menu to a list, and "Dina
/// egna, manuellt tillagda varor behålls alltid". produktbeslut PQ-10 = A
/// (2026-09-23) settled it: your own rows are always kept, and the rows land
/// in the week's generated list, created when missing.
/// Recipe
/// rows are known by their ids ([UnifiedShoppingList.menuItemIds]), never by
/// name.
///
/// Kärnflöde 8B: every write is one sync ([WeekListReconciler]), so pressing
/// the button twice never doubles a row, a row the user changed or ticked is
/// left as it is, and the week's list follows later saves of the week
/// ([followMenuSaves]).
///
/// Meny till lista B (Malin 2026-12-07): the sheet may send the rows to
/// another personal list instead ([apply]'s `targetListId`).
///
/// A facade: reading in [MenuShoppingSourceReader], writing in
/// [MenuShoppingListWriter]; the follow of later saves stays here.
class MenuShoppingListGenerator extends BaseService {
  MenuShoppingListGenerator({
    required MenuShoppingLinks links,
    SharedPreferences? preferences,
  }) : this._(
         links,
         MenuShoppingOptionsMemory(
           preferences,
           () => links.auth().currentUserId,
         ),
         preferences,
       );

  MenuShoppingListGenerator._(
    MenuShoppingLinks links,
    this._optionsMemory,
    SharedPreferences? preferences,
  ) : _links = links,
      _reader = MenuShoppingSourceReader(links, logName: _name),
      _writer = MenuShoppingListWriter(links, _optionsMemory),
      _notices = WeekListFollowNoticeStore(preferences);

  static const _name = 'MenuShoppingListGenerator';

  final MenuShoppingLinks _links;
  final MenuShoppingSourceReader _reader;
  final MenuShoppingListWriter _writer;
  final MenuShoppingOptionsMemory _optionsMemory;
  final WeekListFollowNoticeStore _notices;

  @override
  String get serviceName => _name;

  /// How long a pantry read may take before the merge goes on without it.
  static const Duration pantryReadTimeout =
      MenuShoppingSourceReader.pantryReadTimeout;

  /// How long the household's list is waited for, so nothing hangs offline.
  static const Duration householdListTimeout = Duration(seconds: 5);

  /// Kept for the onboarding sample week: the week's rows replace the week's
  /// recipe rows, with every other switch at its drawn default.
  Future<MenuShoppingGenerationResult?> generateForWeek(
    DateTime date, {
    List<DateTime> alsoWeeks = const [],
  }) async {
    final source = await _readSource([date, ...alsoWeeks]);
    if (source == null) return null;
    if (source.isEmpty) return MenuShoppingGenerationResult.nothingToGenerate;
    final pantry = await readPantry();
    final merge = preview(source, pantry, const MenuShoppingMergeOptions());
    final receipt = await apply(merge);
    if (receipt == null) return null;
    return MenuShoppingGenerationResult(
      listId: receipt.listId,
      listName: receipt.listName,
      itemCount: receipt.itemCount,
      recipeCount: source.recipeCount,
      unresolvedRecipes: source.unresolvedRecipes,
      scaledMeals: source.scaledMeals,
    );
  }

  /// The week's placements, or null when the week could not be read. An
  /// empty source means there is nothing to generate; the two outcomes stay
  /// apart.
  /// [ownWeek] reads the person's own week on "Min resa".
  ///
  /// [overlay] lays the household's trips over a household week (hushållet
  /// del 5b, [MenuShoppingSourceReader.readWeek]). It is kept for the week,
  /// so the follow of a later save lays the trips last read over it rather
  /// than buying for a traveller again; the follow reads no trips itself.
  ///
  /// [alsoWeeks] are sent together with [date] (BUT-2548). They, and weeks
  /// sent together with one of them earlier, are read into the same source,
  /// so the list has one row for food that keeps. When one of the weeks cannot
  /// be read the answer is null for them all.
  Future<MenuShoppingSource?> sourceForWeek(
    DateTime date, {
    bool ownWeek = false,
    MenuWeekOverlay? overlay,
    List<DateTime> alsoWeeks = const [],
  }) async {
    if (!(await _openLists()).read) return null;
    final asked = [date, ...alsoWeeks];
    if (!ownWeek) {
      for (final week in _writer.lists.sentWeeks(asked)?.mondays ?? asked) {
        final key = IsoWeekUtils.weekKeyOf(week);
        if (overlay == null) {
          _tripOverlays.remove(key);
        } else {
          _tripOverlays[key] = overlay;
        }
      }
    }
    return _readSource(asked, ownWeek: ownWeek);
  }

  final Map<String, MenuWeekOverlay> _tripOverlays = {};

  Future<MenuShoppingSource?> _readSource(
    List<DateTime> asked, {
    bool ownWeek = false,
  }) => executeServiceOperation<MenuShoppingSource?>(
    () async {
      if (!(await _openLists()).read) {
        throw StateError('Shopping lists not read');
      }
      Future<MenuShoppingSource> read(DateTime week) => _reader.readWeek(
        week,
        ownWeek: ownWeek,
        overlay: ownWeek ? null : _tripOverlays[IsoWeekUtils.weekKeyOf(week)],
      );
      final sent = _writer.lists.sentWeeks(asked, ownWeek: ownWeek);
      return _writer.lists.withRowsOnList(
        sent == null
            ? await read(asked.first)
            : TwoWeekSource.join([
                for (final week in sent.mondays) await read(week),
              ], sent),
      );
    },
    operationName: 'sourceForWeek',
  );

  /// The generated menu in list mode (not yet placed in a week): each dish
  /// once, at its authored amounts. Its rows land in the list of the week
  /// [week] falls in.
  static MenuShoppingSource sourceForMenu(
    Map<String, List<Recipe>> menu,
    DateTime week, {
    Map<String, List<EntryVariant>> variantsByRecipe = const {},
    UserAllergenPreferences? avoided,
  }) => MenuShoppingSourceReader.sourceForMenu(
    menu,
    week,
    variantsByRecipe: variantsByRecipe,
    avoided: avoided,
  );

  /// Reads the signed-in user's pantry. A failed or slow read gives
  /// [MenuShoppingPantry.unavailable]: the list is then made without pantry
  /// deduction, and the sheet says so with a way to try again
  Future<MenuShoppingPantry> readPantry() => _reader.readPantry();

  /// What the sheet will write, computed before anything is written. See
  /// [MenuShoppingMergePlanner.preview].
  static MenuShoppingMergePreview preview(
    MenuShoppingSource source,
    MenuShoppingPantry pantry,
    MenuShoppingMergeOptions options, {
    Set<String> ranOut = const {},
    bool splitFresh = true,
  }) => MenuShoppingMergePlanner.preview(
    source,
    pantry,
    options,
    ranOut: ranOut,
    splitFresh: splitFresh,
  );

  /// Whether the week's list already holds rows from [origin], so the sheet
  /// says it updates them rather than adds. A row written before rows carried
  /// their origin counts, since the sync takes it over. [alsoWeeks] are sent
  /// together with [week]; [nothingToBuy] says none of them has a dish to buy
  /// for.
  bool weekListHasRowsFrom(
    DateTime week,
    ShoppingRowOrigin origin, {
    bool ownWeek = false,
    List<DateTime> alsoWeeks = const [],
    bool nothingToBuy = false,
  }) {
    final list = _writer
        .targetsFor(
          week,
          ownWeek: ownWeek,
          alsoWeeks: alsoWeeks,
          nothingToBuy: nothingToBuy,
        )
        .weekList;
    return list != null &&
        WeekListReconciler.holdsRowsFrom(list, origin, orLegacy: true);
  }

  /// The shopping service knows no list until something has opened it, and
  /// after a restart that is often the week menu. [read] is false when the
  /// lists, the household's included, are not there: going on would make a
  /// second list beside the one that was not seen. [fresh] says this call
  /// read them. With the two-week switch off nothing is opened or waited for.
  Future<({bool read, bool fresh})> _openLists() async {
    if (!(_links.twoWeekMenu?.call() ?? false)) {
      return (read: true, fresh: false);
    }
    const unread = (read: false, fresh: false);
    try {
      final shopping = _links.shopping();
      // initialize() flashes the list's loading state, also when already done.
      if (shopping.isInitialized && shopping.householdListAnswered) {
        return (read: true, fresh: false);
      }
      if (!shopping.isInitialized) await shopping.initialize();
      // initialize() reports a failure on the service instead of throwing.
      if (!shopping.isInitialized ||
          !await shopping.waitForHouseholdList(householdListTimeout)) {
        return unread;
      }
      return (read: true, fresh: true);
    } catch (e) {
      AppLogger.warning('Shopping lists not read (${e.runtimeType})');
      return unread;
    }
  }

  /// Reads the lists for what the week menu says from them: the cart's mark and
  /// [weekSentWith]. Returns whether they are new.
  Future<bool> loadListsForWeekMarks() async => (await _openLists()).fresh;

  /// Whether the week already has its generated list. Read from the lists in
  /// memory, so the cart's mark costs no read.
  bool weekHasList(DateTime week, {bool ownWeek = false}) =>
      _writer.weekList(week, ownWeek: ownWeek) != null;

  /// The week sent to the list together with [week] ([WeekLists.sentBeside]),
  /// from the lists in memory.
  DateTime? weekSentWith(DateTime week) => _writer.lists.sentBeside(week);

  /// The lists the merge sheet offers for [week]'s rows, sent together with
  /// [alsoWeeks]. [nothingToBuy] as in [weekListHasRowsFrom].
  MenuShoppingListTargets listTargets(
    DateTime week, {
    bool ownWeek = false,
    List<DateTime> alsoWeeks = const [],
    bool nothingToBuy = false,
  }) => _writer.targetsFor(
    week,
    ownWeek: ownWeek,
    alsoWeeks: alsoWeeks,
    nothingToBuy: nothingToBuy,
  );

  /// Writes [merge] into the week's generated list, creating it when it is
  /// missing (produktbeslut PQ-10 = A), and makes that list the active one
  /// so the shopping view opens on it. Returns what was written, or null
  /// when nothing could be written.
  ///
  /// The write is a sync of [MenuShoppingSource.origin]'s rows
  /// ([WeekListReconciler]): only rows an earlier sync put there
  /// ([UnifiedShoppingList.menuItemIds]) are changed or taken off, and only
  /// while nobody changed or ticked them. [activate] false leaves the active
  /// list as it is, for a sync nobody pressed a button for.
  ///
  /// [targetListId] names another personal list the user picked in the
  /// sheet. The rows are then only added to it: nothing on it is changed or
  /// taken off, it is not marked as the week's list, and the week's follow
  /// does not reach it. A shared list, or a list generated for another week,
  /// is refused (null).
  ///
  /// The generated list is personal (firestore.rules,
  /// `unified_shopping_lists` is owner-only), so no other person can change
  /// it, but the same account on a second device can. The write therefore
  /// goes per operation against the server's copy
  /// ([UnifiedShoppingService.applyPersonalMerge], BUT-2140), and the receipt
  /// says when that copy had changed.
  Future<MenuShoppingMergeReceipt?> apply(
    MenuShoppingMergePreview merge, {
    bool activate = true,
    String? targetListId,
  }) => executeServiceOperation<MenuShoppingMergeReceipt?>(
    () async {
      // A live menu's sheet reads no week, so nothing has opened the lists.
      if (!(await _openLists()).read) {
        throw StateError('Shopping lists not read');
      }
      return _writer.apply(
        merge,
        activate: activate,
        targetListId: targetListId,
      );
    },
    operationName: 'applyMerge',
  );

  /// Ångra for a merge: takes off exactly the rows it added and puts back the
  /// rows it changed or took off, as they were. Rows changed or added since, here or on
  /// another device, are left alone. A list the merge created that is empty
  /// again is deleted. Returns whether the list is back.
  Future<bool> undo(MenuShoppingMergeReceipt receipt) =>
      _undoOn(receipt.listId, (_, _) => receipt);

  Future<bool> _undoOn(String listId, UndoReceipt receiptFor) async {
    final result = await executeServiceOperation<bool>(
      () => _writer.undoOn(listId, receiptFor),
      operationName: 'undoMerge',
    );
    return result ?? false;
  }

  WeekListFollower? _follower;
  WeekListFollower? _ownFollower;

  /// Kärnflöde 8B (i05): once the week menu has been written into a week's
  /// list, the list follows later saves of that week. A burst of edits
  /// becomes one sync ([WeekListFollower.defaultPause]). Called once, where
  /// the menu service is made.
  void followMenuSaves(
    Stream<DateTime> savedWeeks, {
    Stream<DateTime>? ownSaves,
  }) {
    if (ownSaves != null) {
      _ownFollower ??= WeekListFollower(
        savedWeeks: ownSaves,
        sync: (week) => syncFollowedWeek(week, ownWeek: true),
        groupOf: (week) =>
            _writer.lists.sentWeeks([week], ownWeek: true)?.weeks.last ??
            IsoWeekUtils.weekKeyOf(week),
      );
    }
    _follower ??= WeekListFollower(
      savedWeeks: savedWeeks,
      sync: syncFollowedWeek,
      groupOf: (week) =>
          _writer.lists.sentWeeks([week])?.weeks.last ??
          IsoWeekUtils.weekKeyOf(week),
    );
  }

  /// The follow for one saved week. Only a list that already holds rows the
  /// week plan wrote follows it. An emptied week still syncs, so the rows of
  /// the dishes taken off come off too. Null when nothing was written.
  ///
  /// What it wrote is kept for the notice the list shows the next time it is
  /// opened ([takeFollowNotice]).
  Future<MenuShoppingMergeReceipt?> syncFollowedWeek(
    DateTime week, {
    bool ownWeek = false,
  }) async {
    if (!(await _openLists()).read) return null;
    final list = _writer.weekList(week, ownWeek: ownWeek);
    if (list == null ||
        !WeekListReconciler.holdsRowsFrom(list, ShoppingRowOrigin.plan)) {
      return null;
    }

    final source = await _readSource([week], ownWeek: ownWeek);
    // A recipe that could not be read (not loaded yet, or deleted) would read
    // as a dish taken off the week, and its rows would come off unasked.
    if (source == null || source.unresolvedRecipes > 0) return null;
    final options = _optionsMemory.read();
    // Read even with the pantry switch off: staples stay off the list.
    final pantry = await readPantry();
    // Without the pantry every covered row, staples included, would come
    // back at full amount, so nothing is written.
    if (pantry.unavailable) return null;
    final receipt = await apply(
      preview(source, pantry, options),
      activate: false,
    );
    // A follow still running at sign-out must not write the user's rows back
    // after the sign-out cleared them.
    if (receipt != null && !_disposed) await _notices.record(receipt);
    return receipt;
  }

  /// What the follows did to [listId] since it was last opened, taken off
  /// the device: a notice is shown once.
  Future<WeekListFollowNotice?> takeFollowNotice(String listId) =>
      _notices.take(listId);

  /// Puts back a notice taken by [takeFollowNotice] that was never shown.
  Future<void> putBackFollowNotice(WeekListFollowNotice notice) async {
    if (!_disposed) await _notices.putBack(notice);
  }

  /// Ångra for [notice]: the rows the follows wrote go back to how they were,
  /// except rows changed or ticked since. Returns whether the list is back.
  Future<bool> undoFollow(WeekListFollowNotice notice) => _undoOn(
    notice.listId,
    (list, lists) => notice.undoAgainst(list, lists: lists),
  );

  var _disposed = false;

  @override
  Future<void> onDispose() async {
    _disposed = true;
    _tripOverlays.clear();
    await _ownFollower?.dispose();
    _ownFollower = null;
    await _follower?.dispose();
    _follower = null;
  }
}
