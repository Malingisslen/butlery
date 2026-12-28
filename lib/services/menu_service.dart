/// Menu generation service using Swedish natural language parsing.
///
/// Parses requests like "3 middagar, 2 luncher" and randomly selects
/// matching recipes from the user's collection. NOT AI/LLM-based.
/// Supports weighted selection (recency, season boost, cuisine diversity).
library;

import 'package:clock/clock.dart';
import 'dart:math';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:butlery/models/menu/menu_week_pass.dart';
import 'package:butlery/models/menu/menu_week_scope.dart';
import 'package:butlery/models/menu/novelty_wish.dart';
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/models/menu/thrift_wish.dart';
import 'package:butlery/models/menu/recurring_day_rule.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/core/base/base_service.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/services/menu/ingredient_exclusion.dart';
import 'package:butlery/services/menu/menu_allergen_trust.dart';
import 'package:butlery/services/menu/meal_slot_mapper.dart';
import 'package:butlery/services/menu/menu_draw.dart';
import 'package:butlery/services/menu/menu_scoring.dart';
import 'package:butlery/services/menu/protein_category.dart';
import 'package:butlery/services/menu/recurring_rule_pins.dart';
import 'package:butlery/services/menu/usual_week.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/menu/parser/menu_constraint_parser.dart';
import 'package:butlery/services/menu/parser/trailing_allergy.dart';
import 'package:butlery/services/tagging/allergen_verdict.dart';
import 'package:butlery/services/tagging/config/cuisine_config.dart';
import 'package:butlery/services/tagging/household_choice_verdict.dart';

/// BUT-2483: the dishes a suggestion took only because a choice line ("smör
/// eller margarin") frees them, and the week wish's allergens they were
/// taken against.
typedef ChoiceAdmitted = ({Set<String> recipeIds, Set<String> wishAllergens});

class MenuService extends BaseService {
  MenuService({
    LexiconProvider? lexiconProvider,
    Random? random,
    List<RecurringDayRule> Function()? recurringRules,
    Set<int> Function()? usualDinnerDays,
    bool Function()? readsLeftovers,
    bool Function()? readsParties,
    bool Function()? readsWeeks,
  }) : _lexiconProvider = lexiconProvider,
       _random = random ?? Random(),
       _recurringRules = recurringRules,
       _usualDinnerDays = usualDinnerDays,
       _readsLeftovers = readsLeftovers,
       _readsParties = readsParties,
       _readsWeeks = readsWeeks;

  final LexiconProvider? _lexiconProvider;

  /// The signed-in user's saved weekly rules (BUT-2490), read at each parse
  /// so a rule saved a second ago counts. Null or throwing means none.
  final List<RecurringDayRule> Function()? _recurringRules;

  List<RecurringDayRule> _rulesNow() =>
      _orElse(_recurringRules, const [], 'Recurring day rules');

  static T _orElse<T>(T Function()? read, T fallback, String what) {
    try {
      return read?.call() ?? fallback;
    } catch (e) {
      AppLogger.warning('$what skipped (${e.runtimeType})');
      return fallback;
    }
  }

  /// The ISO weekdays of the usual week that get a middag (meny-inkop 3d).
  /// Null means every day.
  final Set<int> Function()? _usualDinnerDays;

  /// Whether a wish may ask for leftovers as middag (BUT-2540).
  final bool Function()? _readsLeftovers;

  /// Whether a wish may ask for a party (BUT-2546).
  final bool Function()? _readsParties;

  /// Whether a wish may ask for two weeks (BUT-2548).
  final bool Function()? _readsWeeks;

  /// Null in a test double that does not say.
  bool? get readsWeeks => _orElse(_readsWeeks, false, 'Week words');

  ParsedMenuRequest _parse(String input, Lexicon lexicon) =>
      MenuConstraintParser.parse(
        input,
        lexicon,
        readsLeftovers: _orElse(_readsLeftovers, false, 'Leftover words'),
        readsParties: _orElse(_readsParties, false, 'Party words'),
        readsWeeks: readsWeeks ?? false,
      );

  Set<int> _dinnerDaysNow() =>
      _orElse(_usualDinnerDays, _everyDay, 'Usual week');

