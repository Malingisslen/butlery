// lib/viewmodels/cooking_mode_viewmodel.dart

import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';
import 'package:butlery/services/cooking/active_allergens.dart';
import 'package:butlery/services/cooking/shown_swaps.dart';
import 'package:butlery/services/menu/entry_choices.dart';
import 'package:butlery/services/menu/guest_dish_verdict.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/guest_needs.dart';
import 'package:butlery/models/recipe/batch_size.dart';
import 'package:butlery/models/recipe/ingredient_display_row.dart';
import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/viewmodels/cooking/cooking_analytics.dart';
import 'package:butlery/viewmodels/cooking/cooking_portion_rows.dart';
import 'package:butlery/viewmodels/cooking/portion_lines.dart';
import 'package:butlery/viewmodels/menu/household_choice_sources.dart';
import 'package:butlery/services/unified/operations/cooking/cooking_session_module.dart';
import 'package:butlery/services/tagging/swapped_rows.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/widgets/common/input/portion_scaler_logic.dart';
import 'package:butlery/services/persistence_service.dart';
import 'package:butlery/utils/step_quantity_matcher.dart';
import 'package:butlery/core/providers/application_provider.dart';

/// ViewModel for cooking mode — manages portion scaling, step tracking, and font scale.
class CookingModeViewModel extends ChangeNotifier {
  /// The saved recipe: what an edit writes to. What is cooked is [_cooked].
  Recipe _recipe;
  Recipe get recipe => _recipe;

  final List<EntryVariant> _weekVariants;

  final GuestNeeds? _guestNeeds;

  /// Party guest allergen/diet keys on this dish, empty outside a party.
  Set<String> get guestNeedsKeys => _guestNeeds?.keys ?? const {};

  /// What the dish is to the party's guests; null when nothing is to be said.
  GuestDishVerdict? get guestVerdict =>
      GuestDishVerdict.of(_recipe, _guestNeeds, shown: _weekVariants);

  /// Explicitly supplied household allergens (tests/callers), or null when
  /// read from the signed-in profile and [HouseholdChoiceSources].
  final UserAllergenPreferences? _explicitHouseholdAllergens;

  /// Household allergens loaded from [HouseholdChoiceSources] (diner profiles
  /// and valid shares); cached in memory across views.
  UserAllergenPreferences? _householdFromSources;

  /// Own allergen preferences last seen on [_userService], so late profile
  /// loads refresh the banner without redundant notifications.
  UserAllergenPreferences? _ownAllergens;

  bool _disposed = false;

  /// Active household allergen/diet set (own + diner profiles + valid shares),
  /// or null when none are tracked. Reused by long-press/voice substitutions
  /// and the top household allergen notice without extra Firestore reads.
  UserAllergenPreferences? get householdAllergens {
    final explicit = _explicitHouseholdAllergens;
    if (explicit != null) {
      return explicit.trackedAllergens.isEmpty &&
              explicit.trackedDietary.isEmpty
          ? null
          : explicit;
    }
    final merged = mergeActiveAllergens(
      own: _ownAllergens,
      household: _householdFromSources,
    );
    return merged.trackedAllergens.isEmpty && merged.trackedDietary.isEmpty
        ? null
        : merged;
  }

  /// What the dish as cooked (respecting week choices and swaps) is to the
  /// household's tracked allergens; null when everything is known free or
  /// already resolved by the dish's active week choice/swap.
  HouseholdCookingVerdict? get householdVerdict {
    final allergens = householdAllergens?.trackedAllergens;
    if (allergens == null || allergens.isEmpty) return null;
    return HouseholdCookingVerdict.of(
      _recipe,
      allergens: allergens,
      variants: _weekVariants,
    );
  }

  /// [recipe] with the week dish's swapped rows in place, worked out again
  /// whenever the recipe changes. Never saved.
  late Recipe _cooked = SwappedRows.shown(_recipe, _weekVariants);

