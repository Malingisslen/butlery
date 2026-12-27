// BUT-2490: saved weekly rules ("Fasta dagar") — the merge into a parsed
// prompt, generation and placement. The model has its own test.
import 'dart:math';

import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/menu_week_scope.dart';
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/models/menu/recurring_day_rule.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/menu/parser/menu_constraint_parser.dart';
import 'package:butlery/services/menu/recurring_rule_pins.dart';
import 'package:butlery/services/menu/usual_week.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/menu_service.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;
import 'package:butlery/services/user_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../test_support/base_unit_test.dart';

class _MockRepo extends Mock implements WeeklyMenuPlanRepository {}

class _MockUserService extends Mock implements UserService {}

Recipe _dish(
  String id,
  Set<String> tags, {
  int? minutes = 45,
  Map<String, TriState> allergens = const {},
  Map<String, TriState> diets = const {},
}) {
  final base = RecipeFactory.build(
    id: id,
    title: id,
    mealType: 'middag',
    timeMinutes: minutes,
  );
  return Recipe(
    core: base.core.copyWith(
      tagResult: TagResult(
        tags: tags,
        allergenStatus: allergens,
        dietaryStatus: diets,
        coverage: 1.0,
        generatedAt: DateTime(2026, 4, 1),
        generatorVersion: kTagGeneratorVersion,
      ),
    ),
    type: base.type,
  );
}

RecurringDayRule _fishMonday({bool paused = false}) => RecurringDayRule(
  day: DayOfWeek.mon,
  meal: MealSlot.middag,
  text: 'Fisk',
  paused: paused,
);

RecurringDayRule _rule(DayOfWeek day, MealSlot meal, String text) =>
    RecurringDayRule(day: day, meal: meal, text: text);

DayPin _pinFor(
  RecurringDayRule rule, {
  Set<String> tags = const {'fisk'},
  Set<String> allergenFree = const {},
  bool holdsSlot = false,
}) => DayPin(
  weekdayIndex: rule.day.isoWeekday,
  mealType: rule.meal.name,
  constraint: RecipeConstraint(
    count: 1,
    requiredTags: tags,
    allergenFree: allergenFree,
  ),
  fromRule: true,
  ruleId: rule.id,
  holdsSlot: holdsSlot,
);