  static const Set<int> _everyDay = {1, 2, 3, 4, 5, 6, 7};

  // The usual week goes first: a fixed middag day on a day without middag
  // this week gets no pin.
  ParsedMenuRequest _withRules(
    ParsedMenuRequest parsed,
    MenuWeekScope? s,
    Lexicon lexicon,
  ) => RecurringRulePins.merge(
    UsualWeek.apply(
      parsed,
      s?.dinnerDays ?? _dinnerDaysNow(),
      todayWeekday: s?.fromWeekday ?? clock.now().weekday,
    ),
    _rulesNow(),
    lexicon,
  );
  Lexicon? _cachedLexicon;

  /// RNG for weighted recipe selection. Injectable + seedable so tests can make
  /// the probabilistic weighting deterministic instead of asserting on flaky
  /// statistical thresholds: the season-boost test flaked at n=1000 because the
  /// boost vs no-boost distributions overlap at ~4σ (got 549 vs a >550 floor) —
  /// a fixed seed removes the flake without weakening the check.
  final Random _random;

  @override
  String get serviceName => 'MenuService';

  /// The merged lexicon this service parses wishes with, from the same
  /// session cache, so the week's "Vad vill du ändra?" field reads words
  /// exactly as the wish field does and adds no read once either has loaded
  /// it. Null when no lexicon provider is wired.
  Future<Lexicon?> loadLexicon() => _loadLexicon();

  Future<Lexicon?> _loadLexicon() async {
    if (_cachedLexicon != null) return _cachedLexicon;
    if (_lexiconProvider == null) return null;
    final loaded = await _lexiconProvider.load();
    // An incomplete lexicon (Firestore overrides unreadable) serves this call
    // only; keeping it would pin the code defaults for the whole session.
    if (loaded.isComplete) _cachedLexicon = loaded;
    return loaded;
  }

  /// How many soft wishes of the last generation found no recipe and were
  /// filled from the unconstrained pool instead (BUT-2523).
  int? lastSoftFallbackCount = 0;

  /// What the last wish said about cooked and uncooked dishes (BUT-2537).
  NoveltyWish? lastNovelty = NoveltyWish.none;

  /// What the last wish said about cheap dishes (BUT-2495).
  ThriftWish? lastThrift = ThriftWish.none;

  /// The dishes the last generation took for saved weekly rules (BUT-2490).
  /// The wish did not ask for them, so they do not count toward it.
  Set<String>? lastRuleDishIds = const {};

  /// What the last generation let past the week's wish only because a
  /// choice frees it ([MenuWeekScope.choiceAllergens]); null when that
  /// generation did not ask for it.
  ChoiceAdmitted? lastChoiceAdmitted;

  /// The prompt goes through the deterministic constraint parser (BUT-359).
  /// Returns empty map if no lexicon is available or the parser finds nothing.
  ///
  /// [onlyMeal] draws that meal's part of the wish alone, so dishes drawn for
  /// the others never use up the week's room for brand new ones.
  Future<Map<String, List<Recipe>>> generateMenuFromPrompt(
    String input,
    List<Recipe> allRecipes, {
    Set<String> recentlyUsedRecipeIds = const {},
    MenuScoringContext scoringContext = MenuScoringContext.empty,
    MenuWeekScope? scope,
    String? onlyMeal,
  }) async {
    final outcome = await _generateFromPrompt(
      input,
      allRecipes,
      recentlyUsedRecipeIds,
      scoringContext,
      applyRules: true,
      scope: scope,
      onlyMeal: onlyMeal,
    );
    _lastUnmatchedRuleIds = outcome.unmatchedRuleIds;
    lastRulesLostToDiet = outcome.lostToDiet;
    return outcome.menu;
  }

  /// Those of [lastUnmatchedRuleIds] the week's diet is the reason for.
  RulesLostToDiet? lastRulesLostToDiet;

  List<String> _lastUnmatchedRuleIds = const [];

  /// The saved rules (BUT-2490) the last [generateMenuFromPrompt] found no
  /// recipe for, by id, so the week menu can say which fixed day it skipped.
  List<String> get lastUnmatchedRuleIds => _lastUnmatchedRuleIds;

