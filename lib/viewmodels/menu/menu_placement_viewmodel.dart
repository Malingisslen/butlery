/// BUT-1241: ViewModel for the manual placement mode ("placera i veckan").
///
/// Holds a working copy of one week's [WeeklyMenuPlan] plus the generated
/// recipes as placeable items. All placement happens in memory; nothing is
/// persisted until [confirm] runs exactly one batched save. Backing out of
/// the view therefore discards everything for free.
library;

import 'package:clock/clock.dart';

import 'package:butlery/core/di/household_links_from_locator.dart';
import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/menu/meal_dislikes.dart';
import 'package:butlery/services/menu/meal_slot_mapper.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/viewmodels/menu/meal_allergen_scope.dart';
import 'package:butlery/viewmodels/menu/week_entry_choices.dart';
import 'package:butlery/viewmodels/base_viewmodel.dart';
import 'package:butlery/core/l10n/app_locale.dart';
import 'package:butlery/core/utils/logger.dart';

/// One generated recipe waiting to be placed (or already placed) on the
/// week grid. [mealType] is the raw category key from the generated map so
/// the auto-rest path can rebuild a `Map<mealType, List<Recipe>>` subset.
class MenuPlacementItem {
  final String mealType;
  final MealSlot slot;
  final Recipe recipe;

  /// Id of the working-plan entry this item occupies, or null when unplaced.
  String? placedEntryId;

  MenuPlacementItem({
    required this.mealType,
    required this.slot,
    required this.recipe,
  });

  bool get isPlaced => placedEntryId != null;
}

/// What [MenuPlacementViewModel.confirm] hands back on success: the count
/// for the snackbar, plus the persisted plan and the session's entry ids so
/// the calendar can adopt them without a Firestore read-back.
typedef PlacementSaveResult = ({
  int placed,
  WeeklyMenuPlan plan,
  Set<String> sessionEntryIds,
});

class MenuPlacementViewModel extends BaseViewModel {
  final WeeklyMenuPlanService _service;
  final ParsedMenuRequest? _parsedRequest;

  /// ÄNDRA-after-auto-placement path: the saved plan already contains the
  /// auto layout being redone, so the working week starts empty (matching
  /// the replace semantics the auto path applied). Week navigation is
  /// disabled for these sessions — redoing "this week's layout" on another
  /// week would duplicate the menu across both weeks.
  final bool startFromEmptyWeek;
  final DateTime _originalWeekStart;

  WeeklyMenuPlan? _plan;

  /// BUT-1939. Whether the last load failed to READ the week, as distinct from
  /// reading an empty one. `confirm()` refuses on it — a placement session saves
  /// the whole week in one write.
  bool _readFailed = false;
  late final List<MenuPlacementItem> _items;

  /// BUT-1625: read with each week load. Presence is read from [_plan] at
  /// the moment "Placera resten automatiskt" runs.
  final Future<Map<String, Set<String>>> Function() _readDislikes;
  Map<String, Set<String>> _dislikesByMember = const {};

  /// BUT-2362: read with each week load, like the dislikes. Null when the
  /// per-meal choice is off or nothing is wired.
  final Future<MealAllergenScope> Function(WeeklyMenuPlan plan)? _allergenScope;
  final bool Function() _allergenScopeOn;

  /// The scope read with the week: the placement guard, and what the
  /// choices [confirm] saves are made against (BUT-2483 D3). Without it no
  /// dish gets a choice.
  MealAllergenScope? _scope;

  /// The week as loaded, which [confirm]'s choices compare against: only a
  /// dish placed in this session gets one.
  WeeklyMenuPlan? _loaded;

  late final _choices = WeekEntryChoices(
    recipeFor: _recipeFor,
    scopeFor: (_) => _scope,
  );

  Recipe? _recipeFor(String recipeId) {
    for (final item in _items) {
      if (item.recipe.id == recipeId) return item.recipe;
    }
    return _recipeById?.call(recipeId);
  }

  Future<MealAllergenScope?> _scopeFor(WeeklyMenuPlan plan) async {
    final resolve = _allergenScope;
    if (resolve == null || !_allergenScopeOn()) return null;
    return resolve(plan);
  }

  /// A dislike is not a safety control, so a read that throws means none
  /// rather than a failed week load.
  Future<Map<String, Set<String>>> _readDislikesOrNone() async {
    try {
      return await _readDislikes();
    } catch (e) {
      AppLogger.warning('Meal dislikes unreadable (${e.runtimeType})');
      return const {};
    }
  }

  late final List<MenuPlacementItem> _itemsView = List.unmodifiable(_items);
  int? _selectedIndex;

