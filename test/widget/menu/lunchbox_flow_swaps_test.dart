/// BUT-2488: a box of last week's leftovers is stored, and asked about, as
/// that dish was cooked.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/menu/box_swaps.dart';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/line_choices.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/tagging/swapped_dish.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/viewmodels/recipe_list_viewmodel.dart';
import 'package:butlery/widgets/menu/calendar/lunchbox_flow.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/factories/recipe_factory.dart';
import '../../infrastructure/helpers/widget_test_app.dart';
import '../../infrastructure/mocks/widget_mocks.dart';
import '../../test_support/base_unit_test.dart';

class _MockVm extends Mock implements WeeklyMenuPlanViewModel {}

class _MockFlags extends Mock implements FeatureFlagService {}

TagResult _tags(TriState gluten) => TagResult(
  tags: const {},
  allergenStatus: {'gluten': gluten},
  dietaryStatus: const {},
  coverage: 1.0,
  generatedAt: DateTime(2026),
  generatorVersion: kTagGeneratorVersion,
);

class _OatReading implements SwapReader {
  @override
  Future<void> ready(Recipe recipe, Map<int, String> swaps) async {}

  @override
  SwapReading readingFor(Recipe recipe, Map<int, String> swaps) => SwapReading(
    rows: swaps.values.toList(),
    result: _tags(TriState.contains),
    settled: true,
  );
}

void main() {
  final sv = AppLocalizationsSv();
  final sauce = RecipeFactory.build(
    id: 'sauce',
    title: 'Sås',
    ingredients: const ['2 dl grädde'],
  ).copyWith(tagResult: _tags(TriState.free));
  final swap = EntryVariant(
    kind: EntryVariantKind.swap,
    ingredientIndex: 0,
    lineHash: LineChoices.hashOf('2 dl grädde'),
    chosen: '2 dl havregrädde',
  );
  const at = (day: DayOfWeek.mon, slot: MealSlot.lunch);

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    registerFallbackValue(DayOfWeek.mon);
    registerFallbackValue(MealSlot.lunch);
    registerFallbackValue(at);
    registerFallbackValue(sauce);
    registerFallbackValue(
      const Lunchbox(source: LunchboxSource.leftovers),
    );
  });

  late _MockVm vm;

  setUp(() async {
    await TestServiceLocator.initialize();
    production.ServiceLocator.initialize(DIContainer());
    final flags = _MockFlags();
    when(() => flags.isEnabled(any())).thenReturn(false);
    TestServiceLocator.registerMock<FeatureFlagService>(flags);
    TestServiceLocator.registerMock<RecipeListViewModel>(
      MockRecipeListViewModel()
        ..setRecipeListState(recipes: [sauce], isLoading: false),
    );
    SwappedDish.readAs(_OatReading());
    vm = _MockVm();
    // A Monday box: its leftovers are last week's.
    when(() => vm.plan).thenReturn(
      WeeklyMenuPlan.empty(userId: 'u', date: DateTime(2026, 12, 7)),
    );
    when(() => vm.boxAt(any(), any())).thenReturn(null);
    when(() => vm.boxTitle(any(), any())).thenReturn(null);
    when(() => vm.lunchboxSuggestions).thenReturn(const []);
    when(() => vm.resolveForNavigation('sauce')).thenReturn(sauce);
    when(() => vm.swapsOfPreviousWeek(any())).thenAnswer((_) async => [swap]);
    when(() => vm.setBox(any(), any())).thenAnswer((_) async => true);
  });

  tearDown(() async {
    SwappedDish.readAs(null);
    production.ServiceLocator.reset();
    await TestServiceLocator.reset();
  });

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: Builder(
          builder: (context) => TextButton(
            onPressed: () => openLunchboxFlow(
              context,
              vm: vm,
              day: DayOfWeek.mon,
              slot: MealSlot.lunch,
              roster: const [],
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Future<void> save(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('lunchbox-save')));
    await tester.pumpAndSettle();
  }

  testWidgets('picking it looks up what was swapped, asks about the swapped '
      'dish and stores the swap on the box', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const ValueKey('lunchbox-source-leftovers')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sås'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('${sv.commonAdd} (1)'));
    await tester.pumpAndSettle();
    await save(tester);

    // The recipe as written is free of gluten; the oat cream is not.
    expect(
      find.textContaining(sv.menuManualAddContains('Sås', 'gluten')),
      findsOneWidget,
    );
    verifyNever(() => vm.setBox(any(), any()));
    await tester.tap(find.text(sv.menuManualAddConfirm));
    await tester.pumpAndSettle();

    final box =
        verify(() => vm.setBox(at, captureAny())).captured.single as Lunchbox;
    expect(box.swaps, [swap]);
  });

  testWidgets('saving the same box again keeps its swaps and reads no week', (
    tester,
  ) async {
    when(() => vm.boxAt(DayOfWeek.mon, MealSlot.lunch)).thenReturn(
      Lunchbox(
        source: LunchboxSource.leftovers,
        fromPreviousWeek: true,
        recipeId: 'sauce',
        recipeTitle: 'Sås',
        swaps: [swap],
      ),
    );

    await open(tester);
    await save(tester);
    await tester.tap(find.text(sv.menuManualAddConfirm));
    await tester.pumpAndSettle();

    final box =
        verify(() => vm.setBox(at, captureAny())).captured.single as Lunchbox;
    expect(box.swaps, [swap]);
    verifyNever(() => vm.swapsOfPreviousWeek(any()));
  });

  testWidgets('a dish whose recipe cannot be read is stored as not checked', (
    tester,
  ) async {
    when(() => vm.resolveForNavigation('sauce')).thenReturn(null);
    await open(tester);
    await tester.tap(find.byKey(const ValueKey('lunchbox-source-leftovers')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sås'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('${sv.commonAdd} (1)'));
    await tester.pumpAndSettle();
    await save(tester);

    final box =
        verify(() => vm.setBox(at, captureAny())).captured.single as Lunchbox;
    expect(box.swaps, const [BoxSwaps.unreadable]);
  });
}