  /// [generateMenuFromPrompt] without the user's saved weekly rules: a live
  /// menu other people share is not theirs to steer.
  Future<Map<String, List<Recipe>>> generateMenuFromPromptWithoutRules(
    String input,
    List<Recipe> allRecipes, {
    Set<String> recentlyUsedRecipeIds = const {},
    MenuScoringContext scoringContext = MenuScoringContext.empty,
    String? onlyMeal,
  }) async => (await _generateFromPrompt(
    input,
    allRecipes,
    recentlyUsedRecipeIds,
    scoringContext,
    applyRules: false,
    onlyMeal: onlyMeal,
  )).menu;

  Future<MenuGenerationOutcome> _generateFromPrompt(
    String input,
    List<Recipe> allRecipes,
    Set<String> recentlyUsedRecipeIds,
    MenuScoringContext scoringContext, {
    required bool applyRules,
    MenuWeekScope? scope,
    String? onlyMeal,
  }) async {
    lastSoftFallbackCount = 0;
    lastNovelty = NoveltyWish.none;
    lastThrift = ThriftWish.none;
    lastRuleDishIds = const {};
    lastChoiceAdmitted = null;
    final lexicon = await _loadLexicon();
    if (lexicon == null) return MenuGenerationOutcome.empty;
    final parsed = _withDinnersIfNoneAsked(
      _parse(input, lexicon),
      usualWeek: applyRules,
      scope: scope,
    );
    if (parsed.isEmpty) return MenuGenerationOutcome.empty;
    lastNovelty = parsed.novelty;
    lastThrift = parsed.thrift;
    final unmatched = [
      if (applyRules) ...RecurringRulePins.unreadableIds(_rulesNow(), lexicon),
    ];
    final request = applyRules ? _withRules(parsed, scope, lexicon) : parsed;
    final menu = await _generateGuarded(
      onlyMeal == null ? request : request.onlyMeal(onlyMeal),
      scope?.poolOf(allRecipes) ?? allRecipes,
      recentlyUsedRecipeIds,
      scoringContext.within(scope),
      unmatched,
      choiceAllergens: scope?.choiceAllergens,
    );
    final taken = {
      ...?scope?.excludeRecipeIds,
      for (final dishes in menu.values)
        for (final r in dishes) r.id,
    };
    return MenuGenerationOutcome(
      menu: menu,
      unmatchedRuleIds: List.unmodifiable({...unmatched}),
      lostToDiet: RecurringRulePins.lostToDiet(
        unmatched,
        request.dayPins,
        {...request.globalDietaryRequire, ...?scope?.wishDiets},
        allRecipes.where((r) => !taken.contains(r.id)),
      ),
    );
  }

  /// Returns the last parsed request for the given prompt, or null if no
  /// lexicon is available. Used by the ViewModel to expose the extraction
  /// trace to the chip strip UI, and to place the generated week: it carries
  /// the saved rules' pins as generation did, so the two agree.
  Future<ParsedMenuRequest?> parsePrompt(
    String input, {
    MenuWeekScope? scope,
  }) async {
    final lexicon = await _loadLexicon();
    if (lexicon == null) return null;
    return _withRules(
      _withDinnersIfNoneAsked(
        _parse(input, lexicon),
        usualWeek: true,
        scope: scope,
      ),
      scope,
      lexicon,
    );
  }

  /// Tracked allergens that [input] explicitly attributes to the user
  /// themselves (`"inga nötter, jag är allergisk"`, `"I am allergic to
  /// peanuts"`), never to someone else (`"Lisa är allergisk"`).
  Future<Set<String>> selfAllergensFor(String input) async {
    final lexicon = await _loadLexicon();
    if (lexicon == null) return const {};
    final parsed = _parse(input, lexicon);
    return selfAllergensToOffer(input, parsed, lexicon);
  }

  // Generation and [parsePrompt] both go through this, so the chips and the
  // placement count the same dishes the menu was made with. A live menu
  // others share is not steered by this user's usual week.
  ParsedMenuRequest _withDinnersIfNoneAsked(
    ParsedMenuRequest parsed, {
    required bool usualWeek,
    MenuWeekScope? scope,
  }) => UsualWeek.withDinnersIfNoneAsked(
    parsed.forPass(scope?.pass),
    scope?.dinnerDays ?? (usualWeek ? _dinnerDaysNow() : _everyDay),
    todayWeekday: scope?.fromWeekday ?? clock.now().weekday,
  );

