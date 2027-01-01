// "Hantera taggar" stores what was changed and says so, with the way back
// (BUT-2483).

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/models/recipe/meal_types.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/choice_display.dart';
import 'package:butlery/models/tagging/tag_overrides.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/services/tagging/food_correction_sender.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/viewmodels/recipe_detail_viewmodel.dart';
import 'package:butlery/views/recipe_detail/recipe_tag_editing.dart';
import 'package:butlery/widgets/common/list/butlery_disclosure_row.dart';
import 'package:butlery/widgets/tagging/tag_editor_status_card.dart';

import '../../infrastructure/helpers/correction_reader.dart';
import '../../infrastructure/helpers/widget_test_app.dart';
import '../recipe/recipe_about_harness.dart';

class _MockProfile extends Mock implements OwnProfileReader {}

class _MockSender extends Mock implements FoodCorrectionSender {}

class _MockViewModel extends Mock implements RecipeDetailViewModel {}

void main() {
  late _MockViewModel viewModel;
  late List<TagOverrides> stored;
  late bool works;
  late _MockSender sender;
  late List<(Recipe, TagOverrides, TagOverrides)> told;

  setUpAll(() {
    registerFallbackValue(const TagOverrides());
    registerFallbackValue(aboutRecipe());
  });

  setUp(() async {
    await GetIt.instance.reset();
    ServiceLocator.reset();
    // The sheet lists the allergens the reader follows.
    final profile = _MockProfile();
    when(() => profile.currentUserProfile).thenReturn(
      UserProfile(
        uid: kViewerId,
        displayName: 'Test',
        email: 't@example.com',
        joinedAt: DateTime(2024),
        lastActiveAt: DateTime(2024),
        allergenPreferences: const UserAllergenPreferences(
          trackedAllergens: {'gluten'},
          trackedDietary: {},
        ),
      ),
    );
    final container = DIContainer();
    container.container.registerSingleton<OwnProfileReader>(profile);
    sender = _MockSender();
    told = [];
    when(
      () => sender.tagsCorrected(
        any(),
        before: any(named: 'before'),
        after: any(named: 'after'),
      ),
    ).thenAnswer((call) async {
      told.add((
        call.positionalArguments.single as Recipe,
        call.namedArguments[#before] as TagOverrides,
        call.namedArguments[#after] as TagOverrides,
      ));
    });
    container.container.registerSingleton<FoodCorrectionSender>(sender);
    ServiceLocator.initialize(container);
    addTearDown(() async {
      ServiceLocator.reset();
      await GetIt.instance.reset();
    });
    readRecipesAs(kViewerId);
    viewModel = _MockViewModel();
    stored = [];
    works = true;
    when(() => viewModel.recipe).thenReturn(
      aboutRecipe(tagResult: tagsOf({'gluten': TriState.free})),
    );
    when(() => viewModel.updateRecipeTagOverrides(any())).thenAnswer((
      call,
    ) async {
      stored.add(call.positionalArguments.single as TagOverrides);
      return works;
    });
  });

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => manageRecipeTags(context, viewModel),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Future<void> sayContains(WidgetTester tester) async {
    final row = find.byKey(
      TagEditorStatusCard.rowKey(ChoiceKeyKind.allergen, 'gluten'),
    );
    await tester.tap(
      find.descendant(of: row, matching: find.byType(ButleryDisclosureRow)),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(of: row, matching: find.text('Innehåller')).last,
    );
    await tester.pumpAndSettle();
  }

  Future<void> save(WidgetTester tester) async {
    await tester.tap(find.text(sv.commonSave));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  testWidgets('stores the correction, and undo stores what was before', (
    tester,
  ) async {
    await open(tester);
    await sayContains(tester);
    await save(tester);
    expect(stored.single.allergenOverrides, {'gluten': TriState.contains});
    expect(find.text(sv.tagSavedForRecipe), findsOne);

    await tester.tap(find.text(sv.commonUndo));
    await tester.pumpAndSettle();
    expect(stored.last.allergenOverrides, isEmpty);
  });

  testWidgets('a stored correction is told once, and undo tells nothing', (
    tester,
  ) async {
    await open(tester);
    await sayContains(tester);
    await save(tester);
    expect(told, hasLength(1));
    final (recipe, before, after) = told.single;
    expect(recipe.id, 'r1');
    expect(before.allergenOverrides, isEmpty);
    expect(after.allergenOverrides, {'gluten': TriState.contains});

    await tester.tap(find.text(sv.commonUndo));
    await tester.pumpAndSettle();
    expect(stored, hasLength(2));
    expect(told, hasLength(1));
  });

  testWidgets('a failed save is said and nothing is called saved', (
    tester,
  ) async {
    works = false;
    await open(tester);
    await sayContains(tester);
    await save(tester);
    expect(find.textContaining(sv.commonErrorOccurred), findsOne);
    expect(find.text(sv.tagSavedForRecipe), findsNothing);
    // Control: the save was tried.
    expect(stored, hasLength(1));
    expect(told, isEmpty);
  });

  testWidgets('saving without a change stores nothing', (tester) async {
    await open(tester);
    await save(tester);
    expect(stored, isEmpty);
  });

  testWidgets(
    'changing only mealType saves it without logging a food correction, and undo restores it (BUT-2793)',
    (tester) async {
      final savedMealTypes = <String?>[];
      when(
        () => viewModel.updateRecipeTagOverrides(
          any(),
          mealType: any(named: 'mealType'),
        ),
      ).thenAnswer((call) async {
        stored.add(call.positionalArguments.single as TagOverrides);
        savedMealTypes.add(call.namedArguments[#mealType] as String?);
        return works;
      });

      await open(tester);
      await tester.tap(
        find.byKey(const ValueKey('tag-editor-meal-type-Fika')),
      );
      await tester.pumpAndSettle();
      await save(tester);

      expect(savedMealTypes, [MealTypes.fika]);
      expect(told, isEmpty);
      expect(find.text(sv.tagSavedForRecipe), findsOne);

      await tester.tap(find.text(sv.commonUndo));
      await tester.pumpAndSettle();
      expect(savedMealTypes, [MealTypes.fika, MealTypes.lunch]);
    },
  );
}
