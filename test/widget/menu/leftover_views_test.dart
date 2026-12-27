/// BUT-2540: what an evening of leftovers looks like and does on the screens:
/// the week list, the calendar, its sheet, Hem's card, the receipt text and
/// the usual week's switch.
library;

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/menu/usual_week_days.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/hem/hem_viewmodel.dart';
import 'package:butlery/viewmodels/menu/leftover_evening_view.dart';
import 'package:butlery/viewmodels/menu/leftover_outcome.dart';
import 'package:butlery/viewmodels/menu/meal_allergen_scope.dart';
import 'package:butlery/viewmodels/menu/weekly_allergen_marks.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/viewmodels/menu_viewmodel.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/views/hem/hem_tonight_card.dart';
import 'package:butlery/widgets/menu/calendar/calendar_markers.dart';
import 'package:butlery/widgets/menu/calendar/calendar_slot_cells.dart';
import 'package:butlery/widgets/menu/calendar/leftover_evening_sheet.dart';
import 'package:butlery/widgets/menu/calendar_weekly_menu_widget.dart';
import 'package:butlery/widgets/menu/placement_receipt_text.dart';
import 'package:butlery/widgets/menu/usual_week_section.dart';

import '../../infrastructure/helpers/widget_test_app.dart';
import '../../unit/viewmodels/menu/leftover_dinner_vm_harness.dart';

final _sv = AppLocalizationsSv();

const _wed = DayOfWeek.wed;

class _MockFlags extends Mock implements FeatureFlagService {}

final _glutenStew = dish('stew', 'Linsgryta', gluten: TriState.contains);