  /// Test-only view of the rating ceiling, so the personalisation-signal
  /// ceilings can be asserted to stay below it.
  @visibleForTesting
  static double get debugMaxRatingBoost => MenuDraw.maxRatingBoost;

  /// Test-only access to the draw's weight, so the rating boost (BUT-1319) and
  /// recent-use decay (BUT-1318) can be asserted on the weight math directly
  /// instead of through the random draw.
  @visibleForTesting
  static double debugRecipeWeight(
    Recipe recipe, {
    required String seasonTag,
    Set<String> recentlyUsedIds = const {},
    MenuScoringContext context = MenuScoringContext.empty,
  }) => MenuDraw.weightOf(
    recipe,
    seasonTag: seasonTag,
    recentlyUsedIds: recentlyUsedIds,
    context: context,
  );

  /// Selects recipes from [allRecipes] matching the structured constraints
  /// in [parsed]. Return shape is the same `Map<mealType, List<Recipe>>` as
  /// [generateMenuFromPrompt] so the weekly-plan distribution layer is
  /// untouched.
  Future<Map<String, List<Recipe>>> generateMenuFromParsedRequest(
    ParsedMenuRequest parsed,
    List<Recipe> allRecipes, {
    Set<String> recentlyUsedRecipeIds = const {},
    MenuScoringContext scoringContext = MenuScoringContext.empty,
  }) => _generateGuarded(
    parsed,
    allRecipes,
    recentlyUsedRecipeIds,
    scoringContext,
    null,
  );

  Future<Map<String, List<Recipe>>> _generateGuarded(
    ParsedMenuRequest parsed,
    List<Recipe> allRecipes,
    Set<String> recentlyUsedRecipeIds,
    MenuScoringContext scoringContext,
    List<String>? unmatchedRuleIds, {
    Set<String>? choiceAllergens,
  }) async {
    lastSoftFallbackCount = 0;
    lastChoiceAdmitted = null;
    return await executeServiceOperation(
          () async => _generateFromParsedInternal(
            parsed,
            allRecipes,
            recentlyUsedRecipeIds,
            scoringContext,
            unmatchedRuleIds,
            choiceAllergens,
          ),
          operationName: 'Generate menu from parsed request',
          defaultValue: <String, List<Recipe>>{},
          requiresAuth: false,
        ) ??
        <String, List<Recipe>>{};
  }

