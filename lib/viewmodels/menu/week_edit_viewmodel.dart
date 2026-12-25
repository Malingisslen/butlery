// The "Vad vill du ändra?" search field at the top of the Kalender week
// (V-53, Malin 2026-12-19). One field state per open week menu; created by
// the field's own State, like `MenuWishesViewModel`, not registered in DI.
//
// API for lib/widgets/menu/week_edit/:
//   WeekEditViewModel.offersField(plan, now)  show the field at all (dishes
//       on the week, week not passed). Kalender only, adults only, never on
//       a live menu: the widget decides those from its context.
//   submit(text)   read the text and show a preview; nothing is written.
//   preview        the card: SwapPreview, NoMatchPreview, RemovePreview,
//       CountPreview, AvoidPreview, QuestionPreview, EmptyDayPreview,
//       OneAtATimePreview, NotUnderstoodPreview (week_edit_preview_types).
//   isReading      true while the lexicon loads on the first submit.
//   selected / selectedCandidate / select(i)   the dish a swap would use.
//   showsOthers / toggleOthers()   "Visa andra" / "Dölj andra".
//   needsManualAddCheck   the chosen dish has no verdict yet; run
//       `confirmManualAdd(context, [selectedCandidate!.recipe])` first.
//   apply()        Byt / Byt ändå / Ta bort / Ändra; returns a
//       WeekEditApplied for the snackbar and its Ångra, null when nothing
//       was saved (the week view model shows the error).
//   undo(applied)  the Ångra write. On a household week wrap it in
//       `undoOrOffer(old: applied.old, asLeft: applied.leftAsIs, ...)`;
//       a CountApplied has no `old`, so a refused Ångra shows
//       `menuUndoWeekChanged` without a button.
//   answerQuestion(yes:)   "Ja" swaps the week's dishes with the suggested
//       allergen one at a time, or reads the text again with the suggested
//       diet; "Nej" shows NotUnderstoodPreview.
//   avoidQueue     during "utan X" swaps: the AvoidPreview list and the
//       place in it (position/total); skipQueued() moves on.
//   showsListBand / hideListBand()   "Inköpslistan räknar om" after a
//       change while the week is on a shopping list; hide it when the
//       snackbar closes.
//   dismiss()      close the card.

import 'dart:async';
import 'dart:math';

import 'package:clock/clock.dart';

import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/models/menu/week_edit_request.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/menu/parser/week_edit_reader.dart';
import 'package:butlery/services/menu/parser/wish_slips.dart';
import 'package:butlery/services/menu/week_wish.dart';
import 'package:butlery/services/menu/week_wishes.dart';
import 'package:butlery/services/menu_service.dart';
import 'package:butlery/services/search/wish_text.dart';
import 'package:butlery/services/tagging/swapped_dish.dart';
import 'package:butlery/viewmodels/base_viewmodel.dart';
import 'package:butlery/viewmodels/menu/meal_allergen_scope.dart';
import 'package:butlery/viewmodels/menu/week_edit_applied.dart';
import 'package:butlery/viewmodels/menu/week_edit_preview.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';

export 'package:butlery/viewmodels/menu/week_edit_applied.dart';
export 'package:butlery/viewmodels/menu/week_edit_preview.dart';

class WeekEditViewModel extends BaseViewModel {
  WeekEditViewModel({
    required WeeklyMenuPlanViewModel week,
    Future<Lexicon?> Function()? loadLexicon,
    List<Recipe> Function()? recipes,
    MealAllergenScope? Function()? scope,
    Random Function(int seed)? random,
    WeekWishes? wishes,
  }) : _week = week,
       _loadLexicon =
           loadLexicon ??
           (() => ServiceLocator.get<MenuService>().loadLexicon()),
       _recipes = recipes ?? (() => week.weekLibrary),
       _scope = scope ?? (() => week.allergenScopeNow),
       _wishes = wishes ?? ServiceLocator.tryGet<WeekWishes>(),
       _random = random ?? Random.new {
    _week.addListener(_onWeekChanged);
  }