  /// Whether the line at [index] is swapped in the week's dish, so changing
  /// the recipe there would not change what is cooked.
  bool isSwappedForWeek(int index) =>
      SwappedRows.read(_recipe, _weekVariants).rows.containsKey(index) ||
      SwappedRows.portionsIn(
        _recipe,
        _weekVariants,
      ).any((v) => v.ingredientIndex == index);

  /// Every swap, those on one person's portion included.
  List<ShownSwap> get allSwaps => ShownSwaps.all(_recipe, _weekVariants);

  /// The rows written once for each portion's food, at [currentPortions].
  Map<int, List<PortionLine>> get portionLines => _portionLines;
  late Map<int, List<PortionLine>> _portionLines;

  /// The week dish's swaps, by the row each one stands on.
  Map<int, ShownSwap> get swapsByRow => {
    for (final swap in ShownSwaps.of(_recipe, _weekVariants)) swap.index: swap,
  };

  /// The alternative the week chose on a line that offers one, by row.
  Map<int, String> get weekPicks =>
      EntryChoices.picksToCook(_cooked, _weekVariants);

  /// Which steps name a swapped food or a week's chosen alternative.
  ({List<List<ShownSwap>> bySteps, List<ShownSwap> unplaced}) get stepSwaps =>
      ShownSwaps.inSteps(
        instructions,
        ShownSwaps.all(_recipe, _weekVariants, includeChoices: true),
      );

  late int _currentPortions;
  BatchSize _batch = BatchSize.one;
  late List<String> _scaledIngredients;
  // Cached section-grouped rows, rebuilt only when the scaled lines change
  // (ctor + updatePortions) so build() stays allocation-free per frame.
  late List<IngredientDisplayRow> _ingredientRows;
  // BUT-1601: rebuilt with the rows so the amounts in the steps follow the
  // servings stepper.
  late List<List<StepQuantityMark>> _stepQuantities;
  int _currentStepIndex = 0;

  // BUT-802 HIGH-PA4: per-session analytics state. `_sessionId` is generated
  // on the first `onEnter()` so two cooking screens for the same recipe get
  // distinct funnel IDs. `_sessionStartedAt` powers `duration_sec` on
  // completed/abandoned. `_stepsViewed` tracks distinct steps reached (set,
  // not counter) so revisits don't inflate the metric.
  String? _sessionId;
  DateTime? _sessionStartedAt;
  final Set<int> _stepsViewed = <int>{0};

  static const _fontScaleKey = 'butlery_cooking_font_scale';
  static const List<double> fontScaleOptions = [1.0, 1.25, 1.5];
  double _fontScale = 1.0;
  double get fontScale => _fontScale;

  // BUT-1515: UserService reference kept so the boot-race listener can be
  // removed on dispose. `_manualPortionOverride` latches once the user scales
  // by hand so a late profile-load re-apply never clobbers their choice.
  OwnProfileReader? _userService;
  bool _manualPortionOverride = false;

  // BUT-1613: when cooking mode is opened from a planned weekly-menu meal, the
  // number of members present for that (day, slot) — the effective serving
  // size for this meal. It overrides the household-size default at construction
  // and latches `_presenceSourced` so the boot-race re-apply can't pull a
  // "cook for 3 tonight" back to the whole household when the profile loads
  // late. Null when opened outside the weekly menu → household default, exactly
  // as before.
  final int? presentServings;
  bool _presenceSourced = false;