  Map<String, List<Recipe>> _generateFromParsedInternal(
    ParsedMenuRequest parsed,
    List<Recipe> allRecipes,
    Set<String> recentlyUsedRecipeIds,
    MenuScoringContext scoringContext,
    List<String>? unmatchedRuleIds,
    Set<String>? choiceAllergens,
  ) {
    final byChoice = <String>{};
    final globallyOk = allRecipes
        .where(
          (r) => _passesGlobals(
            r,
            parsed,
            choiceAllergens: choiceAllergens,
            byChoice: byChoice,
          ),
        )
        .toList();
    if (choiceAllergens != null) {
      lastChoiceAdmitted = (
        recipeIds: byChoice,
        wishAllergens: parsed.globalAllergenAvoid,
      );
    }

    if (globallyOk.length < allRecipes.length) {
      AppLogger.debug(
        'MenuService: ${allRecipes.length - globallyOk.length} recipes '
        'filtered by global constraints '
        '(${allRecipes.length} total → ${globallyOk.length} remaining)',
      );
    }

    // Only a meal that got a dish has a key: an empty list reads as a menu,
    // and the user is never told that nothing matched (BUT-2553).
    final result = <String, List<Recipe>>{};
    final ruleDishIds = <String>{};
    final usedIds = <String>{};
    // One draw for the whole suggestion, so the days' dishes, every meal and
    // the swaps for variety share the same limit on brand new dishes.
    final draw = MenuDraw(
      random: _random,
      recentlyUsedIds: recentlyUsedRecipeIds,
      context: scoringContext,
      wish: parsed.novelty,
    );

    // Day pins land first (so tacofredag wins over generic selection).
    for (final pin in parsed.dayPins) {
      var pool = globallyOk
          .where(
            (r) =>
                fitsMealSlot(r.mealType, pin.mealType) &&
                _matchesConstraint(r, pin.constraint) &&
                !usedIds.contains(r.id),
          )
          .toList();
      if (pool.isEmpty && pin.constraint.isSoft) {
        pool = _standInsFor(pin.constraint, parsed, [
          for (final r in globallyOk)
            if (fitsMealSlot(r.mealType, pin.mealType) &&
                !usedIds.contains(r.id))
              r,
        ]);
        if (pool.isNotEmpty) {
          lastSoftFallbackCount = (lastSoftFallbackCount ?? 0) + 1;
        }
      }
      if (pin.holdsSlot) pool = [];
      if (pool.isEmpty) {
        if (pin.fromRule && pin.ruleId != null) {
          unmatchedRuleIds?.add(pin.ruleId!);
        }
        continue;
      }
      if (pin.fromRule) {
        // A rule asks for the same kind of dish every week, so a dish from
        // this or last week's plan, or the other week of a wish for two, is
        // left out while another one fits.
        final fresh = pool
            .where(
              (r) =>
                  !recentlyUsedRecipeIds.contains(r.id) &&
                  !scoringContext.repeatRecipeIds.contains(r.id),
            )
            .toList();
        if (fresh.isNotEmpty) pool = fresh;
      }
      final pick = draw.select(
        pool,
        1,
        cheap: parsed.cheapWeek || pin.constraint.cheap,
      );
      for (final r in pick) {
        usedIds.add(r.id);
        if (pin.fromRule) ruleDishIds.add(r.id);
        (result[pin.mealType] ??= []).add(r);
      }
    }

    lastRuleDishIds = Set.unmodifiable(ruleDishIds);

    for (final slot in parsed.slotRequests) {
      final slotPool = globallyOk
          .where(
            (r) =>
                fitsMealSlot(r.mealType, slot.mealType) &&
                !usedIds.contains(r.id),
          )
          .toList();

      if (slotPool.length < slot.totalCount) {
        final mealDist = <String, int>{};
        for (final r in globallyOk) {
          final mt = menuMealKey(r.mealType);
          mealDist[mt] = (mealDist[mt] ?? 0) + 1;
        }
        AppLogger.warning(
          'MenuService: Only ${slotPool.length} recipes match '
          '"${slot.mealType}" but ${slot.totalCount} requested. '
          'Available mealTypes: $mealDist',
        );
      }

      final picksOf = <int, List<Recipe>>{};
      final pickedFor = <String, RecipeConstraint>{};
      // Dishes with a demand of their own are drawn before the cheap ones,
      // which any dish can stand in for.
      for (final (i, sub) in [
        ...slot.subRequests.indexed.where((s) => !s.$2.cheap),
        ...slot.subRequests.indexed.where((s) => s.$2.cheap),
      ]) {
        final cheap = parsed.cheapWeek || sub.cheap;
        final subPool = slotPool
            .where((r) => _matchesConstraint(r, sub) && !usedIds.contains(r.id))
            .toList();
        var selected = draw.select(subPool, sub.count, cheap: cheap);
        // A wish with too few dishes is filled up with dishes that meet only
        // what was demanded.
        if (selected.length < sub.count && sub.isSoft) {
          final wished = {for (final r in selected) r.id};
          final standIns = draw.select(
            _standInsFor(sub, parsed, [
              for (final r in slotPool)
                if (!usedIds.contains(r.id) && !wished.contains(r.id)) r,
            ]),
            sub.count - selected.length,
            cheap: cheap,
          );
          if (selected.isEmpty && standIns.isNotEmpty) {
            lastSoftFallbackCount = (lastSoftFallbackCount ?? 0) + 1;
          }
          selected = [...selected, ...standIns];
        }
        for (final r in selected) {
          usedIds.add(r.id);
          pickedFor[r.id] = sub;
        }
        picksOf[i] = selected;
      }

      final diversified = draw.diversify(
        [for (final (i, _) in slot.subRequests.indexed) ...?picksOf[i]],
        slotPool,
        usedIds: usedIds,
        // A swap for variety keeps what the swapped-out dish was chosen for:
        // "5 nötfria middagar max 30 min" stays both after the swap. A soft
        // wish's stand-in is held to what was demanded.
        keepsDemands: (outgoing, candidate) {
          final sub = pickedFor[outgoing.id];
          if (sub == null) return true;
          return _matchesConstraint(outgoing, sub)
              ? _matchesConstraint(candidate, sub)
              : _matchesConstraint(candidate, sub.demanded);
        },
      );
      for (final r in diversified) {
        usedIds.add(r.id);
      }
      if (diversified.isEmpty) continue;
      (result[slot.mealType] ??= []).addAll(diversified);
    }

    return result;
  }