void main() {
  setUpAll(LeftoverVmHarness.setUpAll);
  // The receipt tests format weekday names without pumping a widget, and a
  // shard can start on them.
  setUpAll(() => initializeDateFormatting('sv'));
  tearDownAll(LeftoverVmHarness.tearDownAll);

  late LeftoverVmHarness h;

  setUp(() => h = LeftoverVmHarness());

  /// Stored Monday middag, its leftovers on Wednesday.
  /// The harness pumps the real event queue, so it runs outside fake time.
  Future<void> open(
    WidgetTester tester, {
    LeftoverDinner reason = LeftoverDinner.suggested,
    bool unsafe = false,
    bool unjudged = false,
  }) async {
    addTearDown(() => h.close());
    await tester.runAsync(
      () => h.open(
        stored: weekWithEvening(dinner: reason),
        library: [
          unsafe ? _glutenStew : stew,
          soup,
          bake,
          fish,
          spare,
        ],
        scope: unsafe ? MealAllergenScope(household: avoidsGluten) : null,
        scopeArrives: !unjudged,
      ),
    );
  }

  Widget week({required bool asList}) => createLocalizedTestApp(
    child: ChangeNotifierProvider<WeeklyMenuPlanViewModel>.value(
      value: h.vm,
      child: SingleChildScrollView(
        child: CalendarWeeklyMenuWidget(asList: asList),
      ),
    ),
  );

  Future<void> onMonday(Future<void> Function() body) =>
      withClock(Clock.fixed(leftoverNow), body);

  group('week list', () {
    Finder row() => find.byKey(const ValueKey('week-list-wed'));
    Finder inRow(String text) =>
        find.descendant(of: row(), matching: find.text(text));
    const allergen = ValueKey('week-list-leftover-allergen');

    testWidgets('names the dish and the day it was cooked', (tester) async {
      await open(tester);
      await onMonday(() async {
        await tester.pumpWidget(week(asList: true));
        await tester.pumpAndSettle();

        expect(inRow('Linsgryta'), findsOneWidget);
        expect(inRow('Rester från måndag'), findsOneWidget);
        expect(find.byKey(allergen), findsNothing);
      });
    });

    testWidgets('says when somebody at home avoids what is in it', (
      tester,
    ) async {
      await open(tester, unsafe: true);
      await onMonday(() async {
        await tester.pumpWidget(week(asList: true));
        await tester.pumpAndSettle();

        expect(inRow(_sv.menuAllergenUnsafeAtMeal), findsOneWidget);
        expect(
          find.descendant(
            of: row(),
            matching: find.byWidgetPredicate(
              (w) => w is ButleryIcon && w.icon == ButleryIcons.triangleAlert,
            ),
          ),
          findsOneWidget,
        );
      });
    });

    testWidgets('says when the evening could not be judged', (tester) async {
      await open(tester, unjudged: true);
      await onMonday(() async {
        await tester.pumpWidget(week(asList: true));
        await tester.pumpAndSettle();

        expect(inRow(_sv.lunchboxUnjudgedMark), findsOneWidget);
      });
    });

    testWidgets('a tap opens what can be done with the leftovers', (
      tester,
    ) async {
      await open(tester);
      await onMonday(() async {
        await tester.pumpWidget(week(asList: true));
        await tester.pumpAndSettle();

        await tester.tap(inRow('Linsgryta'));
        await tester.pumpAndSettle();

        expect(find.text(_sv.leftoverSheetCookOther), findsOneWidget);
        expect(find.text('Rester: Linsgryta'), findsOneWidget);
      });
    });
  });

  testWidgets('the calendar cell says which day the food is from, and a tap '
      'opens the same sheet', (tester) async {
    await open(tester);
    await onMonday(() async {
      await tester.pumpWidget(week(asList: false));
      await tester.pumpAndSettle();

      expect(find.text('Rester från måndag'), findsOneWidget);

      await tester.tap(find.text('Rester från måndag'));
      await tester.pumpAndSettle();
      expect(find.text(_sv.leftoverSheetCookOther), findsOneWidget);
    });
  });

  testWidgets('the recipe page opened from the first evening is told to cook '
      'for both', (tester) async {
    addTearDown(() => h.close());
    await tester.runAsync(
      () => h.open(
        stored: weekWithEvening(portions: 4, dinner: LeftoverDinner.asked),
        library: [stew, soup],
      ),
    );
    Object? arguments;
    await onMonday(() async {
      await tester.pumpWidget(
        createLocalizedTestApp(
          onGenerateRoute: (settings) {
            arguments = settings.arguments;
            return MaterialPageRoute<void>(builder: (_) => const SizedBox());
          },
          child: ChangeNotifierProvider<WeeklyMenuPlanViewModel>.value(
            value: h.vm,
            child: const SingleChildScrollView(
              child: CalendarWeeklyMenuWidget(asList: true),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('week-list-mon')),
          matching: find.text('Linsgryta'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(_sv.weeklyMealActionsOpenRecipe));
      await tester.pumpAndSettle();
    });

    // The recipe serves four, and four more have the leftovers on Wednesday.
    expect((arguments! as Map<String, Object>)['cookedPortions'], 8);
  });

  testWidgets('the recipe page opened from the leftover evening is told to '
      'cook for both', (tester) async {
    addTearDown(() => h.close());
    await tester.runAsync(
      () => h.open(
        stored: weekWithEvening(portions: 4, dinner: LeftoverDinner.asked),
        library: [stew, soup],
      ),
    );
    Object? arguments;
    await onMonday(() async {
      await tester.pumpWidget(
        createLocalizedTestApp(
          onGenerateRoute: (settings) {
            arguments = settings.arguments;
            return MaterialPageRoute<void>(builder: (_) => const SizedBox());
          },
          child: ChangeNotifierProvider<WeeklyMenuPlanViewModel>.value(
            value: h.vm,
            child: const SingleChildScrollView(
              child: CalendarWeeklyMenuWidget(asList: true),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('week-list-wed')),
          matching: find.text('Linsgryta'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(_sv.weeklyMealActionsOpenRecipe));
      await tester.pumpAndSettle();
    });

    final args = arguments! as Map<String, Object>;
    expect(args['cookedPortions'], 8);
    expect(args['weekEntryId'], 'e-mon');
  });

  testWidgets('an evening of leftovers is not counted as a box on the day it '
      'is cooked', (tester) async {
    await open(tester);
    await onMonday(() async {
      for (final asList in [false, true]) {
        await tester.pumpWidget(week(asList: asList));
        await tester.pumpAndSettle();

        expect(find.textContaining(RegExp(r'\d (låda|lådor)')), findsNothing);
      }
    });
  });

  testWidgets('a screen reader is not told the leftovers are a lunchbox', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await open(tester);
    await onMonday(() async {
      await tester.pumpWidget(week(asList: false));
      await tester.pumpAndSettle();

      final label = tester
          .getSemantics(find.text('Rester från måndag'))
          .label
          .toLowerCase();
      expect(label, contains('ändra resterna på onsdag'));
      expect(label, isNot(contains('matlåd')));
    });
    semantics.dispose();
  });

  for (final (scale, unsafe) in [(1.0, false), (1.0, true), (1.5, false)]) {
    testWidgets('the cell breaks no word in two at $scale times the text size'
        '${unsafe ? ' beside an allergy mark' : ''}', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await open(tester, unsafe: unsafe);
      await onMonday(() async {
        await tester.pumpWidget(
          createLocalizedTestApp(
            child: Builder(
              builder: (context) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: TextScaler.linear(scale)),
                child: ChangeNotifierProvider<WeeklyMenuPlanViewModel>.value(
                  value: h.vm,
                  child: const SingleChildScrollView(
                    child: CalendarWeeklyMenuWidget(),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        const meta = 'Rester från måndag';
        final paragraph = tester.renderObject<RenderParagraph>(
          find.descendant(
            of: find.text(meta),
            matching: find.byType(RichText),
          ),
        );
        for (final word in RegExp(r'\S+').allMatches(meta)) {
          final lines = paragraph.getBoxesForSelection(
            TextSelection(baseOffset: word.start, extentOffset: word.end),
          );
          expect(
            {for (final box in lines) box.top.round()},
            hasLength(1),
            reason: word[0],
          );
        }
      });
    });
  }

  testWidgets('the edge can be told from the cell in light and dark', (
    tester,
  ) async {
    await open(tester);
    await onMonday(() async {
      for (final theme in [AppTheme.lightTheme, AppTheme.darkTheme]) {
        await tester.pumpWidget(
          createLocalizedTestApp(
            child: Theme(
              data: theme,
              child: ChangeNotifierProvider<WeeklyMenuPlanViewModel>.value(
                value: h.vm,
                child: const SingleChildScrollView(
                  child: CalendarWeeklyMenuWidget(),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final cell = find.byWidgetPredicate(
          (w) => w is CalendarDishCell && w.marks.leftovers,
        );
        final drawn = find.descendant(
          of: cell,
          matching: find.byWidgetPredicate(
            (w) => w is Positioned && w.width == 4,
          ),
        );
        expect(drawn, findsOneWidget);
        final edge = tester
            .widget<ColoredBox>(
              find.descendant(of: drawn, matching: find.byType(ColoredBox)),
            )
            .color;
        final surface = tester.element(cell).modeColors.surfaceCard;
        final lum = [edge.computeLuminance(), surface.computeLuminance()]
          ..sort();
        expect(
          (lum[1] + 0.05) / (lum[0] + 0.05),
          greaterThanOrEqualTo(3),
          reason: '${theme.brightness}',
        );
      }
    });
  });

  testWidgets('leftovers carry their own mark, never the lunchbox one', (
    tester,
  ) async {
    await open(tester);
    await onMonday(() async {
      await tester.pumpWidget(week(asList: false));
      await tester.pumpAndSettle();

      expect(find.byKey(CalendarLunchboxMark.markKey), findsNothing);
      final legend = find.byKey(CalendarLegend.legendKey);
      Finder inLegend(String text) =>
          find.descendant(of: legend, matching: find.text(text));
      expect(inLegend('rester'), findsOneWidget);
      expect(
        inLegend(
          'Rester har en kant i samma färg som middagen de kommer från.',
        ),
        findsOneWidget,
      );
      expect(inLegend(_sv.weeklyMenuLegendBoxEdge), findsNothing);
      expect(inLegend(_sv.lunchboxMark), findsNothing);
      // One in the cell and one in the legend.
      expect(find.byKey(const ValueKey('leftover-mark')), findsNWidgets(2));

      await tester.pumpWidget(week(asList: true));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('week-list-wed')),
          matching: find.byKey(const ValueKey('leftover-mark')),
        ),
        findsOneWidget,
      );
    });
  });

  group('the sheet', () {
    Recipe? opened;

    Future<void> openSheet(
      WidgetTester tester, {
      Recipe? suggestion,
    }) async {
      opened = null;
      await tester.pumpWidget(
        createLocalizedTestApp(
          child: Builder(
            builder: (context) => TextButton(
              onPressed: () => showLeftoverEveningActions(
                context,
                vm: h.vm,
                day: _wed,
                openRecipe: (r) => opened = r,
                suggest: () async => suggestion,
              ),
              child: const Text('go'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
    }

    testWidgets('an evening the person asked for says so', (tester) async {
      await open(tester, reason: LeftoverDinner.asked);
      await openSheet(tester);

      expect(
        find.text(_sv.leftoverSheetAsked('onsdag', 'måndag')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('leftover-sheet-allergen')),
        findsNothing,
      );
    });

    testWidgets('an evening the app suggested says why', (tester) async {
      await open(tester);
      await openSheet(tester);

      expect(
        find.text(_sv.leftoverSheetSuggested('onsdag', 'måndag')),
        findsOneWidget,
      );
    });

    testWidgets('carries the allergy verdict', (tester) async {
      await open(tester, unsafe: true);
      await openSheet(tester);

      expect(find.text(_sv.menuAllergenUnsafeAtMeal), findsOneWidget);
    });

    testWidgets('opens the recipe the leftovers are of', (tester) async {
      await open(tester);
      await openSheet(tester);

      await tester.tap(find.text(_sv.weeklyMealActionsOpenRecipe));
      await tester.pumpAndSettle();

      expect(opened?.id, 'stew');
    });

    testWidgets('"Laga något annat" cooks another dish that evening and Ångra '
        'brings the leftovers back', (tester) async {
      await open(tester);
      await onMonday(() async {
        await openSheet(tester, suggestion: spare);
        final before = h.picture();

        await tester.tap(find.text(_sv.leftoverSheetCookOther));
        await tester.pumpAndSettle();

        expect(h.recipeOn(_wed), 'spare');
        expect(h.eveningOn(_wed), isNull);
        expect(find.text('Onsdag: Pizza.'), findsOneWidget);

        await tester.tap(find.text('Ångra'));
        await tester.pumpAndSettle();

        expect(h.picture(), before);
        expect(h.saves.last.leftoverEvenings.keys, [_wed]);
      });
    });
  });

  group('Hem card', () {
    Future<void> pump(
      WidgetTester tester, {
      LunchboxVerdict verdict = LunchboxVerdict.safe,
    }) => tester.pumpWidget(
      createLocalizedTestApp(
        child: HemTonightCard(
          hero: HemHero.leftovers(
            LeftoverEveningView(
              day: _wed,
              fromDay: DayOfWeek.mon,
              portions: 2,
              reason: LeftoverDinner.suggested,
              verdict: verdict,
              recipe: stew,
            ),
            isTonight: true,
          ),
          onStartCooking: (_, _) {},
          onSwap: () {},
        ),
      ),
    );

    testWidgets('shows the dish and its day, with nothing to start cooking', (
      tester,
    ) async {
      await pump(tester);

      expect(find.text('Linsgryta'), findsOneWidget);
      expect(find.text('Rester från måndag'), findsOneWidget);
      expect(find.byKey(HemTonightCard.startCookingKey), findsNothing);
      expect(find.text(_sv.hemStartCooking), findsNothing);
      expect(find.byKey(HemTonightCard.swapKey), findsOneWidget);
    });

    testWidgets('warns about an unsafe evening', (tester) async {
      await pump(tester, verdict: LunchboxVerdict.unsafe);

      expect(
        find.text('Rester från måndag · ${_sv.menuAllergenUnsafeAtMeal}'),
        findsOneWidget,
      );
    });

    testWidgets('marks an evening that could not be judged', (tester) async {
      await pump(tester, verdict: LunchboxVerdict.unjudged);

      expect(
        find.text('Rester från måndag · ${_sv.lunchboxUnjudgedMark}'),
        findsOneWidget,
      );
    });
  });

  group('the placement receipt', () {
    test('counts dishes and leftover evenings apart', () {
      expect(
        autoPlacedText(_sv, placed: 4, boxes: 0, leftoverEvenings: 1),
        '4 rätter och 1 kväll med rester placerade i kalendern.',
      );
    });

    test('leftover dinners among the found ones are not added again', () {
      expect(
        autoPlacedText(
          _sv,
          placed: 4,
          boxes: 0,
          leftoverEvenings: 2,
          leftovers: const LeftoverOutcome(
            placed: {DayOfWeek.wed, DayOfWeek.fri},
            replacedRecipeIds: {'a', 'b'},
          ),
          partial: const MenuPartialOutcome(
            found: 6,
            requested: 7,
            missing: [],
          ),
        ),
        allOf(
          startsWith('Hittade 6 av 7 middagar.'),
          endsWith('Varav 2 kvällar med rester.'),
        ),
      );
    });

    test('adds the evenings when the receipt already counts boxes', () {
      expect(
        autoPlacedText(_sv, placed: 3, boxes: 2, leftoverEvenings: 2),
        '3 recept och 2 matlådor placerade i kalendern. '
        'Plus 2 kvällar med rester.',
      );
    });

    test('names the days a wished evening did not fit, in week order', () {
      expect(
        withLeftovers(
          _sv,
          'Klart.',
          evenings: 0,
          outcome: const LeftoverOutcome(
            missingDays: {DayOfWeek.fri, DayOfWeek.tue},
          ),
        ),
        'Klart. Det gick inte att lägga rester på tisdag, fredag.',
      );
    });

    test('says so when no day can be named', () {
      expect(
        withLeftovers(
          _sv,
          'Klart',
          evenings: 0,
          outcome: const LeftoverOutcome(missingCount: 1),
        ),
        'Klart. ${_sv.menuLeftoversMissed}',
      );
    });

    test('is left alone without leftovers', () {
      expect(withLeftovers(_sv, 'Klart.', evenings: 0), 'Klart.');
    });
  });

  group('the usual week', () {
    late UsualWeekDays days;
    late _MockFlags flags;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      days = UsualWeekDays(currentUserId: () => 'u');
      flags = _MockFlags();
      final locator = GetIt.instance;
      if (locator.isRegistered<FeatureFlagService>()) {
        locator.unregister<FeatureFlagService>();
      }
      locator.registerSingleton<FeatureFlagService>(flags);
    });

    tearDown(() {
      GetIt.instance.unregister<FeatureFlagService>();
      days.dispose();
    });

    Future<void> pump(WidgetTester tester, {required bool on}) async {
      when(
        () => flags.isEnabled(FeatureFlags.enableLeftoverDinners),
      ).thenReturn(on);
      await tester.pumpWidget(
        createLocalizedTestApp(
          child: SingleChildScrollView(
            child: UsualWeekSection(
              usualWeek: days,
              mealBoxesOn: () => false,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('the leftovers row turns the choice off and on again', (
      tester,
    ) async {
      await pump(tester, on: true);
      expect(find.text(_sv.leftoverDinnersOnHint), findsOneWidget);

      await tester.tap(find.text(_sv.leftoverDinnersSwitch));
      await tester.pumpAndSettle();

      expect(days.leftoverDinners, isFalse);
      expect(find.text(_sv.leftoverDinnersOffHint), findsOneWidget);

      await tester.tap(find.text(_sv.leftoverDinnersSwitch));
      await tester.pumpAndSettle();

      expect(days.leftoverDinners, isTrue);
    });

    testWidgets('has no leftovers row while the feature is off', (
      tester,
    ) async {
      await pump(tester, on: false);

      expect(find.byKey(const ValueKey('usual-week-dinner')), findsOneWidget);
      expect(find.text(_sv.leftoverDinnersSwitch), findsNothing);
    });
  });
}