  final WeeklyMenuPlanViewModel _week;
  final Future<Lexicon?> Function() _loadLexicon;
  final List<Recipe> Function() _recipes;
  final MealAllergenScope? Function() _scope;
  final Random Function(int seed) _random;
  final WeekWishes? _wishes;
  WeekWish _wish = WeekWish.none;
  DateTime? _wishWeek;

  /// Whether the field is offered for [plan]: it has dishes and its week has
  /// not passed. The field never adds dishes, so an empty week has none.
  static bool offersField(WeeklyMenuPlan? plan, DateTime now) {
    if (plan == null || plan.entries.isEmpty) return false;
    final weekEnd = plan.weekStartDate.add(const Duration(days: 7));
    return now.isBefore(weekEnd);
  }

  WeekEditRequest? _request;
  WeekEditPreview? _preview;
  WeekEditPreview? get preview => _preview;

  bool _reading = false;
  bool get isReading => _reading;

  int _selected = 0;
  int get selected => _selected;

  bool _showsOthers = false;
  bool get showsOthers => _showsOthers;

  bool _listBand = false;
  bool get showsListBand => _listBand;

  // The suggestions of one request stay the same while the week redraws;
  // a new submit draws new ones.
  int _seed = 0;
  int _submits = 0;
  bool _applying = false;
  WeeklyMenuPlan? _builtFor;
  bool _builtWithScope = false;

  AvoidPreview? _avoidList;
  List<SwapRequest> _queue = const [];
  int _queueIndex = 0;

  WeekEditAvoidQueue? get avoidQueue {
    final list = _avoidList;
    if (list == null || _queueIndex >= _queue.length) return null;
    return WeekEditAvoidQueue(
      list: list,
      position: _queueIndex + 1,
      total: _queue.length,
    );
  }

  SwapCandidate? get selectedCandidate {
    final candidates = switch (_preview) {
      SwapPreview(:final candidates) => candidates,
      _ => const <SwapCandidate>[],
    };
    if (candidates.isEmpty) return null;
    return candidates[_selected < candidates.length ? _selected : 0];
  }

  bool get needsManualAddCheck => !(selectedCandidate?.judged ?? true);

  String _text = '';

  Future<void> submit(String text) async {
    _text = text;
    final submit = ++_submits;
    _clearQueue();
    if (text.trim().isEmpty) {
      _reading = false;
      _show(null);
      return;
    }
    _reading = true;
    notifyListeners();
    final lexicon = await _lexicon();
    await _readWish();
    if (isDisposed || submit != _submits) return;
    _reading = false;
    _seed = submit;
    _show(WeekEditReader.read(text, lexicon, isOwnTitle: _isOwnTitle));
  }

  bool _isOwnTitle(String dish) {
    String words(String text) =>
        WishText.tokens(text).map(WishText.fold).join(' ');
    final typed = words(dish);
    return typed.isNotEmpty && _recipes().any((r) => words(r.title) == typed);
  }

  Future<void> _readWish() async {
    final week = _week.plan?.weekStartDate;
    final wish = week == null ? null : await _wishes?.of(week);
    _wish = wish ?? WeekWish.none;
    _wishWeek = week;
  }

  // The week on screen is another one: no card until its own wish is read.
  Future<void> _followToWeek() async {
    final submit = _submits;
    _preview = null;
    notifyListeners();
    await _readWish();
    if (isDisposed || submit != _submits) return;
    _builtFor = null;
    _onWeekChanged();
  }

  // Without the Firestore overlay the code lexicon reads the sentence, as
  // the wish field does.
  Future<Lexicon> _lexicon() async {
    try {
      final loaded = await _loadLexicon();
      if (loaded != null) return loaded;
    } catch (e) {
      AppLogger.warning('Week edit: lexicon unreadable (${e.runtimeType})');
    }
    return const CodeLexiconProvider().load();
  }

  void dismiss() {
    _submits++;
    _reading = false;
    _clearQueue();
    _show(null);
  }

  void select(int index) {
    if (index == _selected) return;
    _selected = index;
    notifyListeners();
  }

