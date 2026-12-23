/// BUT-2552: the duplicate question for a multi-recipe pick
/// ([ImportResultHandler.saveTicked]). Every question is answered before
/// anything is written, and a recipe the user does not answer about is not
/// saved.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/views/smart_import/import_result_handler.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/mocks/production_mocks.dart';

class _MockUserService extends Mock implements UserService {}

final _sv = AppLocalizationsSv();

Recipe _recipe(
  String id,
  String title, {
  List<String> ingredients = const ['ägg', 'mjöl', 'smör'],
  String? sourceUrl,
}) => Recipe(
  core: RecipeCore(
    id: id,
    title: title,
    description: '',
    ingredients: ingredients,
    instructions: const ['Blanda.'],
    mealType: 'Middag',
    sourceUrl: sourceUrl,
  ),
  type: RecipeType.personal,
);

/// What a finished [ImportResultHandler.saveTicked] call left behind.
class _Run {
  late BuildContext context;
  bool? wrote;
  final saveCalls = <List<Recipe>>[];
}

void main() {
  late MockUnifiedRecipeService service;

  // Disjoint from the incoming ingredients, so only the title lookup matches.
  final stored = _recipe(
    'stored',
    'Pannkakor',
    ingredients: const ['gammalt'],
  );
  final other = _recipe('other', 'Våfflor', ingredients: const ['gammal rad']);
  final duplicate = _recipe('new-1', 'Pannkakor');
  final fresh = _recipe(
    'new-2',
    'Fisksoppa',
    ingredients: const ['torsk', 'dill'],
  );

  setUpAll(() {
    production.ServiceLocator.initialize(DIContainer());
    registerFallbackValue(_recipe('fallback', 'fallback'));
  });

  setUp(() async {
    await TestServiceLocator.initialize();
    service =
        TestServiceLocator.get<UnifiedRecipeService>()
            as MockUnifiedRecipeService;
    service.setRecipeState(recipes: const [], isInitialized: true);
    when(() => service.findBySourceUrl(any())).thenAnswer((_) async => []);
    when(() => service.findByTitle(any())).thenAnswer((_) async => []);
    when(
      () => service.findByTitle('Pannkakor'),
    ).thenAnswer((_) async => [stored]);
    when(() => service.findByTitle('Våfflor')).thenAnswer((_) async => [other]);
    when(() => service.updateRecipe(any())).thenAnswer((_) async => true);
    when(() => service.deleteSourceText(any())).thenAnswer((_) async => true);
    final userService = _MockUserService();
    when(
      () => userService.allergenPreferences,
    ).thenReturn(UserAllergenPreferences.defaults);
    TestServiceLocator.registerMock<UserService>(userService);
  });

  tearDown(() async {
    await TestServiceLocator.reset();
  });

  Future<_Run> start(
    WidgetTester tester,
    List<Recipe> ticked, {
    List<Recipe>? parsed,
    Future<Recipe?> Function(Recipe)? prepareUpdate,
  }) async {
    final run = _Run();
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        locale: const Locale('sv'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        routes: {Routes.recipeDetail: (_) => const Text('detail')},
        home: Scaffold(
          body: Builder(
            builder: (c) {
              context = c;
              return const SizedBox();
            },
          ),
        ),
      ),
    );
    run.context = context;
    ImportResultHandler.saveTicked(
      context,
      ticked: ticked,
      parsed: parsed ?? ticked,
      save: (recipes) async {
        run.saveCalls.add(List.of(recipes));
        return true;
      },
      saveError: () => 'SPARFEL',
      prepareUpdate: prepareUpdate,
    ).then((value) => run.wrote = value);
    await tester.pumpAndSettle();
    return run;
  }

  Future<void> answer(WidgetTester tester, String button) async {
    await tester.tap(find.text(button));
    await tester.pumpAndSettle();
  }

  Future<void> dismiss(WidgetTester tester) async {
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();
  }

  List<Recipe> updated() =>
      verify(() => service.updateRecipe(captureAny())).captured.cast<Recipe>();

  testWidgets('"Behåll befintligt" leaves that recipe out and says so', (
    tester,
  ) async {
    final run = await start(tester, [duplicate, fresh]);
    await answer(tester, _sv.duplicateMergeKeepExisting);

    expect(run.wrote, isTrue);
    expect(run.saveCalls, [
      [fresh],
    ]);
    verifyNever(() => service.updateRecipe(any()));
    expect(
      find.textContaining(_sv.importSkippedDuplicates(1)),
      findsOneWidget,
    );
    expect(find.textContaining(_sv.importComplete(1, 0)), findsOneWidget);
  });

  testWidgets('"Spara som nytt" saves the duplicate with the others', (
    tester,
  ) async {
    final run = await start(tester, [duplicate, fresh]);
    await answer(tester, _sv.duplicateMergeSaveAsNew);

    expect(run.wrote, isTrue);
    expect(run.saveCalls.single, unorderedEquals([duplicate, fresh]));
    verifyNever(() => service.updateRecipe(any()));
  });

  testWidgets('"Ersätt med nytt" updates the stored recipe, clears its page '
      'text and saves only the others', (tester) async {
    final run = await start(tester, [duplicate, fresh]);
    await answer(tester, _sv.duplicateMergeReplaceWithNew);

    expect(run.saveCalls, [
      [fresh],
    ]);
    final written = updated().single;
    expect(written.id, 'stored');
    expect(written.ingredients, duplicate.ingredients);
    verify(() => service.deleteSourceText('stored')).called(1);
    expect(find.textContaining(_sv.importComplete(2, 0)), findsOneWidget);
    expect(find.text('detail'), findsNothing);
  });

  testWidgets('"Slå ihop" updates the stored recipe and keeps its page text', (
    tester,
  ) async {
    final run = await start(tester, [duplicate]);
    await answer(tester, _sv.duplicateMergeBestFields);

    expect(run.wrote, isTrue);
    expect(run.saveCalls, isEmpty, reason: 'nothing new to save');
    expect(updated().single.id, 'stored');
    verifyNever(() => service.deleteSourceText(any()));
  });

  testWidgets('what the import holds outside the recipe follows a replace', (
    tester,
  ) async {
    await start(
      tester,
      [duplicate],
      prepareUpdate: (r) async => r.copyWith(description: 'med skanning'),
    );
    await answer(tester, _sv.duplicateMergeReplaceWithNew);

    expect(updated().single.description, 'med skanning');
  });

  testWidgets('a scan that cannot be stored leaves the stored recipe alone', (
    tester,
  ) async {
    final run = await start(
      tester,
      [duplicate],
      prepareUpdate: (_) async => null,
    );
    await answer(tester, _sv.duplicateMergeReplaceWithNew);

    expect(run.wrote, isFalse);
    verifyNever(() => service.updateRecipe(any()));
  });

  testWidgets('a dismissed question leaves that recipe out', (tester) async {
    final run = await start(tester, [duplicate, fresh]);
    await dismiss(tester);

    expect(run.saveCalls, [
      [fresh],
    ]);
    verifyNever(() => service.updateRecipe(any()));
    expect(
      find.textContaining(_sv.importSkippedDuplicates(1)),
      findsOneWidget,
    );
  });

  testWidgets('every recipe skipped: nothing is written and save is not '
      'called', (tester) async {
    final run = await start(tester, [duplicate, _recipe('new-3', 'Våfflor')]);
    await answer(tester, _sv.duplicateMergeKeepExisting);
    await dismiss(tester);

    expect(run.wrote, isFalse);
    expect(run.saveCalls, isEmpty);
    verifyNever(() => service.updateRecipe(any()));
    expect(
      find.textContaining(_sv.importSkippedDuplicates(2)),
      findsOneWidget,
    );
  });

  testWidgets('nothing is written before the last question is answered', (
    tester,
  ) async {
    final run = await start(tester, [
      duplicate,
      fresh,
      _recipe('new-3', 'Våfflor'),
    ]);
    await answer(tester, _sv.duplicateMergeReplaceWithNew);

    expect(run.wrote, isNull);
    expect(run.saveCalls, isEmpty);
    verifyNever(() => service.updateRecipe(any()));
    expect(find.text(_sv.duplicateMergeSaveAsNew), findsOneWidget);

    await answer(tester, _sv.duplicateMergeKeepExisting);
    expect(run.saveCalls, [
      [fresh],
    ]);
    expect(updated().single.id, 'stored');
  });

  testWidgets('a refused update alone is a failure, not a success', (
    tester,
  ) async {
    when(() => service.updateRecipe(any())).thenAnswer((_) async => false);
    final run = await start(tester, [duplicate]);
    await answer(tester, _sv.duplicateMergeReplaceWithNew);

    expect(run.wrote, isFalse);
    expect(find.textContaining('SPARFEL'), findsOneWidget);
    expect(find.textContaining('Import klar'), findsNothing);
    verifyNever(() => service.deleteSourceText(any()));
  });

  testWidgets('a refused update beside a saved recipe counts as failed', (
    tester,
  ) async {
    when(() => service.updateRecipe(any())).thenAnswer((_) async => false);
    final run = await start(tester, [duplicate, fresh]);
    await answer(tester, _sv.duplicateMergeReplaceWithNew);

    expect(run.wrote, isTrue);
    expect(find.textContaining(_sv.importComplete(1, 1)), findsOneWidget);
  });

  // Recipes read off one page share its address without being the same recipe,
  // also when only one of them is ticked.
  testWidgets('an address shared by the parsed recipes finds no duplicate', (
    tester,
  ) async {
    const page = 'https://exempel.se/middagar';
    when(
      () => service.findBySourceUrl(page),
    ).thenAnswer((_) async => [stored]);
    final soup = _recipe('new-2', 'Fisksoppa', sourceUrl: page);

    final run = await start(
      tester,
      [soup],
      parsed: [
        soup,
        _recipe('new-3', 'Köttgryta', sourceUrl: page),
      ],
    );

    expect(find.text(_sv.duplicateMergeSaveAsNew), findsNothing);
    expect(run.saveCalls, [
      [soup],
    ]);
  });

  testWidgets('an address only one parsed recipe has does find it', (
    tester,
  ) async {
    const page = 'https://exempel.se/fisksoppa';
    when(
      () => service.findBySourceUrl(page),
    ).thenAnswer((_) async => [stored]);

    final run = await start(tester, [
      _recipe('new-2', 'Fisksoppa', sourceUrl: page),
    ]);

    expect(find.text(_sv.duplicateMergeSaveAsNew), findsOneWidget);
    expect(run.saveCalls, isEmpty);
  });

  // The second answer is about the same stored recipe, so it has to build on
  // the first one and not write over it from the old copy.
  testWidgets('two ticked matching one stored recipe: the second answer '
      'builds on the first, written once', (tester) async {
    final first = _recipe(
      'new-1',
      'Pannkakor',
      ingredients: const ['a', 'b', 'c'],
    );
    final second = _recipe('new-4', 'Pannkakor', ingredients: const ['x', 'y']);
    final run = await start(tester, [first, second]);

    await answer(tester, _sv.duplicateMergeReplaceWithNew);
    await answer(tester, _sv.duplicateMergeBestFields);

    expect(run.wrote, isTrue);
    // Merged onto the replaced copy, the three rows outnumber the two; merged
    // onto the stored one-row recipe, the two would have won.
    expect(updated().single.ingredients, ['a', 'b', 'c']);
    // The "Ersätt" still stands, so the old page text goes (ADR-0048).
    verify(() => service.deleteSourceText('stored')).called(1);
    expect(run.saveCalls, isEmpty);
  });

  testWidgets('a second saveTicked while one runs saves nothing', (
    tester,
  ) async {
    final run = await start(tester, [duplicate, fresh]);
    var secondSaves = 0;

    final second = await ImportResultHandler.saveTicked(
      run.context,
      ticked: [fresh],
      parsed: [fresh],
      save: (_) async {
        secondSaves++;
        return true;
      },
      saveError: () => 'SPARFEL',
    );

    expect(second, isFalse);
    expect(secondSaves, 0);
    await answer(tester, _sv.duplicateMergeKeepExisting);
    expect(run.saveCalls, [
      [fresh],
    ]);
  });
}
