// HEM-HERO: Hem as drawn, in its five states.
//
//   default   date, greeting, the
//             ink "Ikväll" band with "Börja laga", "Byt rätt" and the pantry
//             line.
//   empty     "Välkommen", one saffron action,
//             three shortcuts, the allergy link.
//   loading   plate line and text, a still
//             skeleton only after 300 ms.
//   offline   the plan with its fetch time.
//   error     what happened, what was kept,
//             Försök igen, Öppna veckomenyn.
//
// Each in light and dark, at 320 dp and at 200 % text.

import 'package:butlery/widgets/common/surfaces/butlery_card_surface.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';
import 'dart:async';
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/week_review.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/hem/hem_viewmodel.dart';
import 'package:butlery/viewmodels/menu/leftover_evening_view.dart';
import 'package:butlery/viewmodels/menu/weekly_allergen_marks.dart';
import 'package:butlery/widgets/common/state/hem_empty_state.dart';
import 'package:butlery/views/hem/hem_plan_states.dart';
import 'package:butlery/views/hem/hem_section.dart';
import 'package:butlery/widgets/common/butlery_focus_ring.dart';
import 'package:butlery/widgets/common/feedback/inline_error.dart';
import 'package:butlery/widgets/common/indicators/plate_line.dart';
import 'package:butlery/widgets/common/state/butlery_section_state.dart';
import 'package:butlery/widgets/common/navigation/add_sheet.dart';
import 'package:butlery/widgets/image/simple_image_widget.dart';

import '../../../infrastructure/builders/recipe_builder.dart';
import '../../../test_support/pantry_rows.dart';
import 'hem_photo_contrast.dart';

// Thursday 9 July 2026 at 18:00: "God kväll".
final _now = DateTime(2026, 7, 9, 18);

const _ink = Color(0xFF24382C);
const _paper = Color(0xFFF5F4ED);
const _saffron = Color(0xFFD68523);

Recipe _recipe() {
  final r =
      (RecipeBuilder()
            ..id = 'r1'
            ..title = 'Krämig svamppasta med timjan'
            ..timeMinutes = 45
            ..portions = 4
            ..ingredients = ['400 g svamp', '300 g pasta'])
          .build();
  return r;
}

Recipe _other() =>
    (RecipeBuilder()
          ..id = 'r2'
          ..title = 'Snabb pasta'
          ..timeMinutes = 20
          ..portions = 4)
        .build();

/// The swaps Hem asked to save; the fake save always succeeds.
final _savedSwaps = <HemDishSwap>[];

Future<HemDishWrite> _saveSwap(HemDishSwap swap) async {
  _savedSwaps.add(swap);
  return HemDishWrite.saved;
}

WeeklyMenuPlan _plan(List<WeeklyMenuPlanEntry> entries) =>
    WeeklyMenuPlan.empty(userId: 'u1', date: _now).copyWith(entries: entries);

WeeklyMenuPlanEntry _dinner(DayOfWeek day) => WeeklyMenuPlanEntry.create(
  day: day,
  slot: MealSlot.middag,
  recipeId: 'r1',
  recipeTitle: 'Krämig svamppasta med timjan',
);

/// A view model already in [status].
Future<HemViewModel> _vm(
  HemPlanStatus status, {
  DayOfWeek day = DayOfWeek.thu,
  bool online = true,
  Completer<WeeklyMenuPlanRead>? pending,
  bool planned = true,
}) async {
  final vm = HemViewModel(
    readWeek: (_) async {
      if (pending != null) return pending.future;
      return WeeklyMenuPlanRead(
        plan: _plan([if (planned) _dinner(day)]),
        readFailed: status == HemPlanStatus.failed,
      );
    },
    recipeById: (id) => id == 'r1' ? _recipe() : null,
    pantry: () async => [
      for (final name in ['svamp', 'pasta', 'salt']) pantryRow(name),
    ],
    isOnline: () => online,
    library: () => planned ? [_recipe(), _other()] : const [],
    householdPrefs: () async => UserAllergenPreferences.none,
    replaceDish: _saveSwap,
  );
  if (status != HemPlanStatus.loading) {
    await withClock(Clock.fixed(_now), vm.load);
  }
  return vm;
}

class _Calls {
  final List<Recipe> cooked = [];
  final List<List<EntryVariant>> variants = [];
  int openedMenu = 0;
}

Future<void> _loadButlerySans() async {
  final loader = FontLoader('ButlerySans');
  for (final face in ['Regular', 'Semibold', 'Bold']) {
    final bytes = File(
      'assets/fonts/ButlerySans-0.626-$face.ttf',
    ).readAsBytesSync();
    loader.addFont(Future.value(ByteData.sublistView(bytes)));
  }
  await loader.load();
}

Widget _app(
  Widget child, {
  ThemeData? theme,
  double width = 412,
  double textScale = 1,
}) => MaterialApp(
  theme: theme ?? AppTheme.lightTheme,
  locale: const Locale('sv'),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  onGenerateRoute: (settings) => MaterialPageRoute<void>(
    settings: settings,
    builder: (_) => Scaffold(body: Text('route ${settings.name}')),
  ),
  home: Builder(
    builder: (context) => MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(textScaler: TextScaler.linear(textScale)),
      child: child,
    ),
  ),
);