  MenuPlacementViewModel({
    required WeeklyMenuPlanService service,
    required Map<String, List<Recipe>> generated,
    required DateTime weekStart,
    ParsedMenuRequest? parsedRequest,
    this.startFromEmptyWeek = false,
    Future<Map<String, Set<String>>> Function()? readDislikes,
    Future<MealAllergenScope> Function(WeeklyMenuPlan plan)? allergenScope,
    bool Function()? allergenScopeOn,
    Recipe? Function(String recipeId)? recipeById,
  }) : _service = service,
       _recipeById = recipeById,
       _readDislikes =
           readDislikes ??
           MealDislikesResolver(householdLinksFromLocator()).readDislikes,
       _allergenScope = allergenScope,
       _allergenScopeOn = allergenScopeOn ?? _never,
       _parsedRequest = parsedRequest,
       _originalWeekStart = IsoWeekUtils.weekStartOf(weekStart) {
    _items = [
      for (final entry in generated.entries)
        for (final recipe in entry.value)
          MenuPlacementItem(
            mealType: entry.key,
            slot: mapMealTypeToSlot(entry.key),
            recipe: recipe,
          ),
    ];
  }

  static bool _never() => false;

  final Recipe? Function(String recipeId)? _recipeById;

  /// What a dish already in the week is called: the recipe's current title
  /// when it is loaded, the same rule the calendar uses.
  String entryTitle(WeeklyMenuPlanEntry entry) =>
      entry.titleFor(_recipeById?.call(entry.recipeId));

  WeeklyMenuPlan? get plan => _plan;
  List<MenuPlacementItem> get items => _itemsView;

  /// Falls back to the ORIGINAL week, not the requested one, unlike the
  /// calendar's `currentWeekStart` (BUT-1939). Deliberate: a placement session
  /// targets exactly one week, its retry is `init()` which reloads that same
  /// original week, and `confirm()` saves `_plan`'s own `weekStartDate` — so
  /// this getter never decides where a write lands.
  DateTime get weekStart => _plan?.weekStartDate ?? _originalWeekStart;

  MenuPlacementItem? get selectedItem =>
      _selectedIndex == null ? null : _items[_selectedIndex!];
  int? get selectedIndex => _selectedIndex;

  int get placedCount => _items.where((i) => i.isPlaced).length;
  int get totalCount => _items.length;
  bool get allPlaced => placedCount == totalCount;
  bool get hasPlacements => placedCount > 0;

  bool get canNavigateWeeks => !startFromEmptyWeek;

  Future<void> init() => _loadWeek(_originalWeekStart);

  /// Week navigation mirrors the BUT-999 picker contract: a placement
  /// session targets exactly one week (single batched save), so moving to
  /// another week resets every placement. Date-component arithmetic — not
  /// `Duration(days: 7)` — so the shift survives DST transitions (a 168h
  /// add across the autumn fall-back lands on Sunday 23:00 of the SAME
  /// week and the navigation would silently no-op).
  Future<void> nextWeek() => _loadWeek(_shiftWeeks(weekStart, 1));

  Future<void> previousWeek() => _loadWeek(_shiftWeeks(weekStart, -1));

  static DateTime _shiftWeeks(DateTime weekStart, int weeks) =>
      DateTime(weekStart.year, weekStart.month, weekStart.day + 7 * weeks);

  Future<void> _loadWeek(DateTime target) async {
    final normalized = IsoWeekUtils.weekStartOf(target);
    if (!canNavigateWeeks && normalized != _originalWeekStart) return;
    await executeAsyncVoid(
      () async {
        final (dislikes, read) = await (
          _readDislikesOrNone(),
          _service.readWeek(normalized),
        ).wait;
        if (isDisposed) return;
        _dislikesByMember = dislikes;
        if (read.readFailed) {
          // BUT-1939. A failed read arrives from `getWeek` as an EMPTY plan.
          _plan = null;
          _readFailed = true;
          setError(weeklyPlanReadFailedMessage);
          notifyListeners();
          return;
        }
        _readFailed = false;
        var fetched = read.plan;
        // The redo base only applies to the week the redo was started for.
        if (startFromEmptyWeek && normalized == _originalWeekStart) {
          fetched = fetched.copyWith(entries: const []);
        }
        final scope = await _scopeFor(fetched);
        if (isDisposed) return;
        _scope = scope;
        _loaded = fetched;
        _plan = fetched;
        for (final item in _items) {
          item.placedEntryId = null;
        }
        _selectedIndex = _firstUnplacedIndex();
        notifyListeners();
      },
      errorPrefix: AppLocale.current.weeklyMenuLoadError,
    );
  }