  CookingModeViewModel({
    required Recipe recipe,
    List<EntryVariant> weekVariants = const [],
    GuestNeeds? guestNeeds,
    UserAllergenPreferences? householdAllergens,
    this.presentServings,
    int? chosenPortions,
    BatchSize batch = BatchSize.one,
    int initialStepIndex = 0,
  }) : _recipe = recipe,
       _weekVariants = weekVariants,
       _guestNeeds = guestNeeds,
       _explicitHouseholdAllergens = householdAllergens {
    if (initialStepIndex > 0 && initialStepIndex < totalSteps) {
      _currentStepIndex = initialStepIndex;
      _maxVisitedIndex = initialStepIndex;
      _stepsViewed.add(initialStepIndex);
    }
    // BUT-1322/BUT-1613: open pre-scaled to the sharpest target available. The
    // recipe's own portions stay the scaling BASE; the manual scaler
    // (updatePortions) is the explicit override. Target priority (each clamped
    // to [minPortions, maxPortions]): the count picked by hand on the recipe
    // page > this meal's present count > household
    // default > the recipe's own portions (no scaling).
    // Guard (review): only auto-apply when the recipe declares a REAL portion
    // count (> 0). A null/0-portions recipe has no meaningful base — scaling
    // "from 1" would multiply the printed amounts, and scaling from 0 is a
    // no-op that would desync the portion header from the (unscaled) amounts.
    final base = recipe.portions;
    final canScale = base != null && base > 0;
    final chosen = canScale ? _clampPortions(chosenPortions) : null;
    final present = canScale && chosen == null
        ? _clampPortions(presentServings)
        : null;
    final household = (canScale && chosen == null && present == null)
        ? _resolveHouseholdDefault()
        : null;
    _presenceSourced = present != null;
    _manualPortionOverride = chosen != null;
    _currentPortions = chosen ?? present ?? household ?? base ?? 1;

    if (chosen != null) {
      // Not logged: the recipe page logged the choice when it was made.
      _scaledIngredients = PortionScalerLogic.scaleEntries(
        _cooked.structuredIngredients,
        base!,
        chosen,
        false,
      );
    } else if (canScale && _currentPortions != base) {
      _scaledIngredients = _scaleTo(
        base,
        _currentPortions,
        present != null ? 'present_count' : 'household_default',
      );
    } else if (!canScale && batch != BatchSize.one) {
      _batch = batch;
      _scaledIngredients = PortionScalerLogic.scaleEntriesByFactor(
        _cooked.structuredIngredients,
        batch.factor,
        false,
      );
    } else {
      _scaledIngredients = List.from(_cooked.ingredients);
    }
    // PR #211: build the section-grouped rows from the FINAL scaled list
    // (after any pre-scaling above).
    _rebuildIngredientRows();
    _loadFontScale();

    // BUT-1515: on a cold deep-link the profile can still be loading when this
    // VM is constructed, so _resolveHouseholdDefault() returned null above and
    // we fell back to the recipe's own portions. Watch UserService and re-apply
    // the household default once the profile loads — unless a present count
    // already set the target (the sharper signal, which must stick).
    try {
      _userService = ServiceLocator.tryGet<OwnProfileReader>();
      _ownAllergens = _userService?.currentUserProfile?.allergenPreferences;
      _userService?.addListener(_onUserServiceChanged);
    } catch (_) {}

    if (_explicitHouseholdAllergens == null) {
      _loadHouseholdAllergens();
    }
  }

  void _loadHouseholdAllergens() {
    try {
      final sources = ServiceLocator.tryGet<HouseholdChoiceSources>();
      if (sources == null) return;
      _householdFromSources = sources.latestActive?.avoided;
      if (sources.hasFreshActive) return;
      unawaited(
        sources.ensureActive(includeNames: false).then((snapshot) {
          if (_disposed || snapshot == null) return;
          final next = snapshot.avoided;
          if (next == _householdFromSources) return;
          _householdFromSources = next;
          notifyListeners();
        }),
      );
    } catch (_) {}
  }

  /// Takes over the saved recipe after an ingredient was swapped or restored
  /// while cooking, at the portion count already chosen.
  void replaceRecipe(Recipe updated) {
    _recipe = updated;
    _cooked = SwappedRows.shown(updated, _weekVariants);
    final base = updated.portions;
    _scaledIngredients = base != null && base > 0 && base != _currentPortions
        ? PortionScalerLogic.scaleEntries(
            _cooked.structuredIngredients,
            base,
            _currentPortions,
            false,
          )
        : PortionScalerLogic.scaleEntriesByFactor(
            _cooked.structuredIngredients,
            canScalePortions ? 1.0 : _batch.factor,
            false,
          );
    _rebuildIngredientRows();
    notifyListeners();
  }