  void toggleOthers() {
    _showsOthers = !_showsOthers;
    notifyListeners();
  }

  void answerQuestion({required bool yes}) {
    final preview = _preview;
    if (preview is! QuestionPreview) return;
    final AllergyDoubt(
      suggestedAllergen: allergen,
      suggestedDiet: diet,
      :phrase,
    ) = preview.doubt;
    if (yes && diet != null) {
      final slip = WishSlip(typed: phrase, read: diet);
      unawaited(submit(WishSlips.asDemand(_text, slip)));
      return;
    }
    if (!yes || allergen == null) {
      _show(const NotUnderstood());
      return;
    }
    _show(AvoidRequest({allergen}));
  }

  void skipQueued() {
    if (avoidQueue == null) return;
    _queueIndex++;
    _showQueued();
  }

  void hideListBand() {
    if (!_listBand) return;
    _listBand = false;
    notifyListeners();
  }

  Future<WeekEditApplied?> apply() async {
    final preview = _preview;
    if (_applying) return null;
    _applying = true;
    try {
      final applied = switch (preview) {
        SwapPreview(:final entry) => await _applySwap(entry),
        RemovePreview(:final entry) => await _applyRemove(entry),
        CountPreview(:final day, :final slot, :final before, :final after) =>
          await _week.setEaterCount(day, slot, after)
              ? CountApplied(day: day, slot: slot, before: before, after: after)
              : null,
        _ => null,
      };
      if (applied == null) return null;
      if (isDisposed) return applied;
      _listBand = _week.weekIsOnShoppingList;
      if (avoidQueue != null) {
        _queueIndex++;
        _showQueued();
      } else {
        _show(null);
      }
      return applied;
    } finally {
      _applying = false;
    }
  }

  Future<SwapApplied?> _applySwap(WeeklyMenuPlanEntry entry) async {
    final to = selectedCandidate?.recipe;
    if (to == null) return null;
    final ok = await _week.replaceEntryRecipe(
      entryId: entry.id,
      recipeId: to.id,
      recipeTitle: to.title,
    );
    return ok ? SwapApplied(old: entry, to: to) : null;
  }

  Future<RemoveApplied?> _applyRemove(WeeklyMenuPlanEntry entry) async {
    final boxes = _week.boxesMadeFrom(entry);
    final ok = await _week.removeEntry(entry.id);
    return ok ? RemoveApplied(old: entry, boxes: boxes) : null;
  }

  /// Ångra: true when the week was written back.
  Future<bool> undo(WeekEditApplied applied) => switch (applied) {
    SwapApplied(:final old) => _week.replaceEntryRecipe(
      entryId: old.id,
      recipeId: old.recipeId,
      recipeTitle: old.recipeTitle,
      recipeImageUrl: old.recipeImageUrl,
      variants: old.variants,
    ),
    RemoveApplied(:final old, :final boxes) => _week.restoreEntry(
      old,
      lunchboxes: boxes,
    ),
    CountApplied(:final day, :final slot, :final before) => _week.setEaterCount(
      day,
      slot,
      before,
    ),
  };

  void _show(WeekEditRequest? request) {
    _request = request;
    _selected = 0;
    _showsOthers = false;
    if (request is AvoidRequest) {
      _startQueue(request);
      return;
    }
    if (request case SwapRequest(:final week?)) {
      _startQueue(week, last: request);
      return;
    }
    _preview = request == null ? null : _build(request);
    notifyListeners();
  }

  WeekEditPreview? _build(WeekEditRequest request) {
    final plan = _week.plan;
    if (plan == null) return null;
    final scope = _scope();
    _builtFor = plan;
    _builtWithScope = scope != null;
    return WeekEditPreviewer.build(
      request: request,
      plan: plan,
      recipes: _recipes(),
      recipeFor: _week.resolveForNavigation,
      scope: scope,
      now: clock.now(),
      wish: _wish,
      random: _random(_seed),
    );
  }