  /// The dishes of [pool] that may stand in for a soft [wish]: those that meet
  /// what was demanded, which holds every allergen of the wish.
  static List<Recipe> _standInsFor(
    RecipeConstraint wish,
    ParsedMenuRequest parsed,
    List<Recipe> pool,
  ) => [
    for (final r in pool)
      if (_matchesConstraint(r, wish.demanded) &&
          _allTrustedFree(r, const [], parsed.globalDietaryRequire))
        r,
  ];

  /// [choiceAllergens] non-null lets a tagged dish past the wish's
  /// allergens through [_wishFreeWithChoice]; its id then goes in
  /// [byChoice].
  static bool _passesGlobals(
    Recipe r,
    ParsedMenuRequest p, {
    Set<String>? choiceAllergens,
    Set<String>? byChoice,
  }) {
    if (p.globalAllergenAvoid.isEmpty &&
        p.globalDietaryRequire.isEmpty &&
        p.globalExcludedTags.isEmpty) {
      return true;
    }
    final tr = r.tagResult;
    var chosen = false;
    if (p.globalAllergenAvoid.isNotEmpty || p.globalDietaryRequire.isNotEmpty) {
      if (tr == null) {
        // No tag data = include (can't determine) — EXCEPT when a manual
        // override says CONTAINS: a human correction can exist on an
        // untagged recipe and must still exclude it (BUT-1464 review M1) —
        // or when a baked-in part is missing (BUT-2519).
        if (r.hasMissingParts) return false;
        for (final a in p.globalAllergenAvoid) {
          final status = MenuAllergenTrust.effectiveAllergenStatus(r, a);
          if (status == TriState.contains) return false;
        }
        for (final d in p.globalDietaryRequire) {
          final status = MenuAllergenTrust.effectiveDietaryStatus(r, d);
          if (status == TriState.contains) return false;
        }
      } else if (!_allTrustedFree(
        r,
        p.globalAllergenAvoid,
        p.globalDietaryRequire,
      )) {
        // BUT-1464: trust-guarded reads — manual overrides win, stale FREE is
        // not trusted for an explicit "utan X" prompt constraint. Shared with
        // the per-slot filter via _allTrustedFree so the two never diverge.
        if (choiceAllergens == null ||
            !_wishFreeWithChoice(r, p, choiceAllergens)) {
          return false;
        }
        chosen = true;
      }
    }
    // Tag + ingredient exclusion (doesn't require tagResult)
    if (p.globalExcludedTags.isNotEmpty) {
      if (tr != null && p.globalExcludedTags.any(tr.tags.contains)) {
        return false;
      }
      for (final word in p.globalExcludedTags) {
        if (IngredientExclusion.recipeContainsWord(r, word)) return false;
      }
    }
    if (chosen) byChoice?.add(r.id);
    return true;
  }