  /// Tray-card tap: select an unplaced item; un-place a placed one (its
  /// grid entry is removed and the item becomes the selection again), so an
  /// accidental placement is one tap to undo.
  void tapItem(int index) {
    final current = _plan;
    if (current == null) return;
    final item = _items[index];
    if (item.isPlaced) {
      _plan = _service.removeEntry(plan: current, entryId: item.placedEntryId!);
      item.placedEntryId = null;
      _selectedIndex = index;
    } else {
      _selectedIndex = _selectedIndex == index ? null : index;
    }
    notifyListeners();
  }

  /// Whether [entryId] was placed during this session (renders the NY badge
  /// and makes the cell tappable to un-place).
  bool isSessionEntry(String entryId) =>
      _items.any((i) => i.placedEntryId == entryId);

  /// Grid-cell tap on a session-placed entry: un-place it and make its item
  /// the selection again.
  void unplaceEntry(String entryId) {
    final index = _items.indexWhere((i) => i.placedEntryId == entryId);
    if (index != -1) tapItem(index);
  }

  /// Whether (day, slot) can receive the currently selected item.
  bool isEligible(DayOfWeek day, MealSlot slot) {
    final item = selectedItem;
    final current = _plan;
    if (item == null || current == null || slot != item.slot) return false;
    return slot.isMulti || !current.isOccupied(day, slot);
  }

  /// Place the selected item on [day] (slot is implied by the item).
  /// Auto-advances the selection to the next unplaced item.
  void placeSelectedAt(DayOfWeek day) {
    final item = selectedItem;
    final current = _plan;
    if (item == null || current == null || !isEligible(day, item.slot)) return;
    final updated = _service.addEntry(
      plan: current,
      day: day,
      slot: item.slot,
      recipe: item.recipe,
    );
    // addEntry appends the new entry last — for multi slots earlier entries
    // at the same cell survive, so "last at the cell" is always ours.
    item.placedEntryId = updated.entriesAt(day, item.slot).last.id;
    _plan = updated;
    _selectedIndex = _firstUnplacedIndex();
    notifyListeners();
  }

  /// "Placera resten automatiskt": run the today-anchored distribution on
  /// the unplaced items only, layered on top of the manual placements.
  /// Returns the number of recipes that did not fit (overflow).
  int placeRemainingAutomatically() {
    final current = _plan;
    if (current == null) return 0;
    final remaining = <String, List<Recipe>>{};
    final unplaced = _items.where((i) => !i.isPlaced).toList();
    for (final item in unplaced) {
      (remaining[item.mealType] ??= []).add(item.recipe);
    }
    if (remaining.isEmpty) return 0;

    final beforeIds = current.entries.map((e) => e.id).toSet();
    final result = _service.distributeFromGeneratedMenu(
      generated: remaining,
      weekStart: weekStart,
      existing: current,
      now: clock.now(),
      dayPins: _parsedRequest?.dayPins ?? const [],
      dinnerDays: _parsedRequest?.dinnerDays,
      dislikes: _dislikesByMember.isEmpty
          ? null
          : MealDislikes(dislikesByMember: _dislikesByMember, plan: current),
      allowedAt: _scope?.safeAt,
    );

    // Map each new entry back to the item it placed: first unclaimed
    // unplaced item with the same recipe AND slot — recipeId alone would
    // cross-wire a recipe generated under two meal types (un-placing the
    // lunch card would then remove the dinner cell).
    final newEntries = result.plan.entries.where(
      (e) => !beforeIds.contains(e.id),
    );
    for (final entry in newEntries) {
      for (final item in unplaced) {
        if (!item.isPlaced &&
            item.recipe.id == entry.recipeId &&
            item.slot == entry.slot) {
          item.placedEntryId = entry.id;
          break;
        }
      }
    }
    _plan = result.plan;
    _selectedIndex = _firstUnplacedIndex();
    notifyListeners();
    return result.overflow.length;
  }

  /// Persist the working plan — exactly one save for the whole session.
  /// Returns the save result on success, null on failure / no placements.
  Future<PlacementSaveResult?> confirm() async {
    if (_readFailed) {
      setError(weeklyPlanReadFailedMessage);
      return null;
    }
    final working = _plan;
    if (working == null || !hasPlacements) return null;
    // BUT-2215: the week menu adopts the returned plan and builds its next
    // edit on it, so it must carry the revision that was saved.
    final current = _choices.apply(working, _loaded).nextRevision();
    final ok = await executeAsyncVoid(
      () => _service.saveRevisionQueued(current),
      errorPrefix: AppLocale.current.weeklyMenuSaveError,
    );
    if (!ok) return null;
    return (
      placed: placedCount,
      plan: current,
      sessionEntryIds: {
        for (final item in _items)
          if (item.placedEntryId != null) item.placedEntryId!,
      },
    );
  }

  int? _firstUnplacedIndex() {
    final idx = _items.indexWhere((i) => !i.isPlaced);
    return idx == -1 ? null : idx;
  }
}