  /// BUT-1515: re-apply the household-size default after the user profile
  /// finishes loading (boot race). A manual override OR a present-count target
  /// (BUT-1613) always wins, and the null/0-portions guard is preserved.
  /// Idempotent — a no-op once the state already matches, so unrelated
  /// UserService notifications (online status, FCM token, allergen prefs)
  /// don't re-scale or re-log.
  void _onUserServiceChanged() {
    var changed = false;
    if (_explicitHouseholdAllergens == null) {
      final nextOwn = _userService?.currentUserProfile?.allergenPreferences;
      if (nextOwn != _ownAllergens) {
        _ownAllergens = nextOwn;
        changed = true;
      }
    }
    if (!_manualPortionOverride && !_presenceSourced) {
      final declared = recipe.portions;
      if (declared != null && declared > 0) {
        final household = _resolveHouseholdDefault();
        if (household != null && household != _currentPortions) {
          _currentPortions = household;
          _scaledIngredients = _scaleTo(
            declared,
            household,
            'household_default',
          );
          _rebuildIngredientRows();
          changed = true;
        }
      }
    }
    if (changed) notifyListeners();
  }

  /// BUT-1613: scale [recipe]'s ingredients from its declared [base] portions to
  /// [target] and log the [source]. The single scale-and-log step shared by the
  /// three portion sources (present count, household default, boot-race
  /// re-apply) so it isn't triplicated. The caller owns `_currentPortions`, the
  /// row rebuild, and notify.
  List<String> _scaleTo(int base, int target, String source) {
    final scaled = PortionScalerLogic.scaleEntries(
      _cooked.structuredIngredients,
      base,
      target,
      false,
    );
    logCookingScaling(recipe.id, source, base, target);
    return scaled;
  }

  void _rebuildIngredientRows() {
    _ingredientRows = IngredientDisplayRow.build(
      _cooked.structuredIngredients,
      _scaledIngredients,
    );
    _portionLines = PortionLines.of(
      _recipe,
      _weekVariants,
      portions: _currentPortions,
    );
    _stepQuantities = StepQuantityMatcher.matchAll(
      recipe.instructions,
      _cooked.structuredIngredients,
      stepAmountLines(
        _cooked.structuredIngredients,
        _scaledIngredients,
        _portionLines,
      ),
    );
  }

  /// BUT-1322: household-size default from the user profile. `tryGet` keeps
  /// construction safe when UserService isn't registered (tests, degraded
  /// boot); out-of-range values fall back to null (→ recipe's own portions).
  int? _resolveHouseholdDefault() {
    try {
      return _clampPortions(
        ServiceLocator.tryGet<OwnProfileReader>()
            ?.currentUserProfile
            ?.householdSize,
      );
    } catch (_) {
      return null;
    }
  }

  /// BUT-1613: a portion target is honored only when it's a real count inside
  /// the cooking-mode scaling range; anything else → null (fall through to the
  /// next-priority source).
  int? _clampPortions(int? value) {
    if (value == null || value < minPortions || value > maxPortions) {
      return null;
    }
    return value;
  }

  Future<void> _loadFontScale() async {
    try {
      final persistence = ServiceLocator.get<PersistenceService>();
      final saved = await persistence.getInt(_fontScaleKey);
      if (saved != null && saved >= 0 && saved < fontScaleOptions.length) {
        _fontScale = fontScaleOptions[saved];
        notifyListeners();
      }
    } catch (_) {}
  }

  void setFontScaleIndex(int index) {
    if (index < 0 || index >= fontScaleOptions.length) return;
    _fontScale = fontScaleOptions[index];
    notifyListeners();
    try {
      ServiceLocator.get<PersistenceService>().setInt(_fontScaleKey, index);
    } catch (_) {}
  }

  int get currentPortions => _currentPortions;
  int get originalPortions => recipe.portions ?? 1;

  /// Whether the recipe names a portion count to scale from (R-43).
  bool get canScalePortions => (recipe.portions ?? 0) > 0;