void main() {
  late Lexicon lexicon;

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    lexicon = await const CodeLexiconProvider().load();
  });

  ParsedMenuRequest parse(String prompt) =>
      MenuConstraintParser.parse(prompt, lexicon);

  group('RecurringRulePins.merge', () {
    ParsedMenuRequest merge(String prompt, List<RecurringDayRule> rules) =>
        RecurringRulePins.merge(parse(prompt), rules, lexicon);

    test('an active rule becomes a rule pin on its day', () {
      final pin = merge('3 middagar', [_fishMonday()]).dayPins.single;
      expect(pin.fromRule, isTrue);
      expect(pin.holdsSlot, isFalse);
      expect(pin.weekdayIndex, 1);
      expect(pin.mealType, 'middag');
      expect(pin.constraint.requiredTags, {'fisk'});
    });

    test('a fixed day on a day without middag this week is skipped', () {
      final parsed = UsualWeek.apply(
        parse('7 middagar, ingen middag på måndag'),
        {1, 2, 3, 4, 5, 6, 7},
        todayWeekday: 1,
      );
      expect(parsed.allowsDinnerOn(DayOfWeek.mon.isoWeekday), isFalse);
      expect(parsed.allowsDinnerOn(DayOfWeek.tue.isoWeekday), isTrue);
      final merged = RecurringRulePins.merge(parsed, [_fishMonday()], lexicon);
      expect(merged.dayPins.where((p) => p.fromRule), isEmpty);
    });

    test('a paused rule makes no pin', () {
      expect(merge('3 middagar', [_fishMonday(paused: true)]).dayPins, isEmpty);
    });

    test('a typed pin on the same day and meal wins that week', () {
      final merged = merge('tacofredag och 3 middagar', [
        _rule(DayOfWeek.fri, MealSlot.middag, 'Soppa'),
      ]);
      expect(merged.dayPins, hasLength(1));
      expect(merged.dayPins.single.fromRule, isFalse);
      expect(merged.dayPins.single.constraint.requiredTags, {'taco'});
    });

    test('a rule pin keeps the eater counts the wish named', () {
      final merged = merge('3 middagar, vi blir 8 på lördag', [_fishMonday()]);
      expect(merged.dayPins.single.fromRule, isTrue);
      final count = merged.eaterCounts.single;
      expect(count.weekdayIndex, 6);
      expect(count.count, 8);
    });

    test('a dinner rule adds nothing to a prompt asking only for lunch', () {
      expect(merge('3 luncher', [_fishMonday()]).dayPins, isEmpty);
    });

    test('an övrigt rule needs no ask and takes the meal its text names', () {
      final merged = merge('3 middagar', [
        _rule(DayOfWeek.sat, MealSlot.ovrigt, 'Fika'),
        _rule(DayOfWeek.sun, MealSlot.ovrigt, 'Soppa'),
      ]);
      expect(merged.dayPins, hasLength(1));
      final pin = merged.dayPins.single;
      expect(pin.weekdayIndex, 7);
      expect(pin.mealType, 'ovrigt');
      expect(pin.constraint.requiredTags, {'soppa'});
    });

    test('a text that reads to nothing is never pinned', () {
      final merged = merge('3 middagar', [
        _rule(DayOfWeek.mon, MealSlot.middag, 'Blorp'),
        _rule(DayOfWeek.tue, MealSlot.middag, 'Fisk på fredag'),
      ]);
      expect(merged.dayPins, isEmpty);
    });

    test('an allergy it cannot check holds the slot instead of a pin', () {
      final merged = merge('3 middagar', [
        _rule(DayOfWeek.mon, MealSlot.middag, 'Blorpfritt'),
      ]);
      final pin = merged.dayPins.single;
      expect(pin.holdsSlot, isTrue);
      expect(pin.fromRule, isTrue);
      expect(pin.ruleId, '1-middag');
    });

    test('an allergen in the text goes to the pin\'s own constraint', () {
      final pin = merge('3 middagar', [
        _rule(DayOfWeek.mon, MealSlot.middag, 'Fisk, utan nötter'),
      ]).dayPins.single;
      expect(pin.constraint.allergenFree, {'nötter'});
      expect(pin.constraint.requiredTags, {'fisk'});
    });

    test('a group rule reads its need as the allergen requirement', () {
      final pin = merge('3 middagar', [
        _fishMonday().copyWith(text: 'Fisk, anpassad kost', need: ['gluten']),
      ]).dayPins.single;
      expect(pin.constraint.allergenFree, {'gluten'});
      expect(pin.constraint.requiredTags, {'fisk'});
    });

    test('unreadableIds names the active rules that read to no pin', () {
      final ids = RecurringRulePins.unreadableIds([
        _fishMonday(),
        _rule(DayOfWeek.tue, MealSlot.middag, 'Blorp'),
        _rule(DayOfWeek.wed, MealSlot.middag, 'Blorpfritt'),
        _rule(DayOfWeek.thu, MealSlot.middag, 'Soppa').copyWith(paused: true),
        _rule(DayOfWeek.fri, MealSlot.middag, 'Blorp').copyWith(paused: true),
      ], lexicon);
      expect(ids, ['2-middag', '3-middag']);
    });
  });

  group('RecurringRulePins.guardAllowed', () {
    final nuts = _dish('nuts', {'fisk'}, allergens: {'nötter': TriState.free});
    final unchecked = _dish('unchecked', {'fisk'});
    bool yes(Recipe r, DayOfWeek d, MealSlot s) => true;

    test('without allergen or held pins it returns allowed itself', () {
      expect(
        RecurringRulePins.guardAllowed(yes, [_pinFor(_fishMonday())]),
        same(yes),
      );
    });

    test('a pin with an allergen passes only trusted-free dishes', () {
      final guard = RecurringRulePins.guardAllowed(yes, [
        _pinFor(_fishMonday(), allergenFree: {'nötter'}),
      ]);
      expect(guard(nuts, DayOfWeek.mon, MealSlot.middag), isTrue);
      expect(guard(unchecked, DayOfWeek.mon, MealSlot.middag), isFalse);
      expect(guard(unchecked, DayOfWeek.tue, MealSlot.middag), isTrue);
      expect(guard(unchecked, DayOfWeek.mon, MealSlot.lunch), isTrue);
    });

    test('a held slot takes no dish, other places are untouched', () {
      final guard = RecurringRulePins.guardAllowed(yes, [
        _pinFor(_fishMonday(), holdsSlot: true),
      ]);
      expect(guard(nuts, DayOfWeek.mon, MealSlot.middag), isFalse);
      expect(guard(nuts, DayOfWeek.tue, MealSlot.middag), isTrue);
    });

    test('a refusal by allowed itself still stands', () {
      final guard = RecurringRulePins.guardAllowed(
        (r, d, s) => false,
        [
          _pinFor(_fishMonday(), allergenFree: {'nötter'}),
        ],
      );
      expect(guard(nuts, DayOfWeek.mon, MealSlot.middag), isFalse);
    });
  });

  group('generation', () {
    final fishA = _dish('fish-a', {'fisk', 'lax'});
    final fishB = _dish('fish-b', {'fisk', 'torsk'});
    final others = [
      for (var i = 0; i < 6; i++) _dish('chicken-$i', {'kyckling'}),
    ];

    MenuService service(List<RecurringDayRule> rules, {int seed = 1}) =>
        MenuService(
          lexiconProvider: const CodeLexiconProvider(),
          random: Random(seed),
          recurringRules: () => rules,
        );

    test('a fish rule puts a fish dish in the menu', () async {
      final s = service([_fishMonday()]);
      final menu = await s.generateMenuFromPrompt('3 middagar', [
        fishA,
        ...others,
      ]);
      expect(menu['middag']!.map((r) => r.id), contains('fish-a'));
      expect(s.lastUnmatchedRuleIds, isEmpty);
    });

    test('a rule with no matching recipe is reported, the menu still '
        'fills', () async {
      final s = service([_fishMonday()]);
      final menu = await s.generateMenuFromPrompt('3 middagar', others);
      expect(menu['middag'], hasLength(3));
      expect(s.lastUnmatchedRuleIds, [_fishMonday().id]);
    });

    test('a paused rule is neither drawn nor reported', () async {
      final s = service([_fishMonday(paused: true)]);
      final menu = await s.generateMenuFromPrompt('3 middagar', others);
      expect(menu['middag'], hasLength(3));
      expect(s.lastUnmatchedRuleIds, isEmpty);
    });

    test('an unreadable rule is reported and the menu still fills', () async {
      final s = service([_rule(DayOfWeek.mon, MealSlot.middag, 'Blorp')]);
      final menu = await s.generateMenuFromPrompt('3 middagar', others);
      expect(menu['middag'], hasLength(3));
      expect(s.lastUnmatchedRuleIds, ['1-middag']);
    });

    test('an allergy it cannot check is reported once, nothing is drawn '
        'for it', () async {
      final s = service([_rule(DayOfWeek.mon, MealSlot.middag, 'Blorpfritt')]);
      final menu = await s.generateMenuFromPrompt('3 middagar', [
        fishA,
        ...others,
      ]);
      expect(menu['middag'], hasLength(3));
      expect(s.lastUnmatchedRuleIds, ['1-middag']);
    });

    test('an allergen rule draws only dishes trusted free of it', () async {
      final safe = _dish(
        'safe',
        {'fisk'},
        allergens: {'nötter': TriState.free},
      );
      final s = service([
        _rule(DayOfWeek.mon, MealSlot.middag, 'Fisk, utan nötter'),
      ]);
      final menu = await s.generateMenuFromPrompt('3 middagar', [
        fishA,
        safe,
        ...others,
      ]);
      expect(menu['middag']!.map((r) => r.id), contains('safe'));
      expect(s.lastUnmatchedRuleIds, isEmpty);

      final none = await s.generateMenuFromPrompt('3 middagar', [
        fishA,
        ...others,
      ]);
      expect(none['middag'], hasLength(3));
      expect(s.lastUnmatchedRuleIds, ['1-middag']);
    });

    test('the dish from a recent week is not drawn again while another '
        'fits', () async {
      for (var seed = 0; seed < 25; seed++) {
        final s = service([_fishMonday()], seed: seed);
        final menu = await s.generateMenuFromPrompt(
          '1 middag',
          [
            fishA,
            fishB,
          ],
          recentlyUsedRecipeIds: {'fish-a'},
        );
        expect(menu['middag']!.first.id, 'fish-b', reason: 'seed $seed');
      }
    });

    test('with only the recent dish left, the rule still gets it', () async {
      final s = service([_fishMonday()]);
      final menu = await s.generateMenuFromPrompt(
        '1 middag',
        [
          fishA,
          ...others,
        ],
        recentlyUsedRecipeIds: {'fish-a'},
      );
      expect(menu['middag']!.first.id, 'fish-a');
    });

    test('the live-menu path leaves the saved rules out', () async {
      final s = service([_fishMonday()]);
      final menu = await s.generateMenuFromPromptWithoutRules('1 middag', [
        fishA,
        ...others,
      ]);
      expect(menu['middag'], hasLength(1));
    });

    test('parsePrompt carries the same rule pins generation used', () async {
      final parsed = await service([_fishMonday()]).parsePrompt('3 middagar');
      expect(parsed!.dayPins.single.ruleId, _fishMonday().id);
    });
  });

  // BUT-2768: the week's diet holds for the fixed days too.
  group('a week asked to be vegan', () {
    const wish = '3 middagar, allt veganskt';
    const vegan = {'vegansk': TriState.free};
    const notVegan = {'vegansk': TriState.contains};
    final tacoMonday = _rule(DayOfWeek.mon, MealSlot.middag, 'Tacos');
    final quickMonday = _rule(DayOfWeek.mon, MealSlot.middag, 'Under 30 min');
    final meatTaco = _dish('meat-taco', {'taco'}, diets: notVegan);
    final veganDishes = [
      for (var i = 0; i < 3; i++) _dish('vegan-$i', const {}, diets: vegan),
    ];
    final unlabelled = [
      for (var i = 0; i < 5; i++)
        RecipeFactory.build(
          id: 'plain-$i',
          title: 'plain-$i',
          mealType: 'middag',
          timeMinutes: 15,
        ),
    ];

    MenuService service(List<RecurringDayRule> rules) => MenuService(
      lexiconProvider: const CodeLexiconProvider(),
      random: Random(1),
      recurringRules: () => rules,
    );

    /// The dishes of the placed week, by day.
    Future<Map<DayOfWeek, String>> week(
      MenuService s,
      List<Recipe> library,
    ) async {
      final userService = _MockUserService();
      when(() => userService.currentUserProfile).thenReturn(null);
      final mon = DateTime(2026, 4, 6);
      final placed =
          WeeklyMenuPlanService(
            repository: _MockRepo(),
            userService: userService,
          ).distributeFromGeneratedMenu(
            generated: await s.generateMenuFromPrompt(wish, library),
            weekStart: mon,
            existing: WeeklyMenuPlan.empty(userId: 'u', date: mon),
            now: mon.subtract(const Duration(days: 3)),
            dayPins: (await s.parsePrompt(wish))!.dayPins,
          );
      return {for (final e in placed.plan.entries) e.day: e.recipeId};
    }

    test('gives a fixed day no unlabelled dish, and says the diet is '
        'why', () async {
      final control = service([quickMonday]);
      final menu = await control.generateMenuFromPrompt(
        '3 middagar',
        unlabelled,
      );
      expect(
        menu['middag'],
        hasLength(4),
        reason: 'premise: an unlabelled dish meets the fixed day itself',
      );

      final s = service([quickMonday]);
      expect(await week(s, unlabelled), isEmpty);
      expect(s.lastUnmatchedRuleIds, [quickMonday.id]);
      expect(s.lastRulesLostToDiet!.ruleIds, {quickMonday.id});
      expect(s.lastRulesLostToDiet!.diets, {'vegansk'});
    });

    test('fills the emptied day with a dish known to be vegan only', () async {
      final s = service([quickMonday, tacoMonday.copyWith(paused: true)]);
      final dishes = await week(s, [...unlabelled, meatTaco, ...veganDishes]);
      expect(dishes.keys, contains(DayOfWeek.mon));
      expect(
        dishes.values.toSet(),
        {for (final r in veganDishes) r.id},
      );
    });

    test('gives the fixed day its vegan dish and no reason', () async {
      final s = service([tacoMonday]);
      final dishes = await week(s, [
        meatTaco,
        ...veganDishes,
        _dish('vegan-taco', {'taco'}, diets: vegan),
      ]);
      expect(dishes[DayOfWeek.mon], 'vegan-taco');
      expect(s.lastUnmatchedRuleIds, isEmpty);
      expect(s.lastRulesLostToDiet, isNull);
    });

    test('names the diet when every taco is known not to be vegan', () async {
      final s = service([tacoMonday]);
      await week(s, [meatTaco, ...veganDishes]);
      expect(s.lastRulesLostToDiet!.ruleIds, {tacoMonday.id});
    });

    test('does not name it when there is no taco at all, nor for a text '
        'it cannot read', () async {
      final s = service([
        tacoMonday,
        _rule(DayOfWeek.tue, MealSlot.middag, 'Blorpfritt'),
      ]);
      await week(s, [...unlabelled, ...veganDishes]);
      expect(s.lastUnmatchedRuleIds, unorderedEquals(['1-middag', '2-middag']));
      expect(s.lastRulesLostToDiet, isNull);
    });

    test('a later week without a diet does not repeat the reason', () async {
      final s = service([tacoMonday]);
      await week(s, [meatTaco, ...veganDishes]);
      expect(s.lastRulesLostToDiet, isNotNull, reason: 'premise');
      await s.generateMenuFromPrompt('3 middagar', veganDishes);
      expect(s.lastUnmatchedRuleIds, [tacoMonday.id]);
      expect(s.lastRulesLostToDiet, isNull);
    });

    test('names it when the week\'s earlier wish is what filters the '
        'list', () async {
      final s = service([tacoMonday]);
      await s.generateMenuFromPrompt(
        '3 middagar',
        [meatTaco, ...veganDishes],
        scope: const MenuWeekScope(
          dinnerDays: {1, 2, 3, 4},
          fromWeekday: 1,
        ).admitting((r) => r.id != 'meat-taco', diets: const {'vegansk'}),
      );
      expect(s.lastUnmatchedRuleIds, [tacoMonday.id]);
      expect(s.lastRulesLostToDiet!.ruleIds, {tacoMonday.id});
    });
  });

  group('placement', () {
    // Monday of week 15, 2026.
    final mon = DateTime(2026, 4, 6);
    late WeeklyMenuPlanService plans;

    setUp(() {
      final userService = _MockUserService();
      when(() => userService.currentUserProfile).thenReturn(null);
      plans = WeeklyMenuPlanService(
        repository: _MockRepo(),
        userService: userService,
      );
    });

    final rule = _fishMonday();
    final fish = _dish('fish', {'fisk', 'lax'});
    final fillers = [
      for (var i = 0; i < 3; i++) _dish('f$i', {'kyckling'}),
    ];

    test('the rule dish lands on its day', () {
      final result = plans.distributeFromGeneratedMenu(
        generated: {
          'middag': [fish, ...fillers],
        },
        weekStart: mon,
        existing: WeeklyMenuPlan.empty(userId: 'u', date: mon),
        now: mon.subtract(const Duration(days: 3)),
        dayPins: [_pinFor(rule)],
      );
      expect(
        result.plan.entryAt(DayOfWeek.mon, MealSlot.middag)?.recipeId,
        'fish',
      );
    });

    test('a day already passed drops the rule dish, never moves it', () {
      final wednesday = DateTime(2026, 4, 8, 10);
      final result = plans.distributeFromGeneratedMenu(
        generated: {
          'middag': [fish, ...fillers],
        },
        weekStart: mon,
        existing: WeeklyMenuPlan.empty(userId: 'u', date: mon),
        now: wednesday,
        dayPins: [_pinFor(rule)],
      );
      final ids = result.plan.entries.map((e) => e.recipeId);
      expect(ids, isNot(contains('fish')));
      expect(ids, containsAll(['f0', 'f1', 'f2']));
      expect(result.overflow, isEmpty);
    });

    test(
      'the user\'s own dish on the day is kept and the rule dish dropped',
      () {
        final own = WeeklyMenuPlan.empty(userId: 'u', date: mon).copyWith(
          entries: [
            WeeklyMenuPlanEntry.create(
              day: DayOfWeek.mon,
              slot: MealSlot.middag,
              recipeId: 'mine',
              recipeTitle: 'Min egen',
            ),
          ],
        );
        final result = plans.distributeFromGeneratedMenu(
          generated: {
            'middag': [fish, ...fillers],
          },
          weekStart: mon,
          existing: own,
          now: mon.subtract(const Duration(days: 3)),
          dayPins: [_pinFor(rule)],
        );
        expect(
          result.plan.entryAt(DayOfWeek.mon, MealSlot.middag)?.recipeId,
          'mine',
        );
        expect(
          result.plan.entries.map((e) => e.recipeId),
          isNot(contains('fish')),
        );
      },
    );

    test('a lunchbox is that day\'s lunch, so a lunch rule is dropped', () {
      final lunchRule = _rule(DayOfWeek.mon, MealSlot.lunch, 'Fisk');
      final boxed = WeeklyMenuPlan.empty(userId: 'u', date: mon).withLunchbox(
        DayOfWeek.mon,
        const Lunchbox(
          source: LunchboxSource.prepDay,
          recipeId: 'chili',
          recipeTitle: 'Chili',
        ),
      );
      final result = plans.distributeFromGeneratedMenu(
        generated: {
          'lunch': [fish, ...fillers],
        },
        weekStart: mon,
        existing: boxed,
        now: mon.subtract(const Duration(days: 3)),
        dayPins: [_pinFor(lunchRule)],
      );
      expect(result.plan.entryAt(DayOfWeek.mon, MealSlot.lunch), isNull);
      expect(
        result.plan.entries.map((e) => e.recipeId),
        isNot(contains('fish')),
      );
    });

    test('a held slot stays empty while the rest of the week fills', () {
      final result = plans.distributeFromGeneratedMenu(
        generated: {'middag': fillers},
        weekStart: mon,
        existing: WeeklyMenuPlan.empty(userId: 'u', date: mon),
        now: mon.subtract(const Duration(days: 3)),
        dayPins: [_pinFor(rule, holdsSlot: true)],
      );
      expect(result.plan.entryAt(DayOfWeek.mon, MealSlot.middag), isNull);
      expect(result.plan.entries, hasLength(3));
    });

    test('the fill puts no unchecked dish on an allergen rule\'s day', () {
      final result = plans.distributeFromGeneratedMenu(
        generated: {'middag': fillers},
        weekStart: mon,
        existing: WeeklyMenuPlan.empty(userId: 'u', date: mon),
        now: mon.subtract(const Duration(days: 3)),
        dayPins: [
          _pinFor(rule, allergenFree: {'nötter'}),
        ],
      );
      expect(result.plan.entryAt(DayOfWeek.mon, MealSlot.middag), isNull);
      expect(result.plan.entries, hasLength(3));
    });

    test('a typed pin that cannot be placed still falls through', () {
      // Control for the test above: the drop is a rule-pin rule only.
      final wednesday = DateTime(2026, 4, 8, 10);
      final result = plans.distributeFromGeneratedMenu(
        generated: {
          'middag': [fish],
        },
        weekStart: mon,
        existing: WeeklyMenuPlan.empty(userId: 'u', date: mon),
        now: wednesday,
        dayPins: const [
          DayPin(
            weekdayIndex: 1,
            mealType: 'middag',
            constraint: RecipeConstraint(count: 1),
          ),
        ],
      );
      expect(result.plan.entries.map((e) => e.recipeId), contains('fish'));
    });

    test('an allergen block on the picked dish tries the next fish', () {
      final otherFish = _dish('fish-2', {'fisk', 'torsk'});
      final result = plans.distributeFromGeneratedMenu(
        generated: {
          'middag': [fish, fillers[0], otherFish],
        },
        weekStart: mon,
        existing: WeeklyMenuPlan.empty(userId: 'u', date: mon),
        now: mon.subtract(const Duration(days: 3)),
        dayPins: [_pinFor(rule)],
        allowedAt: (recipe, day, slot) =>
            !(recipe.id == 'fish' && day == DayOfWeek.mon),
      );
      expect(
        result.plan.entryAt(DayOfWeek.mon, MealSlot.middag)?.recipeId,
        'fish-2',
      );
      expect(
        result.plan.entries.map((e) => e.recipeId),
        isNot(contains('fish')),
      );
    });

    test('a full week sends no dish to the tray because of a rule', () {
      // Seven dinners asked for, one per day, plus the rule's own dish.
      final seven = [
        for (var i = 0; i < 7; i++) _dish('d$i', {'kyckling'}),
      ];
      final result = plans.distributeFromGeneratedMenu(
        generated: {
          'middag': [fish, ...seven],
        },
        weekStart: mon,
        existing: WeeklyMenuPlan.empty(userId: 'u', date: mon),
        now: mon.subtract(const Duration(days: 3)),
        dayPins: [_pinFor(rule)],
      );
      expect(
        result.plan.entryAt(DayOfWeek.mon, MealSlot.middag)?.recipeId,
        'fish',
      );
      expect(result.plan.entries, hasLength(7));
      expect(result.overflow, isEmpty);
      expect(result.overflowReason, isNull);
    });

    test('without a rule the same surplus still goes to the tray', () {
      final eight = [
        for (var i = 0; i < 8; i++) _dish('d$i', {'kyckling'}),
      ];
      final result = plans.distributeFromGeneratedMenu(
        generated: {'middag': eight},
        weekStart: mon,
        existing: WeeklyMenuPlan.empty(userId: 'u', date: mon),
        now: mon.subtract(const Duration(days: 3)),
      );
      expect(result.overflow, hasLength(1));
    });
  });
}