  // "Utan nötter" and "Ja": the dishes that contain it first, then those not
  // checked for it, each offered as a swap of its own (Malin 2026-12-19).
  // [last] is the swap the same sentence asks for. It comes last, since its
  // "Jag hittar ingen rätt" card starts the field over.
  void _startQueue(AvoidRequest request, {SwapRequest? last}) {
    final plan = _week.plan;
    if (plan == null) {
      _preview = null;
      notifyListeners();
      return;
    }
    // Holds for the week's later swaps too, also when no dish has to go now.
    // Foods are kept apart from the wishes: a week keeps few of those, and
    // "utan löken" must not push out "utan nötter".
    final AvoidRequest(:allergens, :remembered) = request;
    if (allergens.isNotEmpty || remembered.isNotEmpty) {
      unawaited(
        _wishes?.record(
          plan.weekStartDate,
          allergens.isEmpty ? '' : 'utan ${allergens.join(', ')}',
          adds: true,
          undoable: false,
          foods: remembered,
        ),
      );
    }
    final list = WeekEditPreviewer.avoid(
      plan,
      request,
      _week.resolveForNavigation,
    );
    if (list is! AvoidPreview) {
      _preview = list;
      _builtFor = plan;
      notifyListeners();
      return;
    }
    _avoidList = list;
    final swapped = last == null ? null : plan.entryAt(last.day, last.slot)?.id;
    _queue = [
      for (final e in [...list.containing, ...list.unchecked])
        if (e.id != swapped)
          SwapRequest(
            day: e.day,
            slot: e.slot,
            want: request.wantInstead,
            unreadWords: request.instead.unreadWords,
            dishText: request.instead.text,
            entryId: e.id,
          ),
      ?last,
    ];
    _queueIndex = 0;
    _showQueued();
  }

  void _showQueued() {
    final list = _avoidList;
    if (list == null) return;
    final plan = _week.plan;
    _selected = 0;
    _showsOthers = false;
    while (_queueIndex < _queue.length && plan != null) {
      final next = _queue[_queueIndex];
      final id = next.entryId;
      if (id == null || plan.entries.any((e) => e.id == id)) {
        _request = next;
        _preview = _build(next);
        // "Tisdag har ingen middag" has nothing to skip.
        if (_preview is EmptyDayPreview) _clearQueue();
        notifyListeners();
        return;
      }
      _queueIndex++;
    }
    // Done, or nothing to swap: the list as the week is now.
    _request = list.request;
    _preview = plan == null
        ? null
        : WeekEditPreviewer.avoid(
            plan,
            list.request,
            _week.resolveForNavigation,
          );
    _clearQueue();
    notifyListeners();
  }

  void _clearQueue() {
    _avoidList = null;
    _queue = const [];
    _queueIndex = 0;
  }

  // Another device, a household member or the calendar changed the week:
  // the card shows what a tap would do to the week as it is now.
  void _onWeekChanged() {
    final request = _request;
    if (isDisposed || _applying || request == null) return;
    // The list "utan X" gives also changes when a swap on a dish has been read
    // (BUT-2488), which is no change of the week.
    final swapMayBeRead =
        request is AvoidRequest &&
        (_week.plan?.entries.any((e) => SwappedDish.hasSwap(e.variants)) ??
            false);
    if (!swapMayBeRead &&
        identical(_week.plan, _builtFor) &&
        (_scope() != null) == _builtWithScope) {
      return;
    }
    if (request is AvoidRequest) {
      final plan = _week.plan;
      _preview = plan == null
          ? null
          : WeekEditPreviewer.avoid(
              plan,
              request,
              _week.resolveForNavigation,
            );
      _builtFor = plan;
      notifyListeners();
      return;
    }
    final week = _week.plan?.weekStartDate;
    if (week != null && week != _wishWeek) {
      unawaited(_followToWeek());
      return;
    }
    final keep = _selected;
    _preview = _build(request);
    final count = switch (_preview) {
      SwapPreview(:final candidates) => candidates.length,
      _ => 0,
    };
    _selected = keep < count ? keep : 0;
    notifyListeners();
  }

  @override
  void dispose() {
    _week.removeListener(_onWeekChanged);
    super.dispose();
  }
}