  /// The chosen amount of a recipe without portions.
  BatchSize get batch => _batch;

  void updateBatch(BatchSize batch) {
    if (canScalePortions || batch == _batch) return;
    _batch = batch;
    _scaledIngredients = PortionScalerLogic.scaleEntriesByFactor(
      _cooked.structuredIngredients,
      batch.factor,
      false,
    );
    _rebuildIngredientRows();
    notifyListeners();
  }

  double get scaleFactor =>
      originalPortions > 0 ? _currentPortions / originalPortions : 1.0;
  List<String> get scaledIngredients => _scaledIngredients;

  /// Section-grouped rows for rendering (headings + lines). Flat (all lines,
  /// no headings) for recipes without sections.
  List<IngredientDisplayRow> get ingredientRows => _ingredientRows;

  List<String> get instructions => recipe.instructions;

  /// The heading step [index] sits under (BUT-2518), or null.
  String? stepSection(int index) {
    final sections = recipe.core.alignedInstructionSections;
    if (sections == null || index < 0 || index >= sections.length) return null;
    return RecipeIngredient.normalizeSection(sections[index]);
  }

  /// BUT-1601: per step, where it names an ingredient and that ingredient's
  /// scaled amount. Index-aligned with [instructions], which stay verbatim.
  List<List<StepQuantityMark>> get stepQuantities => _stepQuantities;
  String get title => recipe.title;

  /// Moves to a step remembered from an earlier session, only while the cook
  /// has not yet left the first step of this one.
  void restoreStep(int index) {
    if (_currentStepIndex != 0 || _maxVisitedIndex != 0) return;
    if (index <= 0 || index >= totalSteps) return;
    _currentStepIndex = index;
    _maxVisitedIndex = index;
    _stepsViewed.add(index);
    notifyListeners();
  }

  int get currentStepIndex => _currentStepIndex;
  int get totalSteps => recipe.instructions.length;
  bool get hasNextStep => _currentStepIndex < totalSteps - 1;
  bool get hasPreviousStep => _currentStepIndex > 0;

  /// A recipe without steps opens an empty state and is not a cooking
  /// session: no forced rotation, no kept-awake screen, no "lagar just nu"
  /// signal.
  bool get hasSteps => totalSteps > 0;

  /// The last step is on screen, where "Klart" replaces "Nästa steg"
  bool get isOnLastStep => hasSteps && _currentStepIndex == totalSteps - 1;

  /// The furthest step the user has reached (0-based). Going back does not
  /// lower it.
  int get maxVisitedIndex => _maxVisitedIndex;
  int _maxVisitedIndex = 0;

  void _recordVisit() {
    if (_currentStepIndex > _maxVisitedIndex) {
      _maxVisitedIndex = _currentStepIndex;
    }
  }

  void nextStep() {
    if (!hasNextStep) return;
    final from = _currentStepIndex;
    _currentStepIndex++;
    _stepsViewed.add(_currentStepIndex);
    _recordVisit();
    notifyListeners();
    _broadcastStep();
    logCookingStep(recipe.id, _sessionId, from, _currentStepIndex);
  }

  void previousStep() {
    if (!hasPreviousStep) return;
    final from = _currentStepIndex;
    _currentStepIndex--;
    _stepsViewed.add(_currentStepIndex);
    _recordVisit();
    notifyListeners();
    _broadcastStep();
    logCookingStep(recipe.id, _sessionId, from, _currentStepIndex);
  }

  void goToStep(int index) {
    if (index < 0 || index >= totalSteps) return;
    if (index == _currentStepIndex) return;
    final from = _currentStepIndex;
    _currentStepIndex = index;
    _stepsViewed.add(_currentStepIndex);
    _recordVisit();
    notifyListeners();
    _broadcastStep();
    logCookingStep(recipe.id, _sessionId, from, _currentStepIndex);
  }