  /// BUT-2483: whether [r] meets the wish's allergens once its choice lines
  /// are counted: one read over [household] and the wish together
  /// ([AllergenVerdict.forHousehold]) calls every wish allergen [r] is not
  /// trusted free of "fritt med val", and calls nothing CONTAINS. The
  /// wish's diets must all be trusted free; a per-dish demand never comes
  /// here.
  static bool _wishFreeWithChoice(
    Recipe r,
    ParsedMenuRequest p,
    Set<String> household,
  ) {
    if (!_allTrustedFree(r, const [], p.globalDietaryRequire)) return false;
    final verdict = AllergenVerdict.forHousehold(
      r,
      allergens: {...household, ...p.globalAllergenAvoid},
      diets: const {},
    );
    for (final a in p.globalAllergenAvoid) {
      if (MenuAllergenTrust.effectiveAllergenStatus(r, a) == TriState.free) {
        continue;
      }
      if (verdict.allergens[a]?.verdict != ChoiceVerdict.freeWithChoice) {
        return false;
      }
    }
    return !verdict.allergens.values.any(
      (v) => v.verdict == ChoiceVerdict.contains,
    );
  }

  /// BUT-1466/1464: true iff every listed allergen/dietary key resolves to a
  /// TRUSTED FREE via [MenuAllergenTrust] — manual overrides win and a stale/
  /// low-coverage auto-FREE is downgraded to UNKNOWN. Works on untagged recipes
  /// too: a null tagResult reads as UNKNOWN unless a manual override says
  /// otherwise, so an untagged recipe qualifies only when a human marked it
  /// free. Shared by [_passesGlobals] and [_matchesConstraint] so the global
  /// and per-slot filters never disagree on what counts as safe.
  static bool _allTrustedFree(
    Recipe r,
    Iterable<String> allergenKeys,
    Iterable<String> dietaryKeys,
  ) {
    for (final a in allergenKeys) {
      if (MenuAllergenTrust.effectiveAllergenStatus(r, a) != TriState.free) {
        return false;
      }
    }
    for (final d in dietaryKeys) {
      if (MenuAllergenTrust.effectiveDietaryStatus(r, d) != TriState.free) {
        return false;
      }
    }
    return true;
  }

  /// Whether [r] meets [c], with the same trust-guarded reads generation
  /// uses. Placement asks it to find a saved rule's dish (BUT-2490).
  static bool matchesConstraint(Recipe r, RecipeConstraint c) =>
      _matchesConstraint(r, c);

  /// Whether [r] passes what [p] says about every dish of the week, as
  /// generation reads it.
  static bool passesWeekWide(Recipe r, ParsedMenuRequest p) =>
      _passesGlobals(r, p);

  static bool _matchesConstraint(Recipe r, RecipeConstraint c) {
    if (c.isUnconstrained) return true;
    final tr = r.tagResult;
    // BUT-1466: trust-guarded allergen/dietary reads via _allTrustedFree.
    // Do NOT early-return on tr == null — MenuAllergenTrust honours a manual
    // "utan X" override even on an untagged recipe, so a human-marked-free
    // untagged recipe must still qualify (it was previously wrongly excluded).
    // Untagged with no override reads UNKNOWN → not free → excluded (safe).
    if (!_allTrustedFree(r, c.allergenFree, c.dietaryFree)) return false;

    // The remaining checks read the auto tagResult; an untagged recipe can't
    // satisfy a positive tag/cuisine requirement, but a pure allergen/dietary/
    // time constraint it now can.
    if (c.requiredTags.isNotEmpty &&
        (tr == null || !tr.hasAllTags(c.requiredTags))) {
      return false;
    }
    // An untagged recipe can't be proven free of an excluded tag, so exclude
    // it from a "utan X" slot (conservative — a "no grytor" slot must not
    // surface a recipe that might be a gryta). Only allergen/dietary/time
    // constraints newly match untagged recipes (via a manual override); the
    // tag-based checks stay strict as they were before BUT-1466.
    if (c.excludedTags.isNotEmpty &&
        (tr == null || c.excludedTags.any(tr.tags.contains))) {
      return false;
    }
    if (c.requiredCuisines.isNotEmpty) {
      final cuisine = CuisineConfig.extractCuisineTag(r);
      if (cuisine == null || !c.requiredCuisines.contains(cuisine)) {
        return false;
      }
    }
    if (c.maxTimeMinutes != null) {
      final t = r.core.timeMinutes;
      if (t == null || t > c.maxTimeMinutes!) return false;
    }
    if (c.proteinCategory != null &&
        ProteinCategory.categoryOf(r) != c.proteinCategory) {
      return false;
    }
    return true;
  }
}
