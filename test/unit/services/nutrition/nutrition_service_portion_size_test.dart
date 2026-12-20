// NutritionService reads the user's portion size through the closure it is
// handed at every summary (Malin 2026-12-20), so a change counts on the next
// summary with no read of its own.

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/nutrition/portion_size.dart';
import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/repositories/interfaces/household_repository.dart';
import 'package:butlery/services/nutrition/nutrition_calculator.dart';
import 'package:butlery/services/nutrition/nutrition_service.dart';

class _MockHouseholdRepository extends Mock implements HouseholdRepository {}

/// Serves the bundled nutrition table from disk.
class _FileBundle extends AssetBundle {
  @override
  Future<ByteData> load(String key) => throw UnimplementedError(key);

  @override
  Future<String> loadString(String key, {bool cache = true}) async =>
      File(key).readAsStringSync();
}

Recipe _pastaRecipe() => Recipe(
  type: RecipeType.personal,
  core: RecipeCore(
    id: 'r1',
    title: 'Pasta',
    description: '',
    ingredients: const ['4 port pasta'],
    structuredIngredients: const [
      RecipeIngredient(
        amount: 4,
        unit: 'port',
        name: 'pasta',
        raw: '4 port pasta',
      ),
    ],
    instructions: const [],
    mealType: 'Middag',
    portions: 4,
  ),
);

void main() {
  late _MockHouseholdRepository households;
  late PortionSize current;
  late int reads;
  late NutritionService service;

  setUp(() {
    households = _MockHouseholdRepository();
    current = PortionSize.large;
    reads = 0;
    service = NutritionService(
      householdRepository: households,
      // Signed out: no household read, so only the table and the size count.
      currentUserId: () => null,
      portionSize: () {
        reads++;
        return current;
      },
      bundle: _FileBundle(),
    );
  });

  NutritionLine pastaLine(NutritionSummary summary) => summary.lines.single;

  test('Stor makes a "4 port" pasta line 390 g (75 g × 4 × 1.3)', () async {
    final line = pastaLine(await service.summarize(_pastaRecipe()));

    expect(line.grams, closeTo(390, 1e-9));
    expect(line.status, NutritionLineStatus.estimated);
    expect(line.portionSized, isTrue);
  });

  test('a later summary reads the size again after it changed', () async {
    final first = pastaLine(await service.summarize(_pastaRecipe()));
    expect(first.grams, closeTo(390, 1e-9));
    expect(reads, 1);

    current = PortionSize.small;
    final second = pastaLine(await service.summarize(_pastaRecipe()));

    expect(reads, 2);
    expect(second.grams, closeTo(225, 1e-9));
    verifyNever(() => households.getActiveForUser(any()));
  });

  test('without a closure the size is Vanlig', () async {
    final plain = NutritionService(
      householdRepository: households,
      currentUserId: () => null,
      bundle: _FileBundle(),
    );

    final line = pastaLine(await plain.summarize(_pastaRecipe()));

    expect(line.grams, 300);
  });
}