  /// Tell the presence module about the current step. The module debounces
  /// internally, so rapid taps only hit RTDB once.
  void _broadcastStep() {
    try {
      final module = ServiceLocator.tryGet<CookingSessionModule>();
      if (module == null) return;
      // `currentStep` broadcast as 1-based to match human-readable subtitle
      // ("steg 3 av 7"); internal _currentStepIndex stays 0-based.
      module.updateStep(
        currentStep: _currentStepIndex + 1,
        totalSteps: totalSteps,
      );
    } catch (e) {
      AppLogger.warning('Cooking session step broadcast failed: $e');
    }
  }

  static const int minPortions = 1;
  static const int maxPortions = 50;

  /// BUT-1322: manual-override analytics fires once per cooking session so
  /// household-default vs override usage stays a per-open signal, not a
  /// tap-counter.
  bool _manualOverrideLogged = false;

  void updatePortions(int newPortions) {
    if (!canScalePortions) return;
    if (newPortions < minPortions || newPortions > maxPortions) return;
    if (newPortions == _currentPortions) return;

    // BUT-1515: latch the override so a late profile-load re-apply can't
    // overwrite the user's hand-scaled choice.
    _manualPortionOverride = true;

    if (!_manualOverrideLogged) {
      _manualOverrideLogged = true;
      logCookingScaling(
        recipe.id,
        'manual_override',
        _currentPortions,
        newPortions,
      );
    }

    _currentPortions = newPortions;
    // BUT-444: structured-first scaling (persisted amounts; per-entry
    // string fallback for legacy recipes).
    _scaledIngredients = PortionScalerLogic.scaleEntries(
      _cooked.structuredIngredients,
      originalPortions,
      _currentPortions,
      false,
    );
    _rebuildIngredientRows();
    notifyListeners();
  }

  // Called from the view's initState. Broadcasts a live session to every
  // FriendCategory the user is a member of. Failures are swallowed — a
  // dropped broadcast must never interrupt the cook.
  Future<void> onEnter() async {
    // A recipe without steps is not cooking: announcing it would be a signal
    // about something that is not happening.
    if (!hasSteps) return;
    // BUT-802 HIGH-PA4: generate session id + fire `cooking_session_started`.
    // Guarded against double-call so a re-entered widget tree doesn't restart
    // the funnel mid-cook.
    if (_sessionId == null) {
      _sessionId = const Uuid().v4();
      _sessionStartedAt = clock.now();
      logCookingStarted(recipe.id, _sessionId!);
    }

    try {
      final module = ServiceLocator.tryGet<CookingSessionModule>();
      await module?.startSession(recipe);
    } catch (e) {
      AppLogger.warning('Cooking session onEnter broadcast failed: $e');
    }
  }

  // Called from the view's dispose. Clears the broadcast from every group;
  // safe to call if no session was ever started (module handles the no-op
  // path). The module's endSession() also cancels its pending step-debounce
  // timer, so no viewmodel-side cleanup is needed here.
  Future<void> onExit() async {
    // BUT-802 HIGH-PA4: fire completed/abandoned based on whether the user
    // reached the last step. The viewmodel can be torn down without onEnter
    // ever firing (rare — e.g. immediate back navigation), so guard on
    // `_sessionId` to avoid emitting an orphan event.
    final sid = _sessionId;
    final startedAt = _sessionStartedAt;
    if (sid != null && startedAt != null) {
      logCookingEnded(
        recipeId: recipe.id,
        sessionId: sid,
        durationSec: clock.now().difference(startedAt).inSeconds,
        completed: _currentStepIndex == totalSteps - 1,
        stepsViewed: _stepsViewed.length,
        lastStep: _currentStepIndex,
      );
      _sessionId = null;
      _sessionStartedAt = null;
    }

    try {
      final module = ServiceLocator.tryGet<CookingSessionModule>();
      await module?.endSession();
    } catch (e) {
      AppLogger.warning('Cooking session onExit cleanup failed: $e');
    }
  }

  @override
  void dispose() {
    _disposed = true;
    // BUT-1515: drop the boot-race listener before tearing down.
    _userService?.removeListener(_onUserServiceChanged);
    super.dispose();
  }
}
