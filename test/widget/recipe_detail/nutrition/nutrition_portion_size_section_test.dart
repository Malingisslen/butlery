// Portionsstorlek in the nutrition table (Malin 2026-12-20): when a counted
// line follows the user's portion size, the table says which size is chosen
// and "Ändra portionsstorlek" opens the same sheet as Appinställningar; a
// saved pick recomputes the table. Without such a line neither shows.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/di/service_roles_registration.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/nutrition/portion_size.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/services/nutrition/nutrient_values.dart';
import 'package:butlery/services/nutrition/nutrition_calculator.dart';
import 'package:butlery/services/nutrition/nutrition_service.dart';
import 'package:butlery/services/nutrition/nutrition_table.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/viewmodels/nutrition_viewmodel.dart';
import 'package:butlery/views/recipe_detail/nutrition/nutrition_sheet.dart';

import '../../../infrastructure/helpers/widget_test_app.dart';

class _MockNutritionService extends Mock implements NutritionService {}

class _MockUserService extends Mock implements UserService {}

const _pasta = NutritionFood(
  id: 845,
  name: 'Pasta okokt',
  per100g: NutrientValues(kcal: 350),
);

Recipe _recipe() => Recipe(
  core: RecipeCore(
    id: 'r1',
    title: 'Pasta',
    description: '',
    ingredients: const ['4 port pasta'],
    instructions: const [],
    mealType: 'Middag',
    portions: 4,
  ),
  type: RecipeType.personal,
);

NutritionSummary _summary({required bool portionSized}) => NutritionSummary(
  total: const NutrientValues(kcal: 1050),
  basePortions: 4,
  lines: [
    NutritionLine(
      name: 'Pasta',
      storageKey: 'pasta',
      food: _pasta,
      grams: 300,
      status: NutritionLineStatus.estimated,
      amount: 300,
      amountUnit: 'g',
      amountSource: NutritionAmountSource.usual,
      portionSized: portionSized,
    ),
  ],
);

UserProfile _profile(PortionSize size) => UserProfile(
  uid: 'u1',
  displayName: 'Test',
  email: 't@example.com',
  joinedAt: DateTime(2024, 1, 1),
  lastActiveAt: DateTime(2024, 1, 1),
  portionSize: size,
);

void main() {
  final sv = AppLocalizationsSv();
  late _MockNutritionService nutrition;
  late _MockUserService userService;
  late PortionSize stored;

  setUpAll(() {
    registerFallbackValue(_recipe());
    registerFallbackValue(PortionSize.normal);
  });

  setUp(() async {
    await GetIt.instance.reset();
    ServiceLocator.reset();
    nutrition = _MockNutritionService();
    userService = _MockUserService();
    stored = PortionSize.normal;
    when(() => userService.addListener(any())).thenReturn(null);
    when(() => userService.removeListener(any())).thenReturn(null);
    when(
      () => userService.currentUserProfile,
    ).thenAnswer((_) => _profile(stored));
    when(() => userService.setPortionSize(any())).thenAnswer((call) async {
      stored = call.positionalArguments.single as PortionSize;
    });
    when(() => nutrition.table()).thenAnswer(
      (_) async => NutritionTable.fromJsonStrings(
        foodsJson: '{"version":"2026-01-01","foods":[]}',
        matchingJson: '{"ingredients":{}}',
      ),
    );

    final container = DIContainer();
    container.container.registerSingleton<UserService>(userService);
    if (!container.container.isRegistered<OwnProfileReader>()) {
      registerUserServiceRoles(container.container);
    }
    container.container.registerSingleton<NutritionService>(nutrition);
    ServiceLocator.initialize(container);
  });

  tearDown(() async {
    ServiceLocator.reset();
    await GetIt.instance.reset();
  });

  Future<NutritionViewModel> pumpSheet(WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final vm = NutritionViewModel(
      recipe: _recipe(),
      currentPortions: 4,
      service: nutrition,
    );
    addTearDown(vm.dispose);
    await vm.load();
    await tester.pumpWidget(
      createLocalizedTestApp(child: NutritionSheet(viewModel: vm)),
    );
    await tester.pumpAndSettle();
    return vm;
  }

  Finder overline(String size) =>
      find.text(sv.nutritionPortionSizeChosen(size).toUpperCase());

  testWidgets('a line that follows the portion size shows the chosen size '
      'and the change row; a saved pick recomputes the table', (tester) async {
    when(
      () => nutrition.summarize(any()),
    ).thenAnswer((_) async => _summary(portionSized: true));
    await pumpSheet(tester);

    expect(overline('Vanlig'), findsOneWidget);
    expect(find.text(sv.nutritionChangePortionSize), findsOneWidget);
    verify(() => nutrition.summarize(any())).called(1);

    await tester.tap(find.text(sv.nutritionChangePortionSize));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text('Stor'),
      ),
    );
    await tester.pumpAndSettle();

    verify(() => userService.setPortionSize(PortionSize.large)).called(1);
    verify(() => nutrition.summarize(any())).called(1);
    expect(overline('Stor'), findsOneWidget);
  });

  testWidgets('without such a line neither the size nor the row shows', (
    tester,
  ) async {
    when(
      () => nutrition.summarize(any()),
    ).thenAnswer((_) async => _summary(portionSized: false));
    await pumpSheet(tester);

    expect(find.text(sv.nutritionChangePortionSize), findsNothing);
    expect(overline('Vanlig'), findsNothing);
  });

  testWidgets('with no figure shown (a line could not be counted) the size '
      'and the change row still show', (tester) async {
    final withMissing = NutritionSummary(
      total: const NutrientValues(kcal: 1050),
      basePortions: 4,
      lines: [
        ..._summary(portionSized: true).lines,
        const NutritionLine(
          name: 'Saffran',
          storageKey: 'saffran',
          status: NutritionLineStatus.noMatch,
          amount: 1,
          amountUnit: 'krm',
        ),
      ],
    );
    // Premise: one of two lines counted keeps the figure hidden, so the sheet
    // takes its unreliable branch.
    expect(withMissing.isReliable, isFalse);
    expect(withMissing.hasPortionSizedLines, isTrue);
    when(
      () => nutrition.summarize(any()),
    ).thenAnswer((_) async => withMissing);
    await pumpSheet(tester);

    expect(find.text(sv.nutritionBasisPerPortion), findsNothing);
    expect(overline('Vanlig'), findsOneWidget);
    expect(find.text(sv.nutritionChangePortionSize), findsOneWidget);
  });
}
