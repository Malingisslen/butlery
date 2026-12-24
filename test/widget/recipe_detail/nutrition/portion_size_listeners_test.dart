// Portionsstorlek follows the profile (Malin 2026-12-20): the settings row
// shows a size changed elsewhere once the profile notifies, and the recipe's
// nutrition is recomputed when the size changed and only then. The profile
// reader here is a real ChangeNotifier, so these run the listener wiring.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/models/nutrition/portion_size.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/services/nutrition/nutrient_values.dart';
import 'package:butlery/services/nutrition/nutrition_calculator.dart';
import 'package:butlery/services/nutrition/nutrition_service.dart';
import 'package:butlery/services/nutrition/nutrition_table.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/views/recipe_detail/nutrition/recipe_nutrition_section.dart';
import 'package:butlery/widgets/settings/portion_size_tile.dart';

import '../../../infrastructure/helpers/widget_test_app.dart';

class _MockNutritionService extends Mock implements NutritionService {}

/// The signed-in profile as a real notifier: [size] changes what it reads,
/// [notifyListeners] is what UserService does after any profile change.
class _Profile extends Fake
    with ChangeNotifier
    implements OwnProfileReader, OwnProfileEditor {
  PortionSize size = PortionSize.normal;

  @override
  UserProfile? get currentUserProfile => UserProfile(
    uid: 'u1',
    displayName: 'Test',
    email: 't@example.com',
    joinedAt: DateTime.utc(2026, 1, 1),
    lastActiveAt: DateTime.utc(2026, 1, 1),
    portionSize: size,
  );

  @override
  Future<void> setPortionSize(PortionSize size) async {
    this.size = size;
    notifyListeners();
  }
}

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

const _summary = NutritionSummary(
  total: NutrientValues(kcal: 1050),
  basePortions: 4,
  lines: [
    NutritionLine(
      name: 'Pasta',
      storageKey: 'pasta',
      food: NutritionFood(
        id: 845,
        name: 'Pasta okokt',
        per100g: NutrientValues(kcal: 350),
      ),
      grams: 300,
      status: NutritionLineStatus.estimated,
      amount: 300,
      amountUnit: 'g',
      amountSource: NutritionAmountSource.usual,
      portionSized: true,
    ),
  ],
);

void main() {
  late _Profile profile;
  late _MockNutritionService nutrition;

  setUpAll(() => registerFallbackValue(_recipe()));

  setUp(() async {
    await GetIt.instance.reset();
    ServiceLocator.reset();
    profile = _Profile();
    nutrition = _MockNutritionService();
    when(() => nutrition.summarize(any())).thenAnswer((_) async => _summary);
    when(() => nutrition.table()).thenAnswer(
      (_) async => NutritionTable.fromJsonStrings(
        foodsJson: '{"version":"2026-01-01","foods":[]}',
        matchingJson: '{"ingredients":{}}',
      ),
    );

    final container = DIContainer();
    container.container
      ..registerSingleton<OwnProfileReader>(profile)
      ..registerSingleton<OwnProfileEditor>(profile)
      ..registerSingleton<NutritionService>(nutrition);
    ServiceLocator.initialize(container);
  });

  tearDown(() async {
    ServiceLocator.reset();
    await GetIt.instance.reset();
  });

  testWidgets('the settings row shows Stor once the profile notifies a size '
      'changed elsewhere', (tester) async {
    await tester.pumpWidget(
      createLocalizedTestApp(child: const PortionSizeTile()),
    );
    await tester.pumpAndSettle();
    expect(find.text('Vanlig'), findsOneWidget);

    profile.size = PortionSize.large;
    profile.notifyListeners();
    await tester.pumpAndSettle();

    expect(find.text('Stor'), findsOneWidget);
    expect(find.text('Vanlig'), findsNothing);
  });

  testWidgets('the recipe recomputes its nutrition when the size changes, and '
      'not when the profile notifies with the same size', (tester) async {
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: SingleChildScrollView(
          child: RecipeNutritionSection(
            factRow: (link) => link ?? const SizedBox.shrink(),
            recipe: _recipe(),
            portions: 4,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    verify(() => nutrition.summarize(any())).called(1);

    profile.notifyListeners();
    await tester.pumpAndSettle();
    verifyNever(() => nutrition.summarize(any()));

    await profile.setPortionSize(PortionSize.large);
    await tester.pumpAndSettle();
    verify(() => nutrition.summarize(any())).called(1);

    profile.notifyListeners();
    await tester.pumpAndSettle();
    verifyNever(() => nutrition.summarize(any()));
  });
}