/// Hem's top as the view mounts it: the header of a scroll view.
Widget _section(
  HemViewModel vm,
  _Calls calls, {
  bool libraryEmpty = false,
  bool online = true,
}) => Scaffold(
  body: CustomScrollView(
    slivers: [
      SliverToBoxAdapter(
        child: HemSection(
          viewModel: vm,
          now: _now,
          firstName: 'Malin',
          libraryEmpty: libraryEmpty,
          isOnline: online,
          onStartCooking: (recipe, variants) {
            calls.cooked.add(recipe);
            calls.variants.add(variants);
          },
          onOpenMenu: () => calls.openedMenu++,
        ),
      ),
    ],
  ),
);

/// Filled buttons whose resting fill is saffron.
int _saffronCount(WidgetTester tester) => tester
    .widgetList<ButtonStyleButton>(
      find.byWidgetPredicate((w) => w is ButtonStyleButton),
    )
    .where(
      (b) =>
          b.style?.backgroundColor?.resolve(const {}) ==
          AppModeColors.actionPrimary(Brightness.light),
    )
    .length;

void main() {
  const modes = [('light', Brightness.light), ('dark', Brightness.dark)];
  ThemeData themeOf(Brightness b) =>
      b == Brightness.dark ? AppTheme.darkTheme : AppTheme.lightTheme;

  testWidgets('Börja laga hands on the planned dish\'s swaps', (tester) async {
    const swap = EntryVariant(
      kind: EntryVariantKind.swap,
      ingredientIndex: 0,
      lineHash: 'h',
      chosen: '400 g ostronskivling',
    );
    final vm = HemViewModel(
      readWeek: (_) async => WeeklyMenuPlanRead(
        plan: _plan([
          _dinner(DayOfWeek.thu).copyWith(variants: const [swap]),
        ]),
        readFailed: false,
      ),
      recipeById: (_) => _recipe(),
      pantry: () async => const [],
      isOnline: () => true,
      library: () => [_recipe()],
      householdPrefs: () async => UserAllergenPreferences.none,
      replaceDish: _saveSwap,
    );
    await withClock(Clock.fixed(_now), vm.load);
    final calls = _Calls();
    await tester.pumpWidget(_app(_section(vm, calls)));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(HemTonightCard.startCookingKey));

    expect(calls.variants.single, const [swap]);
    vm.dispose();
  });

  for (final (name, cooked, scale) in [
    ('planned', false, 1.0),
    ('cooked', true, 1.0),
    ('planned at 200 % text', false, 2.0),
    ('cooked at 200 % text', true, 2.0),
  ]) {
    for (final (mode, brightness) in modes) {
      testWidgets('the eyebrow of a $name card reads over a white photo '
          '($mode), in parts that do not break', (tester) async {
        tester.view.physicalSize = const Size(360, 1600);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final handle = tester.ensureSemantics();
        final recipe = _recipe().copyWith(
          imageUrls: ['https://example.com/pasta.jpg'],
        );
        if (cooked) recipe.core.lastCookedAt = _now;
        final vm = HemViewModel(
          readWeek: (_) async => WeeklyMenuPlanRead(
            plan: _plan([_dinner(DayOfWeek.thu)]),
            readFailed: false,
          ),
          recipeById: (_) => recipe,
          pantry: () async => const [],
          isOnline: () => true,
          library: () => [recipe],
          householdPrefs: () async => UserAllergenPreferences.none,
        );
        await withClock(Clock.fixed(_now), vm.load);
        await withClock(Clock.fixed(_now), () async {
          await tester.pumpWidget(
            _app(
              _section(vm, _Calls()),
              theme: themeOf(brightness),
              textScale: scale,
            ),
          );
          await tester.pump();
        });

        expect(metaContrastOverWhite(tester), greaterThanOrEqualTo(4.5));
        expect(find.textContaining('45\u00A0MIN · 4\u00A0PORT.'), findsOne);
        expect(
          find.bySemanticsLabel(RegExp('45 min · 4 port')),
          findsOneWidget,
        );
        handle.dispose();
        vm.dispose();
      });
    }
  }

  group('after tonight\'s dish is cooked', () {
    final thursday = _dinner(DayOfWeek.thu);

    Future<HemViewModel> load({
      required Recipe Function() recipe,
      bool householdMark = false,
    }) async {
      final plan = _plan([thursday]);
      final vm = HemViewModel(
        readWeek: (_) async => WeeklyMenuPlanRead(
          plan: householdMark
              ? WeeklyMenuPlan(
                  id: plan.id,
                  userId: plan.userId,
                  weekStartDate: plan.weekStartDate,
                  entries: plan.entries,
                  createdAt: plan.createdAt,
                  updatedAt: plan.updatedAt,
                  cooked: WeekCookedMarks({thursday.id: true}),
                )
              : plan,
          readFailed: false,
        ),
        recipeById: (_) => recipe(),
        pantry: () async => const [],
        isOnline: () => true,
        library: () => [recipe(), _other()],
        householdPrefs: () async => UserAllergenPreferences.none,
        replaceDish: _saveSwap,
        moveDinner: (_) async => HemDishWrite.changed,
        moveEnabled: () => true,
        isAdult: () => true,
      );
      await withClock(Clock.fixed(_now), vm.load);
      return vm;
    }

    Future<void> pump(WidgetTester tester, HemViewModel vm) =>
        withClock(Clock.fixed(_now), () async {
          await tester.pumpWidget(_app(_section(vm, _Calls())));
          await tester.pumpAndSettle();
        });

    void expectCooked() {
      expect(find.textContaining('LAGAD\u00A0I\u00A0DAG'), findsOneWidget);
      expect(find.byKey(HemTonightCard.startCookingKey), findsNothing);
      expect(find.byKey(HemTonightCard.swapKey), findsNothing);
      expect(find.byKey(HemTonightCard.notTonightKey), findsNothing);
    }

    testWidgets('the card says so and offers no cook, swap or move', (
      tester,
    ) async {
      final recipe = _recipe()..core.lastCookedAt = _now;
      final vm = await load(recipe: () => recipe);
      await pump(tester, vm);
      expectCooked();
      vm.dispose();
    });

    testWidgets('a household mark counts, without the recipe being stamped', (
      tester,
    ) async {
      final vm = await load(recipe: _recipe, householdMark: true);
      await pump(tester, vm);
      expectCooked();
      vm.dispose();
    });

    testWidgets('yesterday\'s cook leaves Börja laga', (tester) async {
      final recipe = _recipe()
        ..core.lastCookedAt = _now.subtract(const Duration(days: 1));
      final vm = await load(recipe: () => recipe);
      await pump(tester, vm);
      expect(find.byKey(HemTonightCard.startCookingKey), findsOneWidget);
      expect(find.byKey(HemTonightCard.swapKey), findsOneWidget);
      expect(find.byKey(HemTonightCard.notTonightKey), findsOneWidget);
      expect(find.textContaining('LAGAD\u00A0I\u00A0DAG'), findsNothing);
      vm.dispose();
    });

    testWidgets('a cooked suggestion stays on the card, without Börja laga '
        'and with Byt förslag', (tester) async {
      var cooked = false;
      Recipe stamped(Recipe r) => cooked ? (r..core.lastCookedAt = _now) : r;
      final vm = HemViewModel(
        readWeek: (_) async =>
            WeeklyMenuPlanRead(plan: _plan(const []), readFailed: false),
        recipeById: (id) => stamped(id == 'r1' ? _recipe() : _other()),
        pantry: () async => const [],
        isOnline: () => true,
        library: () => [_recipe(), _other()],
        householdPrefs: () async => UserAllergenPreferences.none,
      );
      await withClock(Clock.fixed(_now), vm.load);
      await pump(tester, vm);
      expect(find.byKey(HemTonightCard.startCookingKey), findsOneWidget);
      final shown = vm.hero;

      cooked = true;
      await withClock(Clock.fixed(_now), () async {
        await vm.cooksChanged();
        await tester.pumpAndSettle();
      });

      expect(vm.hero, same(shown));
      expect(find.textContaining('LAGAD\u00A0I\u00A0DAG'), findsOneWidget);
      expect(find.byKey(HemTonightCard.startCookingKey), findsNothing);
      expect(find.byKey(HemTonightCard.swapKey), findsOneWidget);
      vm.dispose();
    });

    test('a later day\'s dish and leftovers are never "cooked tonight"', () {
      final recipe = _recipe()..core.lastCookedAt = _now;
      bool cookedFor(HemHero hero) =>
          hemCookedTonight(hero, plan: null, recipe: recipe, now: _now);

      // Control: the same recipe counts as tonight's planned dish.
      expect(cookedFor(HemHero(entry: thursday, isTonight: true)), isTrue);
      expect(
        cookedFor(HemHero(entry: _dinner(DayOfWeek.sat), isTonight: false)),
        isFalse,
      );
      expect(
        cookedFor(
          HemHero.leftovers(
            LeftoverEveningView(
              day: DayOfWeek.thu,
              fromDay: DayOfWeek.wed,
              portions: 2,
              reason: LeftoverDinner.values.first,
              verdict: LunchboxVerdict.unjudged,
              recipe: recipe,
            ),
            isTonight: true,
          ),
        ),
        isFalse,
      );
    });

    testWidgets('a cook landing in the library redraws the card, and Ångra '
        'brings Börja laga back', (tester) async {
      var recipe = _recipe();
      final vm = await load(recipe: () => recipe);
      await pump(tester, vm);
      expect(find.byKey(HemTonightCard.startCookingKey), findsOneWidget);

      // Only pumps from here: a new tree would redraw on its own.
      Future<void> redraw(Future<void> Function() change) =>
          withClock(Clock.fixed(_now), () async {
            await change();
            await tester.pumpAndSettle();
          });

      recipe = _recipe()..core.lastCookedAt = _now;
      await redraw(vm.resolveRecipe);
      expectCooked();

      recipe = _recipe();
      await redraw(vm.cooksChanged);
      expect(find.byKey(HemTonightCard.startCookingKey), findsOneWidget);
      vm.dispose();
    });
  });

  group('default (#hemrecept)', () {
    for (final (mode, b) in modes) {
      testWidgets('greeting, date and the ink band ($mode)', (tester) async {
        final vm = await _vm(HemPlanStatus.ready);
        final calls = _Calls();
        await tester.pumpWidget(
          _app(_section(vm, calls), theme: themeOf(b)),
        );
        await tester.pumpAndSettle();

        expect(find.text('God kväll, Malin'), findsOneWidget);
        expect(find.text('TORSDAG 9 JULI'), findsOneWidget);
        expect(find.bySemanticsLabel('Torsdag 9 juli'), findsOneWidget);

        // Without a photo the card is ink in both modes; the title paper.
        final card = tester.widget<ColoredBox>(
          find.byKey(HemTonightCard.cardKey),
        );
        expect(card.color, _ink);
        final title = tester.widget<Text>(
          find.byKey(const ValueKey('hem-tonight-title')),
        );
        expect(title.data, 'Krämig svamppasta med timjan');
        expect(title.style?.color, _paper);
        final eyebrow = tester.widget<Text>(
          find.text('IKVÄLL · 45\u00A0MIN · 4\u00A0PORT.'),
        );
        // #e09d50 light, #dca968
        // dark, which is text.accent (produktbeslut R6-01 = A, BUT-2197).
        expect(
          eyebrow.style?.color,
          b == Brightness.dark
              ? const Color(0xFFDCA968)
              : const Color(0xFFE09D50),
        );
        expect(eyebrow.style?.color, ModeColors.of(b).accentOnInk);

        // "allt i skafferiet" only because every ingredient is at home.
        final pantry = tester.widget<Text>(
          find.byKey(const ValueKey('hem-all-in-pantry')),
        );
        expect(pantry.data, 'allt i skafferiet');
        expect(pantry.style?.color, _paper);

        // One saffron hero, "Börja laga".
        expect(_saffronCount(tester), 1);
        expect(
          find.descendant(
            of: find.byKey(HemTonightCard.startCookingKey),
            matching: find.text('Börja laga'),
          ),
          findsOneWidget,
        );
        final swap = tester.widget<IconButton>(
          find.descendant(
            of: find.byKey(HemTonightCard.swapKey),
            matching: find.byType(IconButton),
          ),
        );
        expect(swap.style?.foregroundColor?.resolve(const {}), _paper);
        // HM-18: a dark see-through disc, no outline.
        final fill = swap.style!.backgroundColor!.resolve(const {})!;
        expect(fill.a, lessThan(1));
        expect(fill.computeLuminance(), lessThan(0.05));
        expect(swap.style?.side?.resolve(const {}), isNull);
        expect(swap.style?.shape?.resolve(const {}), isA<CircleBorder>());
        vm.dispose();
      });
    }

    testWidgets('Börja laga cooks the planned recipe; Byt rätt swaps the '
        'dish in place and Ångra puts it back', (tester) async {
      _savedSwaps.clear();
      final vm = await _vm(HemPlanStatus.ready);
      final calls = _Calls();
      await tester.pumpWidget(_app(_section(vm, calls)));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(HemTonightCard.startCookingKey));
      expect(calls.cooked.single.id, 'r1');
      await withClock(Clock.fixed(_now), () async {
        await tester.tap(find.byKey(HemTonightCard.swapKey));
        await tester.pumpAndSettle();
      });
      expect(calls.openedMenu, 0);
      expect(_savedSwaps.single.from.recipeId, 'r1');
      expect(_savedSwaps.single.to.recipeId, 'r2');
      expect(find.textContaining('bytt mot'), findsOneWidget);

      await withClock(Clock.fixed(_now), () async {
        await tester.tap(find.text('Ångra'));
        await tester.pumpAndSettle();
      });
      expect(_savedSwaps.last.to.recipeId, 'r1');
      vm.dispose();
    });

    testWidgets('an empty week shows a suggestion; Byt förslag changes it, '
        'not the menu', (tester) async {
      Recipe pick(String id) =>
          (RecipeBuilder()
                ..id = id
                ..title = 'Förslag $id'
                ..timeMinutes = 30
                ..portions = 4)
              .build();
      final vm = HemViewModel(
        readWeek: (_) async =>
            WeeklyMenuPlanRead(plan: _plan(const []), readFailed: false),
        recipeById: (_) => null,
        pantry: () async => const [],
        isOnline: () => true,
        library: () => [pick('a'), pick('b')],
        householdPrefs: () async => UserAllergenPreferences.none,
      );
      await withClock(Clock.fixed(_now), vm.load);
      final calls = _Calls();
      await tester.pumpWidget(_app(_section(vm, calls)));
      await tester.pumpAndSettle();

      expect(find.text('FÖRSLAG · 30\u00A0MIN · 4\u00A0PORT.'), findsOneWidget);
      expect(find.textContaining('IKVÄLL'), findsNothing);
      final first = vm.hero?.recipe?.id;
      expect(
        find.descendant(
          of: find.byKey(HemTonightCard.swapKey),
          matching: find.byTooltip('Byt förslag'),
        ),
        findsOneWidget,
      );
      await withClock(Clock.fixed(_now), () async {
        await tester.tap(find.byKey(HemTonightCard.swapKey));
        await tester.pumpAndSettle();
      });
      expect(vm.hero?.recipe?.id, isNot(first));
      expect(calls.openedMenu, 0);
      await tester.tap(find.byKey(HemTonightCard.startCookingKey));
      expect(calls.cooked.single.id, vm.hero?.recipe?.id);
      vm.dispose();
    });

    group('photo band', () {
      Future<HemViewModel> vmWith({String? thumb, bool onePick = false}) async {
        Recipe withThumb() => _recipe()..core.thumbnailUrl = thumb;

        if (!onePick) {
          final vm = HemViewModel(
            readWeek: (_) async => WeeklyMenuPlanRead(
              plan: _plan([_dinner(DayOfWeek.thu)]),
              readFailed: false,
            ),
            recipeById: (id) => id == 'r1' ? withThumb() : null,
            pantry: () async => [
              for (final name in ['svamp', 'pasta', 'salt']) pantryRow(name),
            ],
            isOnline: () => true,
            library: () => [withThumb(), _other()],
            householdPrefs: () async => UserAllergenPreferences.none,
            replaceDish: _saveSwap,
          );
          await withClock(Clock.fixed(_now), vm.load);
          return vm;
        }
        // An empty week with a single library recipe: a suggestion with
        // nothing else to swap to.
        final vm = HemViewModel(
          readWeek: (_) async =>
              WeeklyMenuPlanRead(plan: _plan(const []), readFailed: false),
          recipeById: (_) => null,
          pantry: () async => const [],
          isOnline: () => true,
          library: () => [withThumb()],
          householdPrefs: () async => UserAllergenPreferences.none,
        );
        await withClock(Clock.fixed(_now), vm.load);
        return vm;
      }

      Finder photoInCard() => find.descendant(
        of: find.byKey(HemTonightCard.cardKey),
        matching: find.byType(NetworkImageWidget),
      );

      testWidgets('a recipe with a photo shows it in the card, one without '
          'does not', (tester) async {
        final withPhoto = await vmWith(thumb: 'https://example.test/p.jpg');
        await tester.pumpWidget(_app(_section(withPhoto, _Calls())));
        await tester.pump();
        expect(photoInCard(), findsOneWidget);
        expect(find.byKey(HemTonightCard.cardKey), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
        withPhoto.dispose();

        final noPhoto = await vmWith();
        await tester.pumpWidget(_app(_section(noPhoto, _Calls())));
        await tester.pump();
        expect(find.byKey(HemTonightCard.cardKey), findsOneWidget);
        expect(photoInCard(), findsNothing);
        noPhoto.dispose();
      });

      testWidgets('Byt rätt is a round icon-only button named by its label '
          'with a 48 dp hit area', (tester) async {
        final handle = tester.ensureSemantics();
        final vm = await vmWith(thumb: 'https://example.test/p.jpg');
        await tester.pumpWidget(_app(_section(vm, _Calls())));
        await tester.pump();

        final swap = find.byKey(HemTonightCard.swapKey);
        expect(
          find.descendant(of: swap, matching: find.byType(Text)),
          findsNothing,
        );
        expect(find.bySemanticsLabel('Byt rätt'), findsOneWidget);
        expect(find.byTooltip('Byt rätt'), findsOneWidget);
        final button = find.descendant(
          of: swap,
          matching: find.byType(IconButton),
        );
        expect(tester.getSize(button).width, greaterThanOrEqualTo(48));
        expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
        final disc = tester.getSize(
          find
              .descendant(
                of: button,
                matching: find.byWidgetPredicate(
                  (w) => w is Material && w.shape is CircleBorder,
                ),
              )
              .first,
        );
        expect(disc, const Size.square(40));
        await tester.pumpWidget(const SizedBox());
        handle.dispose();
        vm.dispose();
      });

      // The test font is one em per glyph, twice ButlerySans's width.
      testWidgets('the eyebrow stays on one line at 360 dp and 1.0 text '
          'scale beside the swap button', (tester) async {
        tester.view.physicalSize = const Size(360, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.runAsync(_loadButlerySans);
        final vm = await vmWith(thumb: 'https://example.test/p.jpg');
        await tester.pumpWidget(_app(_section(vm, _Calls()), width: 360));
        await tester.pump();

        final eyebrow = find.text('IKVÄLL · 45\u00A0MIN · 4\u00A0PORT.');
        expect(eyebrow, findsOneWidget);
        expect(find.byKey(HemTonightCard.swapKey), findsOneWidget);
        // One line is the height the same paragraph takes with unlimited
        // width. It must be the rendered paragraph: the theme adds settings
        // to the widget's style.
        final paragraph = tester.renderObject<RenderParagraph>(
          find.descendant(of: eyebrow, matching: find.byType(RichText)),
        );
        final oneLine = TextPainter(
          text: paragraph.text,
          textDirection: paragraph.textDirection,
          textScaler: paragraph.textScaler,
        )..layout();
        expect(paragraph.size.height, closeTo(oneLine.height, 0.5));
        await tester.pumpWidget(const SizedBox());
        vm.dispose();
      });

      testWidgets('Byt rätt sits above Börja laga and right of the card '
          'centre', (tester) async {
        final vm = await vmWith(thumb: 'https://example.test/p.jpg');
        await tester.pumpWidget(_app(_section(vm, _Calls())));
        await tester.pump();

        final swap = tester.getCenter(find.byKey(HemTonightCard.swapKey));
        final start = tester.getCenter(
          find.byKey(HemTonightCard.startCookingKey),
        );
        final card = tester.getCenter(find.byKey(HemTonightCard.cardKey));
        expect(swap.dy, lessThan(start.dy));
        expect(swap.dx, greaterThan(card.dx));
        await tester.pumpWidget(const SizedBox());
        vm.dispose();
      });

      testWidgets('Byt rätt stands on an ink surface for focus rings, also '
          'in the light theme', (tester) async {
        final vm = await vmWith(thumb: 'https://example.test/p.jpg');
        await tester.pumpWidget(_app(_section(vm, _Calls())));
        await tester.pump();

        final context = tester.element(find.byKey(HemTonightCard.swapKey));
        // Premise: the theme itself is light, so dark can only come from
        // the card's own surface.
        expect(Theme.of(context).brightness, Brightness.light);
        expect(FocusRingSurface.of(context), Brightness.dark);
        await tester.pumpWidget(const SizedBox());
        vm.dispose();
      });

      testWidgets('with a photo at 320 dp and 200 % text Byt rätt does not '
          'cover the title', (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final vm = await vmWith(thumb: 'https://example.test/p.jpg');
        await tester.pumpWidget(
          _app(_section(vm, _Calls()), width: 320, textScale: 2),
        );
        await tester.pump();

        final swap = tester.getRect(find.byKey(HemTonightCard.swapKey));
        final title = tester.getRect(
          find.byKey(const ValueKey('hem-tonight-title')),
        );
        expect(tester.takeException(), isNull);
        expect(photoInCard(), findsOneWidget);
        expect(swap.overlaps(title), isFalse);
        await tester.pumpWidget(const SizedBox());
        vm.dispose();
      });

      testWidgets('with nothing to swap to there is no Byt förslag', (
        tester,
      ) async {
        final vm = await vmWith(onePick: true);
        expect(vm.canSwapSuggestion, isFalse);
        await tester.pumpWidget(_app(_section(vm, _Calls())));
        await tester.pump();

        // Positive control: the card and its start button are there.
        expect(find.byKey(HemTonightCard.cardKey), findsOneWidget);
        expect(find.byKey(HemTonightCard.startCookingKey), findsOneWidget);
        expect(find.byKey(HemTonightCard.swapKey), findsNothing);
        await tester.pumpWidget(const SizedBox());
        vm.dispose();
      });
    });

    testWidgets('a later day is marked with its weekday, never Ikväll', (
      tester,
    ) async {
      final vm = await _vm(HemPlanStatus.ready, day: DayOfWeek.sat);
      await tester.pumpWidget(_app(_section(vm, _Calls())));
      await tester.pumpAndSettle();

      expect(find.text('LÖRDAG · 45\u00A0MIN · 4\u00A0PORT.'), findsOneWidget);
      expect(find.textContaining('IKVÄLL'), findsNothing);
      vm.dispose();
    });
  });

  group('empty (#hemtom)', () {
    for (final (mode, b) in modes) {
      testWidgets('Välkommen, one saffron action, three shortcuts ($mode)', (
        tester,
      ) async {
        final vm = await _vm(HemPlanStatus.ready, planned: false);
        await tester.pumpWidget(
          _app(
            Scaffold(
              body: Column(
                children: [
                  HemSection(
                    viewModel: vm,
                    now: _now,
                    firstName: 'Malin',
                    libraryEmpty: true,
                    isOnline: true,
                    onStartCooking: (_, _) {},
                    onOpenMenu: () {},
                  ),
                  const Expanded(child: HemEmptyState()),
                ],
              ),
            ),
            theme: themeOf(b),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Välkommen, Malin'), findsOneWidget);
        expect(find.byKey(HemTonightCard.cardKey), findsNothing);
        expect(_saffronCount(tester), 1);
        expect(find.byKey(HemEmptyState.addRecipeKey), findsOneWidget);
        for (final route in [
          Routes.smartImport,
          Routes.photoImport,
          Routes.manualEntry,
        ]) {
          expect(find.byKey(ValueKey('hem-shortcut-$route')), findsOneWidget);
        }
        expect(find.text('Ställ in allergener'), findsOneWidget);
        vm.dispose();
      });
    }

    for (final status in [HemPlanStatus.loading, HemPlanStatus.failed]) {
      testWidgets('says nothing of a week that is ${status.name}', (
        tester,
      ) async {
        final vm = await _vm(
          status,
          pending: status == HemPlanStatus.loading ? Completer() : null,
        );
        await tester.pumpWidget(
          _app(
            HemSection(
              viewModel: vm,
              now: _now,
              firstName: 'Malin',
              libraryEmpty: true,
              isOnline: true,
              onStartCooking: (_, _) {},
              onOpenMenu: () {},
            ),
          ),
        );
        await tester.pump();

        expect(find.text('Välkommen, Malin'), findsOneWidget);
        expect(find.byType(HemPlanLoading), findsNothing);
        expect(find.text('Försök igen'), findsNothing);
        vm.dispose();
      });
    }

    testWidgets('the saffron action opens the add sheet', (tester) async {
      await tester.pumpWidget(_app(const Scaffold(body: HemEmptyState())));
      await tester.pumpAndSettle();
      expect(find.byType(ButleryAddSheet), findsNothing);

      await tester.tap(find.byKey(HemEmptyState.addRecipeKey));
      await tester.pumpAndSettle();

      expect(find.byType(ButleryAddSheet), findsOneWidget);
    });

    testWidgets('a shortcut opens its own route', (tester) async {
      await tester.pumpWidget(_app(const Scaffold(body: HemEmptyState())));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('hem-shortcut-${Routes.photoImport}')),
      );
      await tester.pumpAndSettle();
      expect(find.text('route ${Routes.photoImport}'), findsOneWidget);
    });

    testWidgets('the allergy link opens the allergen settings', (
      tester,
    ) async {
      await tester.pumpWidget(_app(const Scaffold(body: HemEmptyState())));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(HemEmptyState.allergyLinkKey));
      await tester.tap(find.byKey(HemEmptyState.allergyLinkKey));
      await tester.pumpAndSettle();

      expect(find.text('route ${Routes.settingsAllergens}'), findsOneWidget);
    });
  });

  group('loading (#hemladdar)', () {
    for (final (mode, b) in modes) {
      testWidgets('plate line with its text; the skeleton only after 300 ms '
          '($mode)', (tester) async {
        final pending = Completer<WeeklyMenuPlanRead>();
        final vm = await _vm(HemPlanStatus.loading, pending: pending);
        await tester.pumpWidget(
          _app(_section(vm, _Calls()), theme: themeOf(b)),
        );

        final line = tester.widget<PlateLine>(find.byType(PlateLine));
        expect(line.semanticLabel, 'Hämtar veckomenyn …');
        expect(find.text('Hämtar veckomenyn …'), findsOneWidget);
        expect(find.byKey(HemPlanLoading.skeletonKey), findsNothing);

        await tester.pump(const Duration(milliseconds: 299));
        expect(find.byKey(HemPlanLoading.skeletonKey), findsNothing);
        await tester.pump(const Duration(milliseconds: 2));
        expect(find.byKey(HemPlanLoading.skeletonKey), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
        vm.dispose();
      });
    }
  });

  group('offline (#hemoffline)', () {
    for (final (mode, b) in modes) {
      testWidgets('the plan carries when it was fetched ($mode)', (
        tester,
      ) async {
        final vm = await _vm(HemPlanStatus.ready);
        await tester.pumpWidget(
          _app(_section(vm, _Calls(), online: false), theme: themeOf(b)),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(HemTonightCard.cardKey), findsOneWidget);
        expect(
          find.text(
            'Planen hämtades 18:00 – kan ha ändrats av någon annan sedan dess.',
          ),
          findsOneWidget,
        );
        vm.dispose();
      });
    }

    testWidgets('online, no fetch line', (tester) async {
      final vm = await _vm(HemPlanStatus.ready);
      await tester.pumpWidget(_app(_section(vm, _Calls())));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('hem-fetched-at')), findsNothing);
      vm.dispose();
    });
  });

  group('error (#hemfel)', () {
    for (final (mode, b) in modes) {
      testWidgets('what happened and what to do, nothing unverified ($mode)', (
        tester,
      ) async {
        final vm = await _vm(HemPlanStatus.failed);
        final calls = _Calls();
        await tester.pumpWidget(
          _app(_section(vm, calls), theme: themeOf(b)),
        );
        await tester.pumpAndSettle();

        final error = tester.widget<InlineError>(find.byType(InlineError));
        expect(error.what, 'Veckomenyn kunde inte hämtas.');
        // The read cannot tell whether a plan was saved, so the box never
        // claims it was.
        expect(error.preserved, isNull);
        expect(
          find.descendant(
            of: find.byKey(ButlerySectionState.actionKey),
            matching: find.text('Försök igen'),
          ),
          findsOneWidget,
        );
        expect(find.byKey(HemTonightCard.cardKey), findsNothing);
        // The greeting stands: an error never empties the view.
        expect(find.text('God kväll, Malin'), findsOneWidget);

        await tester.tap(find.byKey(ButlerySectionState.secondaryKey));
        expect(calls.openedMenu, 1);

        // Försök igen reads the week again.
        await tester.tap(find.byKey(ButlerySectionState.actionKey));
        await tester.pumpAndSettle();
        expect(vm.status, HemPlanStatus.failed);
        vm.dispose();
      });
    }
  });

  group('320 dp at 200 % text', () {
    Future<void> pumpNarrow(WidgetTester tester, Widget child, Brightness b) {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      return tester.pumpWidget(
        _app(child, theme: themeOf(b), width: 320, textScale: 2),
      );
    }

    for (final (mode, b) in modes) {
      for (final status in HemPlanStatus.values) {
        testWidgets('${status.name} fits ($mode)', (tester) async {
          final pending = Completer<WeeklyMenuPlanRead>();
          final vm = await _vm(
            status,
            pending: status == HemPlanStatus.loading ? pending : null,
          );
          await pumpNarrow(tester, _section(vm, _Calls(), online: false), b);
          await tester.pump(const Duration(milliseconds: 400));
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox());
          vm.dispose();
        });
      }

      testWidgets('the empty state shortcuts share one card, 16 in ($mode)', (
        tester,
      ) async {
        await pumpNarrow(tester, const Scaffold(body: HemEmptyState()), b);
        await tester.pumpAndSettle();

        final section = find.byType(ButleryListSection);
        expect(
          find.descendant(of: section, matching: find.byType(ButleryListRow)),
          findsNWidgets(4),
        );
        final card = tester.getRect(
          find.descendant(
            of: section,
            matching: find.byType(ButleryCardSurface),
          ),
        );
        final screen = tester.getRect(find.byType(HemEmptyState));
        expect(card.left - screen.left, 16);
        expect(screen.right - card.right, 16);
      });

      testWidgets('the empty state fits ($mode)', (tester) async {
        await pumpNarrow(tester, const Scaffold(body: HemEmptyState()), b);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  });

  testWidgets('the saffron fill is the same in both modes', (tester) async {
    expect(AppModeColors.actionPrimary(Brightness.dark), _saffron);
    expect(AppModeColors.actionPrimary(Brightness.light), _saffron);
  });
  group('Du lagar i kväll (hushållet del 7)', () {
    Future<HemViewModel> cookVm({String? cookId, String? me}) async {
      final vm = HemViewModel(
        readWeek: (_) async => WeeklyMenuPlanRead(
          plan: _plan([_dinner(DayOfWeek.thu).withCook(cookId)]),
          readFailed: false,
        ),
        recipeById: (id) => id == 'r1' ? _recipe() : null,
        pantry: () async => [pantryRow('svamp')],
        isOnline: () => true,
        currentUserId: () => me,
      );
      await withClock(Clock.fixed(_now), vm.load);
      return vm;
    }

    Future<void> pump(WidgetTester tester, HemViewModel vm) async {
      await tester.pumpWidget(_app(_section(vm, _Calls())));
      await tester.pumpAndSettle();
    }

    testWidgets('is said when the dish names the signed-in person', (
      tester,
    ) async {
      await pump(tester, await cookVm(cookId: 'me', me: 'me'));
      expect(
        find.textContaining('DU\u00A0LAGAR\u00A0I\u00A0KVÄLL'),
        findsOneWidget,
      );
    });

    testWidgets('is not said once the dish is cooked', (tester) async {
      final vm = HemViewModel(
        readWeek: (_) async => WeeklyMenuPlanRead(
          plan: _plan([_dinner(DayOfWeek.thu).withCook('me')]),
          readFailed: false,
        ),
        recipeById: (_) => _recipe()..core.lastCookedAt = _now,
        pantry: () async => const [],
        isOnline: () => true,
        currentUserId: () => 'me',
      );
      await withClock(Clock.fixed(_now), vm.load);
      await withClock(Clock.fixed(_now), () => pump(tester, vm));
      expect(find.textContaining('LAGAD\u00A0I\u00A0DAG'), findsOneWidget);
      expect(find.textContaining('DU\u00A0LAGAR'), findsNothing);
      vm.dispose();
    });

    testWidgets('is not said when someone else cooks, and names nobody', (
      tester,
    ) async {
      await pump(tester, await cookVm(cookId: 'erik', me: 'me'));
      expect(find.textContaining('LAGAR'), findsNothing);
      expect(find.textContaining('ERIK'), findsNothing);
    });

    testWidgets('is not said when nobody cooks', (tester) async {
      await pump(tester, await cookVm(me: 'me'));
      expect(find.textContaining('LAGAR'), findsNothing);
    });
  });
}
