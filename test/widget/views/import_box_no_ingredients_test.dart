/// BUT-2285: a text import that parsed no ingredient lines tells the recipe
/// form so, and the form explains the empty list instead of only greying out
/// save. The flag is computed here, at the hand-off, so it is pinned here.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/router/manual_entry_route.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/viewmodels/text_import_viewmodel.dart';
import 'package:butlery/views/smart_import_view.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../test_support/base_unit_test.dart';
import 'import_box_support.dart';

const _pasted = '2 dl mjölk\n3 ägg\nVispa ihop.';

Recipe _recipe(List<String> ingredients) => Recipe(
  core: RecipeCore(
    id: '',
    title: 'Pannkakor',
    description: '',
    ingredients: ingredients,
    instructions: const ['Vispa ihop.'],
    mealType: 'Middag',
  ),
  type: RecipeType.personal,
);

void main() {
  late MockTextImportViewModel vm;
  late List<RouteSettings> pushed;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await BaseUnitTest.setupUnit();
  });

  setUp(() async {
    await setUpImportBox();
    vm = textImportMock(inputText: _pasted);
    when(() => vm.parseText()).thenAnswer((_) async => true);
    TestServiceLocator.registerMock<TextImportViewModel>(vm);
    pushed = [];
  });

  tearDown(tearDownImportBox);

  tearDownAll(() async {
    await BaseUnitTest.teardownUnit();
  });

  Future<Map<String, Object?>> previewAndEdit(WidgetTester tester) async {
    await pumpImportBox(
      tester,
      const SmartImportView(initialText: _pasted),
      pushed: pushed,
    );
    await tester.tap(find.byKey(importButton));
    await tester.pumpAndSettle();

    final editor = pushed.single;
    expect(editor.name, Routes.manualEntry);
    return editor.arguments! as Map<String, Object?>;
  }

  testWidgets('a parse with only blank ingredient lines flags the editor', (
    tester,
  ) async {
    when(() => vm.parsedRecipe).thenReturn(_recipe(const ['  ']));

    final args = await previewAndEdit(tester);

    expect(args[ManualEntryRoute.importedWithoutIngredientsKey], isTrue);
  });

  testWidgets('a parse with an ingredient does not flag the editor', (
    tester,
  ) async {
    when(() => vm.parsedRecipe).thenReturn(_recipe(const ['6 dl mjölk']));

    final args = await previewAndEdit(tester);

    expect(args[ManualEntryRoute.importedWithoutIngredientsKey], isFalse);
  });

  testWidgets('the sides the import found are handed to the editor', (
    tester,
  ) async {
    when(() => vm.parsedRecipe).thenReturn(_recipe(const ['6 dl mjölk']));
    when(() => vm.relatedRecipeNames).thenReturn(['Pressgurka', 'Sås']);

    final args = await previewAndEdit(tester);

    expect(args[ManualEntryRoute.relatedRecipeNamesKey], ['Pressgurka', 'Sås']);
  });
}
