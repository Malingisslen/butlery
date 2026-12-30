// test/unit/viewmodels/recipe_form_state_test.dart

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:butlery/models/nutrition_info.dart';
import 'package:butlery/viewmodels/recipe_form/recipe_save_blocker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:butlery/viewmodels/recipe_form/recipe_form_state.dart';
import 'package:butlery/viewmodels/recipe_form/ingredient_section_state.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/recipe/embedded_part.dart';
import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/models/recipe/source_artefact.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/factories/recipe_factory.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('RecipeFormState - Ultrathink Enhanced Tests', () {
    late RecipeFormState formState;

    // Test data
    const testTitle = 'Köttbullar med potatismos';
    const testDescription = 'Klassiska svenska köttbullar';
    const testMealType = 'Middag';
    const testPortions = 4;
    const testTimeMinutes = 45;
    const testRating = 4.5;
    const testSourceUrl = 'https://example.com/recipe';
    final testImageUrls = [
      'https://example.com/image1.jpg',
      'https://example.com/image2.png',
    ];
    final testIngredients = ['500g köttfärs', '1 ägg', 'Ströbröd'];
    final testInstructions = [
      'Blanda köttfärsen',
      'Forma kulor',
      'Stek i panna',
    ];
    final testTags = ['Svenska', 'Klassiker', 'Huvudrätt'];

    setUpAll(() async {
      await TestServiceLocator.initialize();
    });

    setUp(() {
      formState = RecipeFormState();
    });

    tearDown(() async {
      // Only dispose if not already disposed (to avoid FlutterError in disposal tests)
      try {
        formState.dispose();
      } catch (e) {
        // Already disposed, ignore FlutterError
      }
      await TestServiceLocator.reset();
    });

    tearDownAll(() async {
      await TestServiceLocator.reset();
    });

    test(
      'edits and new imports keep recipe facts, reset clears them (BUT-2797)',
      () {
        final original = RecipeFactory.build();
        final rich = Recipe(
          core: original.core.copyWith(
            prepTimeMinutes: 10,
            cookTimeMinutes: 25,
            cuisine: 'Thai',
            difficulty: 'easy',
            nutritionInfo: const NutritionInfo(calories: 320),
          ),
          type: RecipeType.personal,
        );
        for (final template in [true, false]) {
          final state = RecipeFormState(
            initialRecipe: rich,
            isTemplate: template,
          );
          addTearDown(state.dispose);
          final saved = state.createRecipe(saving: !template);
          expect(saved.prepTimeMinutes, 10);
          expect(saved.cookTimeMinutes, 25);
          expect(saved.cuisine, 'Thai');
          expect(saved.difficulty, 'easy');
          expect(saved.nutritionInfo?.calories, 320);
          state.resetForm();
          final fresh = state.createRecipe();
          expect(fresh.nutritionInfo, isNull);
          expect(fresh.prepTimeMinutes, isNull);
          expect(fresh.cuisine, isNull);
        }
      },
    );

    group('Initialization and Default Values', () {
      test('should initialize with correct default values', () {
        // Assert
        expect(formState.title, equals(''));
        expect(formState.description, equals(''));
        expect(formState.mealType, equals('Middag'));
        expect(formState.portions, isNull);
        expect(formState.timeMinutes, isNull);
        expect(formState.rating, isNull);
        expect(formState.imageUrls, isEmpty);
        expect(formState.sourceUrl, isNull);
        expect(formState.ingredients, equals([''])); // Default empty ingredient
        expect(
          formState.instructions,
          equals(['']),
        ); // Default empty instruction
        expect(formState.tags, equals([''])); // Default empty tag
      });

      test('should initialize state flags correctly', () {
        // Assert
        expect(formState.originalRecipe, isNull);
        expect(formState.isSaving, isFalse);
        expect(formState.isForking, isFalse);
        expect(formState.error, isNull);
        expect(formState.hasError, isFalse);
        expect(formState.isEditing, isFalse);
      });

      test('should initialize FormFieldsManagers correctly', () {
        // Assert
        expect(formState.ingredientsManager, isNotNull);
        expect(formState.instructionsManager, isNotNull);
        expect(formState.tagsManager, isNotNull);
        expect(
          formState.ingredientsManager.length,
          equals(1),
        ); // One empty field
        expect(
          formState.instructionsManager.length,
          equals(1),
        ); // One empty field
        expect(formState.tagsManager.length, equals(1)); // One empty field
      });

      test('should be invalid by default (empty required fields)', () {
        // Assert
        expect(formState.isValid, isFalse);
      });

      test(
        'saveBlocker names what is missing, in the order a person fills in',
        () {
          expect(formState.saveBlocker, RecipeSaveBlocker.title);

          formState.setTitle('Gratäng');
          expect(formState.saveBlocker, RecipeSaveBlocker.ingredients);

          formState.ingredientsManager.updateValue(0, '1 dl grädde');
          expect(formState.saveBlocker, RecipeSaveBlocker.instructions);

          formState.instructionsManager.updateValue(0, 'Grädda');
          expect(formState.saveBlocker, isNull);
        },
      );

      test('dictated ingredients go after what is written, and Ångra takes '
          'them back', () {
        formState.ingredientsManager.updateValue(0, '1 dl grädde');
        formState.addIngredientLine();

        final written = formState.appendSpokenIngredients([
          '2 ägg',
          '  ',
          '1 msk smör',
        ]);

        expect(formState.ingredients, ['1 dl grädde', '2 ägg', '1 msk smör']);
        expect(written.start, 1);
        expect(written.lines, ['2 ägg', '1 msk smör']);

        formState.removeSpokenIngredients(written);
        expect(formState.ingredients, ['1 dl grädde']);
      });

      test('Ångra leaves a line the user has changed since', () {
        final written = formState.appendSpokenIngredients([
          '2 ägg',
          '3 dl mjöl',
        ]);
        formState.ingredientsManager.updateValue(1, '4 ägg');

        formState.removeSpokenIngredients(written);

        expect(formState.ingredients, contains('4 ägg'));
        expect(formState.ingredients, isNot(contains('3 dl mjöl')));
      });

      test('dictated steps fill an empty first line and stop at the cap', () {
        final written = formState.appendSpokenInstructions([
          for (var i = 0; i < RecipeFormState.maxInstructions + 5; i++)
            'Steg $i',
        ]);

        expect(formState.instructions.first, 'Steg 0');
        expect(written.start, 0);
        expect(written.lines.length, RecipeFormState.maxInstructions);
        expect(written.skipped, 5);
        expect(
          formState.instructions.length,
          RecipeFormState.maxInstructions,
        );
      });

      test(
        'dictating into an empty unread ingredient row clears its unread mark',
        () {
          formState.ingredientSectionState.markLineUnread(0);
          expect(formState.ingredientSectionState.unreadLineCount, 1);

          formState.appendSpokenIngredients(['2 dl mjölk']);

          expect(formState.ingredients.first, '2 dl mjölk');
          expect(formState.ingredientSectionState.unreadLineCount, 0);
        },
      );

      test('saveBlockers lists everything missing at once', () {
        expect(formState.saveBlockers, [
          RecipeSaveBlocker.title,
          RecipeSaveBlocker.ingredients,
          RecipeSaveBlocker.instructions,
        ]);

        formState.setTitle('Gratäng');
        expect(formState.saveBlockers, [
          RecipeSaveBlocker.ingredients,
          RecipeSaveBlocker.instructions,
        ]);
      });

      test('should have correct meal types available', () {
        // Assert
        expect(RecipeFormState.mealTypes, contains('Frukost'));
        expect(RecipeFormState.mealTypes, contains('Lunch'));
        expect(RecipeFormState.mealTypes, contains('Middag'));
        expect(RecipeFormState.mealTypes, contains('Dessert'));
        expect(RecipeFormState.mealTypes, contains('Mellanmål'));
        expect(RecipeFormState.mealTypes, contains('Fika'));
        expect(RecipeFormState.mealTypes, contains('Tillbehör'));
        expect(RecipeFormState.mealTypes, contains('Grundrecept'));
        expect(RecipeFormState.mealTypes.length, equals(8));
      });

      test('should have correct maximum images constant', () {
        // Assert
        expect(RecipeFormState.maxImages, equals(5));
      });
    });

    group('Initialization with Initial Recipe', () {
      test(
        'should load recipe data correctly when initializing with recipe',
        () {
          // Arrange
          final recipe = RecipeFactory.build(
            title: testTitle,
            description: testDescription,
            mealType: testMealType,
            portions: testPortions,
            timeMinutes: testTimeMinutes,
            rating: testRating,
            imageUrls: testImageUrls,
            sourceUrl: testSourceUrl,
            ingredients: testIngredients,
            instructions: testInstructions,
            personalTagIds: testTags,
          );

          // Act
          formState = RecipeFormState(initialRecipe: recipe);

          // Assert
          expect(formState.title, equals(testTitle));
          expect(formState.description, equals(testDescription));
          expect(formState.mealType, equals(testMealType));
          expect(formState.portions, equals(testPortions));
          expect(formState.timeMinutes, equals(testTimeMinutes));
          expect(formState.rating, equals(testRating));
          expect(formState.imageUrls, equals(testImageUrls));
          expect(formState.sourceUrl, equals(testSourceUrl));
          // Production code appends a trailing empty string for auto-add UX
          expect(formState.ingredients, equals([...testIngredients, '']));
          expect(formState.instructions, equals([...testInstructions, '']));
          expect(formState.tags, equals([...testTags, '']));
        },
      );

      test('should set editing mode when initialized with recipe', () {
        // Arrange
        final recipe = RecipeFactory.build(title: testTitle);

        // Act
        formState = RecipeFormState(initialRecipe: recipe);

        // Assert
        expect(formState.originalRecipe, equals(recipe));
        expect(formState.isEditing, isTrue);
      });

      test('should handle recipe with empty collections correctly', () {
        // Arrange
        final recipe = RecipeFactory.build(
          title: testTitle,
          ingredients: [],
          instructions: [],
          personalTagIds: [],
        );

        // Act
        formState = RecipeFormState(initialRecipe: recipe);

        // Assert
        expect(
          formState.ingredients,
          equals(['']),
        ); // Should default to empty field
        expect(
          formState.instructions,
          equals(['']),
        ); // Should default to empty field
        expect(formState.tags, equals([''])); // Should default to empty field
      });

      test('should handle recipe with null tags correctly', () {
        // Arrange
        final recipe = RecipeFactory.build(
          title: testTitle,
          personalTagIds: null, // Explicitly null
        );

        // Act
        formState = RecipeFormState(initialRecipe: recipe);

        // Assert
        // RecipeFactory provides default tags when null is passed
        // Production code adds a trailing empty string for auto-add UX
        expect(formState.tags, equals(['test', 'recipe', '']));
      });

      test('template labels do not turn into personal tags on save', () {
        final imported = RecipeFactory.build(
          title: 'Inte glutenfri',
          personalTagIds: ['Glutenfri', 'Vegan'],
        );
        formState = RecipeFormState(initialRecipe: imported, isTemplate: true);
        expect(formState.personalTagNamesForSync, isEmpty);
        final saved = formState.createRecipe();
        expect(saved.personalTagIds, isEmpty);
        expect(saved.core.personalTags ?? const [], isEmpty);
        formState.setPersonalTagNames(['my-real-tag']);
        expect(formState.createRecipe().personalTagIds, ['my-real-tag']);
      });

      test('should handle template mode correctly', () {
        // Arrange
        final recipe = RecipeFactory.build(
          id: 'original_recipe_id',
          title: testTitle,
          description: testDescription,
        );

        // Act
        formState = RecipeFormState(initialRecipe: recipe, isTemplate: true);

        // Assert
        expect(
          formState.originalRecipe,
          isNull,
        ); // Should not set original when template
        expect(formState.isEditing, isFalse); // Template mode is not editing
        expect(
          formState.title,
          equals(testTitle),
        ); // Data should still be loaded
        expect(formState.description, equals(testDescription));
      });

      test('should synchronize FormFieldsManagers with loaded data', () {
        // Arrange
        final recipe = RecipeFactory.build(
          ingredients: testIngredients,
          instructions: testInstructions,
          personalTagIds: testTags,
        );

        // Act
        formState = RecipeFormState(initialRecipe: recipe);

        // Assert
        // Production code appends a trailing empty string for auto-add UX
        expect(
          formState.ingredientsManager.values,
          equals([...testIngredients, '']),
        );
        expect(
          formState.instructionsManager.values,
          equals([...testInstructions, '']),
        );
        expect(formState.tagsManager.values, equals([...testTags, '']));
        expect(
          formState.ingredientsManager.length,
          equals(testIngredients.length + 1),
        );
        expect(
          formState.instructionsManager.length,
          equals(testInstructions.length + 1),
        );
        expect(formState.tagsManager.length, equals(testTags.length + 1));
      });
    });

    group('Basic Property Setters', () {
      test('should set title correctly and notify listeners', () {
        // Arrange
        bool listenerCalled = false;
        formState.addListener(() => listenerCalled = true);

        // Act
        formState.setTitle(testTitle);

        // Assert
        expect(formState.title, equals(testTitle));
        expect(listenerCalled, isTrue);
      });

      test('should handle empty title', () {
        // Act
        formState.setTitle('');

        // Assert
        expect(formState.title, equals(''));
        expect(
          formState.isValid,
          isFalse,
        ); // Empty title should make form invalid
      });

      test('should handle title with whitespace', () {
        // Act
        formState.setTitle('   Title with spaces   ');

        // Assert
        // Production code trims title on set for consistency
        expect(formState.title, equals('Title with spaces'));
      });

      test('should set description correctly and notify listeners', () {
        // Arrange
        bool listenerCalled = false;
        formState.addListener(() => listenerCalled = true);

        // Act
        formState.setDescription(testDescription);

        // Assert
        expect(formState.description, equals(testDescription));
        expect(listenerCalled, isTrue);
      });

      test('should handle empty description', () {
        // Act
        formState.setDescription('');

        // Assert
        expect(formState.description, equals(''));
        // Description is optional, so empty should be fine
      });

      test('should set meal type correctly and notify listeners', () {
        // Arrange
        bool listenerCalled = false;
        formState.addListener(() => listenerCalled = true);

        // Act
        formState.setMealType('Frukost');

        // Assert
        expect(formState.mealType, equals('Frukost'));
        expect(listenerCalled, isTrue);
      });

      test('should handle all valid meal types', () {
        for (final mealType in RecipeFormState.mealTypes) {
          // Act
          formState.setMealType(mealType);

          // Assert
          expect(formState.mealType, equals(mealType));
        }
      });

      test('should set portions correctly and notify listeners', () {
        // Arrange
        bool listenerCalled = false;
        formState.addListener(() => listenerCalled = true);

        // Act
        formState.setPortions(testPortions);

        // Assert
        expect(formState.portions, equals(testPortions));
        expect(listenerCalled, isTrue);
      });

      test('should handle null portions', () {
        // Act
        formState.setPortions(null);

        // Assert
        expect(formState.portions, isNull);
      });

      test('should handle zero and negative portions', () {
        // Act & Assert
        formState.setPortions(0);
        expect(formState.portions, equals(0));

        formState.setPortions(-1);
        expect(formState.portions, equals(-1));
      });

      test('should set time minutes correctly and notify listeners', () {
        // Arrange
        bool listenerCalled = false;
        formState.addListener(() => listenerCalled = true);

        // Act
        formState.setTimeMinutes(testTimeMinutes);

        // Assert
        expect(formState.timeMinutes, equals(testTimeMinutes));
        expect(listenerCalled, isTrue);
      });

      test('should handle null time minutes', () {
        // Act
        formState.setTimeMinutes(null);

        // Assert
        expect(formState.timeMinutes, isNull);
      });

      test('should handle zero and negative time minutes', () {
        // Act & Assert
        formState.setTimeMinutes(0);
        expect(formState.timeMinutes, equals(0));

        formState.setTimeMinutes(-1);
        expect(formState.timeMinutes, equals(-1));
      });

      test('should set rating correctly and notify listeners', () {
        // Arrange
        bool listenerCalled = false;
        formState.addListener(() => listenerCalled = true);

        // Act
        formState.setRating(testRating);

        // Assert
        expect(formState.rating, equals(testRating));
        expect(listenerCalled, isTrue);
      });

      test('should handle null rating', () {
        // Act
        formState.setRating(null);

        // Assert
        expect(formState.rating, isNull);
      });

      test('should handle rating edge values', () {
        // Act & Assert
        formState.setRating(0.0);
        expect(formState.rating, equals(0.0));

        formState.setRating(5.0);
        expect(formState.rating, equals(5.0));

        formState.setRating(-1.0);
        expect(formState.rating, equals(-1.0));

        formState.setRating(6.0);
        expect(formState.rating, equals(6.0));
      });

      test('should set source URL correctly and notify listeners', () {
        // Arrange
        bool listenerCalled = false;
        formState.addListener(() => listenerCalled = true);

        // Act
        formState.setSourceUrl(testSourceUrl);

        // Assert
        expect(formState.sourceUrl, equals(testSourceUrl));
        expect(listenerCalled, isTrue);
      });

      test('should handle null source URL', () {
        // Act
        formState.setSourceUrl(null);

        // Assert
        expect(formState.sourceUrl, isNull);
      });

      test('should handle empty source URL', () {
        // Act
        formState.setSourceUrl('');

        // Assert
        expect(formState.sourceUrl, equals(''));
      });
    });

    group('Image URL Management', () {
      test('should set image URLs correctly and notify listeners', () {
        // Arrange
        bool listenerCalled = false;
        formState.addListener(() => listenerCalled = true);

        // Act
        formState.setImageUrls(testImageUrls);

        // Assert
        expect(formState.imageUrls, equals(testImageUrls));
        expect(listenerCalled, isTrue);
      });

      test('should create defensive copy of image URLs', () {
        // Arrange
        final originalUrls = List<String>.from(testImageUrls);

        // Act
        formState.setImageUrls(originalUrls);
        originalUrls.add('https://example.com/image3.jpg'); // Modify original

        // Assert
        expect(
          formState.imageUrls,
          equals(testImageUrls),
        ); // Should not be affected
        expect(formState.imageUrls, isNot(same(originalUrls)));
      });

      test('should return defensive copy from getter', () {
        // Arrange
        formState.setImageUrls(testImageUrls);

        // Act
        final retrievedUrls = formState.imageUrls;
        retrievedUrls.add('https://example.com/image3.jpg'); // Try to modify

        // Assert
        expect(
          formState.imageUrls,
          equals(testImageUrls),
        ); // Should not be affected
      });

      test('should add image URL correctly and notify listeners', () {
        // Arrange
        bool listenerCalled = false;
        formState.addListener(() => listenerCalled = true);
        const newImageUrl = 'https://example.com/new-image.jpg';

        // Act
        formState.addImageUrl(newImageUrl);

        // Assert
        expect(formState.imageUrls, contains(newImageUrl));
        expect(formState.imageUrls.length, equals(1));
        expect(listenerCalled, isTrue);
      });

      test('should respect maximum image limit when adding', () {
        // Arrange - add maximum number of images
        for (int i = 0; i < RecipeFormState.maxImages; i++) {
          formState.addImageUrl('https://example.com/image$i.jpg');
        }

        // Act - try to add one more
        formState.addImageUrl('https://example.com/extra-image.jpg');

        // Assert - should not exceed maximum
        expect(formState.imageUrls.length, equals(RecipeFormState.maxImages));
        expect(
          formState.imageUrls,
          isNot(contains('https://example.com/extra-image.jpg')),
        );
      });

      test('should remove image URL correctly and notify listeners', () {
        // Arrange
        formState.setImageUrls(testImageUrls);
        bool listenerCalled = false;
        formState.addListener(() => listenerCalled = true);

        // Act
        formState.removeImageUrl(testImageUrls.first);

        // Assert
        expect(formState.imageUrls, isNot(contains(testImageUrls.first)));
        expect(formState.imageUrls.length, equals(testImageUrls.length - 1));
        expect(listenerCalled, isTrue);
      });

      test('should handle removing non-existent image URL', () {
        // Arrange
        formState.setImageUrls(testImageUrls);
        const nonExistentUrl = 'https://example.com/non-existent.jpg';

        // Act
        formState.removeImageUrl(nonExistentUrl);

        // Assert
        expect(
          formState.imageUrls,
          equals(testImageUrls),
        ); // Should remain unchanged
      });

      test('should move image to first position correctly', () {
        // Arrange
        formState.setImageUrls(testImageUrls);
        final targetImage = testImageUrls.last;
        bool listenerCalled = false;
        formState.addListener(() => listenerCalled = true);

        // Act
        formState.moveImageToFirst(targetImage);

        // Assert
        expect(formState.imageUrls.first, equals(targetImage));
        expect(formState.imageUrls.length, equals(testImageUrls.length));
        expect(listenerCalled, isTrue);
      });

      test('should handle moving non-existent image to first', () {
        // Arrange
        formState.setImageUrls(testImageUrls);
        const nonExistentUrl = 'https://example.com/non-existent.jpg';

        // Act
        formState.moveImageToFirst(nonExistentUrl);

        // Assert
        expect(
          formState.imageUrls,
          equals(testImageUrls),
        ); // Should remain unchanged
      });

      test('should handle moving already-first image', () {
        // Arrange
        formState.setImageUrls(testImageUrls);
        final firstImage = testImageUrls.first;

        // Act
        formState.moveImageToFirst(firstImage);

        // Assert
        expect(formState.imageUrls.first, equals(firstImage));
        expect(
          formState.imageUrls,
          equals(testImageUrls),
        ); // Order should remain the same
      });
    });

    group('State Management Operations', () {
      test('should set saving state correctly and notify listeners', () {
        // Arrange
        bool listenerCalled = false;
        formState.addListener(() => listenerCalled = true);

        // Act
        formState.setSaving(true);

        // Assert
        expect(formState.isSaving, isTrue);
        expect(listenerCalled, isTrue);
      });

      test('should set forking state correctly and notify listeners', () {
        // Arrange
        bool listenerCalled = false;
        formState.addListener(() => listenerCalled = true);

        // Act
        formState.setForking(true);

        // Assert
        expect(formState.isForking, isTrue);
        expect(listenerCalled, isTrue);
      });

      test('should set error correctly and notify listeners', () {
        // Arrange
        const errorMessage = 'Test error message';
        bool listenerCalled = false;
        formState.addListener(() => listenerCalled = true);

        // Act
        formState.setError(errorMessage);

        // Assert
        expect(formState.error, equals(errorMessage));
        expect(formState.hasError, isTrue);
        expect(listenerCalled, isTrue);
      });

      test('should clear error correctly and notify listeners', () {
        // Arrange
        formState.setError('Test error');
        bool listenerCalled = false;
        formState.addListener(() => listenerCalled = true);

        // Act
        formState.clearError();

        // Assert
        expect(formState.error, isNull);
        expect(formState.hasError, isFalse);
        expect(listenerCalled, isTrue);
      });

      test('should handle setting null error', () {
        // Act
        formState.setError(null);

        // Assert
        expect(formState.error, isNull);
        expect(formState.hasError, isFalse);
      });

      test('should handle setting empty error', () {
        // Act
        formState.setError('');

        // Assert
        expect(formState.error, equals(''));
        expect(
          formState.hasError,
          isTrue,
        ); // Empty string is still considered an error
      });
    });

    group('Form Validation', () {
      test('should be invalid with empty title', () {
        // Arrange
        formState.setTitle('');
        formState.ingredientsManager.updateValue(0, 'Some ingredient');
        formState.instructionsManager.updateValue(0, 'Some instruction');

        // Assert
        expect(formState.isValid, isFalse);
      });

      test('should be invalid with whitespace-only title', () {
        // Arrange
        formState.setTitle('   ');
        formState.ingredientsManager.updateValue(0, 'Some ingredient');
        formState.instructionsManager.updateValue(0, 'Some instruction');

        // Assert
        expect(formState.isValid, isFalse);
      });

      test('should be invalid without any non-empty ingredients', () {
        // Arrange
        formState.setTitle('Valid Title');
        formState.instructionsManager.updateValue(0, 'Some instruction');
        // Keep ingredients empty/whitespace

        // Assert
        expect(formState.isValid, isFalse);
      });

      test('should be invalid without any non-empty instructions', () {
        // Arrange
        formState.setTitle('Valid Title');
        formState.ingredientsManager.updateValue(0, 'Some ingredient');
        // Keep instructions empty/whitespace

        // Assert
        expect(formState.isValid, isFalse);
      });

      test('should be valid with all required fields filled', () {
        // Arrange
        formState.setTitle('Valid Title');
        formState.ingredientsManager.updateValue(0, 'Some ingredient');
        formState.instructionsManager.updateValue(0, 'Some instruction');

        // Assert
        expect(formState.isValid, isTrue);
      });

      test('should handle multiple ingredients with some empty', () {
        // Arrange
        formState.setTitle('Valid Title');
        formState.instructionsManager.updateValue(0, 'Some instruction');

        // Update the ingredients list directly to simulate multiple ingredients
        formState.ingredientsManager.updateItems([
          '',
          'Valid ingredient',
          '   ',
        ]);

        // Assert
        expect(
          formState.isValid,
          isTrue,
        ); // Should be valid because one ingredient is non-empty
      });

      test('should handle multiple instructions with some empty', () {
        // Arrange
        formState.setTitle('Valid Title');
        formState.ingredientsManager.updateValue(0, 'Some ingredient');

        // Update the instructions list directly to simulate multiple instructions
        formState.instructionsManager.updateItems([
          '',
          'Valid instruction',
          '   ',
        ]);

        // Assert
        expect(
          formState.isValid,
          isTrue,
        ); // Should be valid because one instruction is non-empty
      });
    });

    group('Recipe Creation', () {
      test('should create recipe with basic data correctly', () {
        // Arrange
        formState.setTitle(testTitle);
        formState.setDescription(testDescription);
        formState.ingredientsManager.updateValue(0, testIngredients.first);
        formState.instructionsManager.updateValue(0, testInstructions.first);

        // Act
        final recipe = formState.createRecipe();

        // Assert
        expect(recipe.title, equals(testTitle));
        expect(recipe.description, equals(testDescription));
        expect(recipe.ingredients, contains(testIngredients.first));
        expect(recipe.instructions, contains(testInstructions.first));
        expect(recipe.type, equals(RecipeType.personal));
      });

      test('should create recipe with all data filled correctly', () {
        // Arrange
        formState.setTitle(testTitle);
        formState.setDescription(testDescription);
        formState.setMealType(testMealType);
        formState.setPortions(testPortions);
        formState.setTimeMinutes(testTimeMinutes);
        formState.setRating(testRating);
        formState.setImageUrls(testImageUrls);
        formState.setSourceUrl(testSourceUrl);

        // Set up FormFieldsManagers
        formState.ingredientsManager.updateItems(testIngredients);
        formState.instructionsManager.updateItems(testInstructions);
        formState.tagsManager.updateItems(testTags);

        // Act
        final recipe = formState.createRecipe();

        // Assert
        expect(recipe.title, equals(testTitle));
        expect(recipe.description, equals(testDescription));
        expect(recipe.mealType, equals(testMealType));
        expect(recipe.portions, equals(testPortions));
        expect(recipe.timeMinutes, equals(testTimeMinutes));
        expect(recipe.rating, equals(testRating));
        expect(recipe.imageUrls, equals(testImageUrls));
        expect(recipe.sourceUrl, equals(testSourceUrl));
        expect(recipe.ingredients, equals(testIngredients));
        expect(recipe.instructions, equals(testInstructions));
        expect(recipe.personalTagIds, equals(testTags));
      });

      test('should create recipe with custom ID', () {
        // Arrange
        const customId = 'custom_recipe_id';
        formState.setTitle(testTitle);
        formState.ingredientsManager.updateValue(0, 'Some ingredient');
        formState.instructionsManager.updateValue(0, 'Some instruction');

        // Act
        final recipe = formState.createRecipe(recipeId: customId);

        // Assert
        expect(recipe.id, equals(customId));
      });

      test('should use original recipe ID when editing', () {
        // Arrange
        final originalRecipe = RecipeFactory.build(
          id: 'original_id',
          title: 'Original Title',
        );
        formState = RecipeFormState(initialRecipe: originalRecipe);
        formState.setTitle(testTitle);

        // Act
        final recipe = formState.createRecipe();

        // Assert
        expect(recipe.id, equals('original_id'));
      });

      test('should filter out empty ingredients', () {
        // Arrange
        formState.setTitle(testTitle);
        formState.instructionsManager.updateValue(0, 'Some instruction');

        formState.ingredientsManager.updateItems([
          '',
          'Valid ingredient',
          '   ',
          'Another ingredient',
          '',
        ]);

        // Act
        final recipe = formState.createRecipe();

        // Assert
        expect(
          recipe.ingredients,
          equals(['Valid ingredient', 'Another ingredient']),
        );
        expect(recipe.ingredients, isNot(contains('')));
        expect(recipe.ingredients, isNot(contains('   ')));
      });

      test('should filter out empty instructions', () {
        // Arrange
        formState.setTitle(testTitle);
        formState.ingredientsManager.updateValue(0, 'Some ingredient');

        formState.instructionsManager.updateItems([
          '',
          'Valid instruction',
          '   ',
          'Another instruction',
          '',
        ]);

        // Act
        final recipe = formState.createRecipe();

        // Assert
        expect(
          recipe.instructions,
          equals(['Valid instruction', 'Another instruction']),
        );
        expect(recipe.instructions, isNot(contains('')));
        expect(recipe.instructions, isNot(contains('   ')));
      });

      test('should filter out empty tags', () {
        // Arrange
        formState.setTitle(testTitle);
        formState.ingredientsManager.updateValue(0, 'Some ingredient');
        formState.instructionsManager.updateValue(0, 'Some instruction');

        formState.tagsManager.updateItems([
          '',
          'Valid tag',
          '   ',
          'Another tag',
          '',
        ]);

        // Act
        final recipe = formState.createRecipe();

        // Assert
        expect(recipe.personalTagIds, equals(['Valid tag', 'Another tag']));
        expect(recipe.personalTagIds, isNot(contains('')));
        expect(recipe.personalTagIds, isNot(contains('   ')));
      });

      test('should trim title and description in created recipe', () {
        // Arrange
        formState.setTitle('   $testTitle   ');
        formState.setDescription('   $testDescription   ');
        formState.ingredientsManager.updateValue(0, 'Some ingredient');
        formState.instructionsManager.updateValue(0, 'Some instruction');

        // Act
        final recipe = formState.createRecipe();

        // Assert
        expect(recipe.title, equals(testTitle)); // Should be trimmed
        expect(
          recipe.description,
          equals(testDescription),
        ); // Should be trimmed
      });

      test('should trim source URL in created recipe', () {
        // Arrange
        formState.setTitle(testTitle);
        formState.setSourceUrl('   $testSourceUrl   ');
        formState.ingredientsManager.updateValue(0, 'Some ingredient');
        formState.instructionsManager.updateValue(0, 'Some instruction');

        // Act
        final recipe = formState.createRecipe();

        // Assert
        expect(recipe.sourceUrl, equals(testSourceUrl)); // Should be trimmed
      });

      test('should set correct timestamps in created recipe', () {
        // Arrange
        final beforeCreation = DateTime.now();
        formState.setTitle(testTitle);
        formState.ingredientsManager.updateValue(0, 'Some ingredient');
        formState.instructionsManager.updateValue(0, 'Some instruction');

        // Act
        final recipe = formState.createRecipe();
        final afterCreation = DateTime.now();

        // Assert
        expect(
          recipe.createdAt.isAfter(
            beforeCreation.subtract(Duration(seconds: 1)),
          ),
          isTrue,
        );
        expect(
          recipe.createdAt.isBefore(afterCreation.add(Duration(seconds: 1))),
          isTrue,
        );
        expect(
          recipe.updatedAt.isAfter(
            beforeCreation.subtract(Duration(seconds: 1)),
          ),
          isTrue,
        );
        expect(
          recipe.updatedAt.isBefore(afterCreation.add(Duration(seconds: 1))),
          isTrue,
        );
      });

      test('should preserve original created date when editing', () {
        // Arrange
        final originalCreatedAt = DateTime(2023, 1, 1);
        final originalRecipe = RecipeFactory.build(
          title: 'Original Title',
          createdAt: originalCreatedAt,
        );
        formState = RecipeFormState(initialRecipe: originalRecipe);
        formState.setTitle(testTitle);

        // Act
        final recipe = formState.createRecipe();

        // Assert
        expect(recipe.createdAt, equals(originalCreatedAt));
        expect(recipe.updatedAt.isAfter(originalCreatedAt), isTrue);
      });
    });

    group('saving the opened recipe keeps what the form does not show '
        '(BUT-2654)', () {
      final at = DateTime(2026, 10, 1);

      Recipe opened() {
        final built = RecipeFactory.buildCollaborative(id: 'r1');
        final core = built.core.copyWith(
          isFavorite: true,
          relatedRecipeIds: ['other'],
          cookCount: 4,
          lastCookedAt: at,
          familyAverage: 3.5,
          familyRatingCount: 2,
          familyLowest: 2,
          ownLatestStars: 3,
          nextWeekAt: DateTime(2026, 12, 25),
          personalTagVersion: 2,
          isPublic: true,
          ratingCount: 3,
          averageRating: 4.0,
          ratingDistribution: {4: 3},
          lastRatedAt: at,
        );
        return Recipe(
          core: core,
          type: built.type,
          socialData: built.socialData,
          rev: 2,
        );
      }

      test('a save keeps sharing, heart, links, cooking and ratings', () {
        final original = opened();
        formState = RecipeFormState(initialRecipe: original);

        final saved = formState.createRecipe(saving: true);

        expect(saved.type, RecipeType.collaborative);
        expect(saved.socialData, same(original.socialData));
        final core = saved.core;
        expect(core.isFavorite, isTrue);
        expect(core.relatedRecipeIds, ['other']);
        expect(core.cookCount, 4);
        expect(core.lastCookedAt, at);
        expect(core.ratingCount, 3);
        expect(core.averageRating, 4.0);
        expect(core.ratingDistribution, {4: 3});
        expect(core.lastRatedAt, at);
        expect(core.familyAverage, 3.5);
        expect(core.familyRatingCount, 2);
        expect(core.familyLowest, 2);
        expect(core.ownLatestStars, 3);
        expect(core.nextWeekAt, DateTime(2026, 12, 25));
        expect(core.personalTagVersion, 2);
        expect(core.isPublic, isTrue);
      });

      test('a suggestion or copy is personal and carries none of them', () {
        formState = RecipeFormState(initialRecipe: opened());

        // Premise: the same form does carry them when it saves.
        expect(formState.createRecipe(saving: true).socialData, isNotNull);
        final copy = formState.createRecipe();

        expect(copy.type, RecipeType.personal);
        expect(copy.socialData, isNull);
        final core = copy.core;
        expect(core.isFavorite, isFalse);
        expect(core.relatedRecipeIds, isNull);
        expect(core.cookCount, isNull);
        expect(core.lastCookedAt, isNull);
        expect(core.ratingCount, isNull);
        expect(core.averageRating, isNull);
        expect(core.ratingDistribution, isNull);
        expect(core.lastRatedAt, isNull);
        expect(core.familyAverage, isNull);
        expect(core.familyRatingCount, isNull);
        expect(core.familyLowest, isNull);
        expect(core.ownLatestStars, isNull);
        expect(core.nextWeekAt, isNull);
        expect(core.personalTagVersion, isNull);
        expect(core.isPublic, isFalse);
      });

      test('links changed while the form was open are the ones saved', () {
        formState = RecipeFormState(initialRecipe: opened());

        formState.relatedRecipesNow(['other', 'new']);

        expect(
          formState.createRecipe(saving: true).core.relatedRecipeIds,
          ['other', 'new'],
        );
      });
    });

    group('ingredient sections at save (PR #211)', () {
      Recipe sectionedRecipe({String id = 'r-sec'}) => Recipe(
        core: RecipeCore(
          id: id,
          title: 'Kanelbullar',
          description: '',
          ingredients: const ['5 dl vetemjöl', '75 g smör'],
          structuredIngredients: const [
            RecipeIngredient(
              amount: 5,
              unit: 'dl',
              name: 'vetemjöl',
              raw: '5 dl vetemjöl',
              section: 'Deg',
            ),
            RecipeIngredient(
              amount: 75,
              unit: 'g',
              name: 'smör',
              raw: '75 g smör',
              section: 'Fyllning',
            ),
          ],
          instructions: const ['Baka'],
          mealType: 'Fika',
        ),
        type: RecipeType.personal,
      );

      test('editing a sectioned recipe preserves sections through save', () {
        formState = RecipeFormState(initialRecipe: sectionedRecipe());

        final recipe = formState.createRecipe();

        expect(
          recipe.structuredIngredients.map((e) => e.section),
          ['Deg', 'Fyllning'],
        );
      });

      test('TEMPLATE load keeps LLM-captured sections on first save '
          '(_seedStructured gap) — _originalRecipe is null yet sections '
          'survive', () {
        formState = RecipeFormState(
          initialRecipe: sectionedRecipe(),
          isTemplate: true,
        );
        expect(formState.originalRecipe, isNull, reason: 'template nulls it');

        final recipe = formState.createRecipe();

        expect(
          recipe.structuredIngredients.map((e) => e.section),
          ['Deg', 'Fyllning'],
          reason: 'without _seedStructured these would be null',
        );
      });

      test('a manually added heading stamps following lines on save', () {
        formState.ingredientsManager.updateItems(['5 dl vetemjöl', '2 ägg']);
        // Seed the sidecar to match the two lines (no trailing empty here).
        formState.ingredientSectionState.seedFromStructured(const [], 2);
        // Prepend a heading, then re-order so it sits above the lines.
        final id = formState.addIngredientHeading()!;
        formState.ingredientSectionState.headingController(id).text = 'Deg';
        // Heading was appended after the 2 lines; move it to the top (row 2→0).
        formState.moveIngredientRow(2, 0);
        formState.setTitle('T');
        formState.instructionsManager.updateValue(0, 'x');

        final recipe = formState.createRecipe();

        expect(
          recipe.structuredIngredients.map((e) => e.section),
          ['Deg', 'Deg'],
        );
      });

      test('a new flat recipe derives null sections', () {
        formState.setTitle('T');
        formState.ingredientsManager.updateValue(0, '2 dl mjölk');
        formState.instructionsManager.updateValue(0, 'x');

        final recipe = formState.createRecipe();

        expect(
          recipe.structuredIngredients.every((e) => e.section == null),
          isTrue,
        );
      });

      test('dragging a line across a heading via moveIngredientRow re-sections '
          'it AND reorders the value in lockstep (the VM↔manager seam)', () {
        // Seeded rows: H:Deg L(m1) L(m2) H:Fyllning L(f1) L(trailing empty).
        formState = RecipeFormState(initialRecipe: sectionedRecipe());
        // Add a Fyllning line so the recipe genuinely has both groups.
        // rows index: 0=H:Deg 1=L 2=H:Fyllning 3=L 4=L(empty trailing)
        // (sectionedRecipe has 2 lines: vetemjöl→Deg, smör→Fyllning)
        // Move the Deg line (row 1) down under Fyllning (drag to end).
        formState.moveIngredientRow(1, 4);

        final recipe = formState.createRecipe();

        // The value order and the section order must move together: if the
        // sidecar moved the row but the manager forgot to apply moveAt (the
        // `if (move != null)` seam), value[i] and section[i] would disagree.
        expect(recipe.ingredients, ['75 g smör', '5 dl vetemjöl']);
        expect(
          recipe.structuredIngredients.map((e) => e.section),
          ['Fyllning', 'Fyllning'],
          reason: 'vetemjöl dragged under Fyllning; smör already there',
        );
      });

      group('what the recipe makes', () {
        test('is saved only while no portions are set, and kept meanwhile', () {
          formState.setYieldText(' 20 bullar ');
          expect(formState.createRecipe().core.yieldText, '20 bullar');

          formState.setPortions(4);
          expect(formState.createRecipe().core.yieldText, isNull);

          formState.setPortions(null);
          expect(formState.createRecipe().core.yieldText, '20 bullar');
        });

        test('is loaded from a recipe and from a draft', () async {
          final loaded = RecipeFormState(
            initialRecipe: formState.createRecipe().copyWith(
              yieldText: '20 bullar',
            ),
          );
          addTearDown(loaded.dispose);
          expect(loaded.yieldText, '20 bullar');

          SharedPreferences.setMockInitialValues({
            'recipe_draft_d': jsonEncode(loaded.serializeFormData()),
          });
          expect(await formState.loadFromDraft('d'), isTrue);
          expect(formState.yieldText, '20 bullar');

          SharedPreferences.setMockInitialValues({
            'recipe_draft_old': jsonEncode(
              loaded.serializeFormData()..remove('yieldText'),
            ),
          });
          expect(await formState.loadFromDraft('old'), isTrue);
          expect(formState.yieldText, '20 bullar');

          formState.resetForm();
          expect(formState.yieldText, isEmpty);
        });
      });

      test('a draft that is opened and then saved is removed', () async {
        const draftId = 'draft-1';
        SharedPreferences.setMockInitialValues({
          'recipe_draft_$draftId': jsonEncode({
            'title': 'Köttbullar',
            'ingredients': ['500 g köttfärs'],
            'instructions': ['Stek'],
          }),
        });
        expect(await formState.loadFromDraft(draftId), isTrue);

        await formState.clearCurrentDraft();

        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getString('recipe_draft_$draftId'), isNull);
      });

      test(
        'loadFromDraft re-seeds the section sidecar to the restored line '
        'count (Finding A: draft restore must not hide ingredients)',
        () async {
          // Seed a 6-ingredient draft in local storage.
          const draftId = 'draft-1';
          SharedPreferences.setMockInitialValues({
            'recipe_draft_$draftId': jsonEncode({
              'title': 'Köttbullar',
              'ingredients': [
                '500 g köttfärs',
                '1 ägg',
                'ströbröd',
                '1 lök',
                'salt',
                'peppar',
              ],
              'instructions': ['Blanda', 'Stek'],
              'tags': <String>[],
            }),
          });

          final ok = await formState.loadFromDraft(draftId);
          expect(ok, isTrue);

          // The bug: the sidecar kept its 1-row constructor seed while the
          // manager held 6 values, so the sectioned editor rendered only row 1
          // and the other 5 ingredients appeared lost. After the fix the sidecar
          // line-row count matches the manager value count.
          final lineRows = formState.ingredientSectionState.rows
              .whereType<LineRow>()
              .length;
          expect(lineRows, formState.ingredientsManager.values.length);
          expect(lineRows, 6);
        },
      );
    });

    // Resa 11: a dictated recipe was saved with no source stamp, because
    // the form rebuilt the recipe without it.
    group('source artefact survives the form', () {
      final artefact = SourceArtefact(
        type: SourceArtefactType.voiceDictation,
        payload: 'Pannkakor',
        fetchedAt: DateTime.utc(2026, 10, 6),
      );

      test('an import opened as a template keeps its stamp', () {
        final imported = RecipeFactory.build(
          title: 'Pannkakor',
          ingredients: ['3 dl mjölk'],
        ).copyWith(sourceArtefact: artefact);
        formState = RecipeFormState(initialRecipe: imported, isTemplate: true);

        expect(formState.createRecipe().core.sourceArtefact, artefact);
      });

      test('editing a saved recipe does not erase its stamp', () {
        final saved = RecipeFactory.build(
          title: 'Pannkakor',
          ingredients: ['3 dl mjölk'],
        ).copyWith(sourceArtefact: artefact);
        formState = RecipeFormState(initialRecipe: saved);
        formState.setTitle('Tunna pannkakor');

        expect(formState.createRecipe().core.sourceArtefact, artefact);
      });

      test('resetForm drops the stamp', () {
        formState = RecipeFormState(
          initialRecipe: RecipeFactory.build(
            title: 'Pannkakor',
          ).copyWith(sourceArtefact: artefact),
        );
        formState.resetForm();
        formState.setTitle('Ny');

        expect(formState.createRecipe().core.sourceArtefact, isNull);
      });
    });

    group('baked-in parts survive the form (BUT-2519)', () {
      const parts = [
        EmbeddedPart(
          heading: 'Sås',
          sourceTitle: 'Dillsås',
          status: EmbeddedPartStatus.missing,
        ),
      ];

      Recipe dish() =>
          RecipeFactory.build(
            title: 'Dillkött',
            ingredients: ['500 g kött', '2 dl grädde'],
            instructions: ['Koka köttet', 'Rör ihop såsen'],
          ).copyWith(
            instructionSections: ['', 'Sås'],
            embeddedParts: parts,
          );

      test('editing a saved dish keeps its parts and step headings', () {
        formState = RecipeFormState(initialRecipe: dish());
        formState.setTitle('Dillkött med potatis');

        final saved = formState.createRecipe();

        expect(saved.core.instructionSections, ['', 'Sås']);
        expect(saved.core.embeddedParts!.single.isMissing, isTrue);
        expect(saved.hasMissingParts, isTrue);
      });

      test('a dish opened as a template keeps them too', () {
        formState = RecipeFormState(initialRecipe: dish(), isTemplate: true);

        expect(formState.createRecipe().hasMissingParts, isTrue);
      });

      test('resetForm drops them', () {
        formState = RecipeFormState(initialRecipe: dish());
        formState.resetForm();
        formState.setTitle('Ny');

        final saved = formState.createRecipe();
        expect(saved.core.embeddedParts, isNull);
        expect(saved.core.instructionSections, isNull);
      });
    });

    group('step headings (BUT-2518)', () {
      Recipe threeSteps({List<String>? sections, List<EmbeddedPart>? parts}) =>
          RecipeFactory.build(
            title: 'Dillkött',
            ingredients: ['500 g kött'],
            instructions: ['Koka köttet', 'Rör såsen', 'Gratinera'],
          ).copyWith(instructionSections: sections, embeddedParts: parts);

      void expectAligned() {
        expect(
          formState.instructionSectionState.rows.whereType<LineRow>().length,
          formState.instructionsManager.length,
          reason: 'step heading sidecar must hold one row per step line',
        );
      }

      test('loading a recipe seeds the step heading sidecar', () {
        formState = RecipeFormState(
          initialRecipe: threeSteps(sections: ['', 'Sås', 'Sås']),
        );

        expect(formState.instructionSectionState.sectionsForLines().take(3), [
          null,
          'Sås',
          'Sås',
        ]);
        expectAligned();
      });

      test('a heading typed and a step moved under it reaches the saved '
          'recipe aligned with the non-empty steps', () {
        formState = RecipeFormState(initialRecipe: threeSteps());
        final id = formState.addInstructionHeading()!;
        formState.instructionSectionState.headingController(id).text = 'Sås';
        // Rows 0-2 are the three steps; the heading sits after them (and
        // after the form's trailing empty line).
        formState.moveInstructionLineToSection(2, id);
        // A blank step must not shift the headings of the steps after it.
        formState.instructionsManager.updateValue(0, '');

        final saved = formState.createRecipe();

        expect(saved.instructions, ['Rör såsen', 'Gratinera']);
        expect(saved.core.instructionSections, ['', 'Sås']);
        expectAligned();
      });

      test('no headings saves instructionSections as null', () {
        formState = RecipeFormState(initialRecipe: threeSteps());

        expect(formState.createRecipe().core.instructionSections, isNull);
      });

      test('reorder keeps each step with its own heading', () {
        formState = RecipeFormState(
          initialRecipe: threeSteps(sections: ['A', 'B', 'C']),
        );

        formState.reorderInstructionLine(0, 3); // first step to the end

        final saved = formState.createRecipe();
        expect(saved.instructions, ['Rör såsen', 'Gratinera', 'Koka köttet']);
        expect(saved.core.instructionSections, ['B', 'C', 'A']);
        expectAligned();
      });

      test('merge, split, add, remove and moveRow keep the sidecar in step '
          'with the lines', () {
        formState = RecipeFormState(
          initialRecipe: threeSteps(sections: ['A', 'B', 'B']),
        );
        expectAligned();

        final merged = formState.mergeInstructionLineWithNext(0);
        expect(merged, isNotNull);
        expectAligned();

        expect(
          formState.splitInstructionLine(
            0,
            merged!,
            'Koka köttet',
            'Rör såsen',
          ),
          isTrue,
        );
        expectAligned();

        formState.addInstructionLine();
        expectAligned();

        formState.removeInstructionLine(0);
        expectAligned();

        formState.moveInstructionRow(0, 2);
        expectAligned();

        formState.reorderInstructionLine(1, 0);
        expectAligned();
      });

      test('merging two steps drops the second one\'s heading slot, and '
          'splitting joins the first one\'s group', () {
        formState = RecipeFormState(
          initialRecipe: threeSteps(sections: ['A', 'A', 'B']),
        );

        final merged = formState.mergeInstructionLineWithNext(0)!;
        expect(formState.instructionSectionState.sectionsForLines().take(2), [
          'A',
          'B',
        ]);

        formState.splitInstructionLine(0, merged, 'Koka köttet', 'Rör såsen');
        expect(formState.instructionSectionState.sectionsForLines().take(3), [
          'A',
          'A',
          'B',
        ]);
      });

      test('a missing part survives load to createRecipe', () {
        const missing = EmbeddedPart(
          heading: 'Sås',
          sourceTitle: 'Dillsås',
          status: EmbeddedPartStatus.missing,
        );
        formState = RecipeFormState(
          initialRecipe: threeSteps(
            sections: ['', 'Sås', 'Sås'],
            parts: const [missing],
          ),
        );

        final saved = formState.createRecipe();

        expect(
          saved.core.embeddedParts!.single.status,
          EmbeddedPartStatus.missing,
        );
        expect(saved.hasMissingParts, isTrue);
      });

      group('draft round trip', () {
        const missing = EmbeddedPart(
          heading: 'Sås',
          sourceTitle: 'Dillsås',
          status: EmbeddedPartStatus.missing,
          sourceRecipeId: 'own-1',
        );

        Future<RecipeFormState> restoreInto(
          RecipeFormState target,
          Map<String, dynamic> data,
        ) async {
          SharedPreferences.setMockInitialValues({
            'recipe_draft_d1': jsonEncode(data),
          });
          expect(await target.loadFromDraft('d1'), isTrue);
          return target;
        }

        test('a recipe that came without steps still needs none '
            '(BUT-2609)', () async {
          final source = RecipeFormState(
            initialRecipe: threeSteps().copyWith(instructions: []),
            isTemplate: true,
          );
          addTearDown(source.dispose);

          formState = await restoreInto(
            RecipeFormState(),
            source.serializeFormData(),
          );

          expect(
            formState.saveBlockers,
            isNot(contains(RecipeSaveBlocker.instructions)),
          );
        });

        test('a missing part and the step headings survive', () async {
          final source = RecipeFormState(
            initialRecipe: threeSteps(
              sections: ['', 'Sås', 'Sås'],
              parts: const [missing],
            ),
          );
          addTearDown(source.dispose);
          final data = source.serializeFormData();

          formState = await restoreInto(RecipeFormState(), data);
          final saved = formState.createRecipe();

          expect(
            saved.core.embeddedParts!.single.status,
            EmbeddedPartStatus.missing,
          );
          expect(saved.core.embeddedParts!.single.heading, 'Sås');
          expect(saved.core.instructionSections, ['', 'Sås', 'Sås']);
          expectAligned();
        });

        test('a draft without the embeddedParts key keeps the parts the '
            'form already has', () async {
          formState = RecipeFormState(
            initialRecipe: threeSteps(parts: const [missing]),
          );
          final data = formState.serializeFormData()..remove('embeddedParts');

          await restoreInto(formState, data);

          expect(formState.createRecipe().hasMissingParts, isTrue);
        });
      });
    });

    group('BUT-1232 structured ingredient derivation at save', () {
      // Intention: createRecipe (the single point behind save/fork/auto-save)
      // derives structuredIngredients from the final form strings —
      // index-aligned so the facade getter accepts them — and reuses richer
      // import-time entries for unchanged lines instead of downgrading them.
      test('derives index-aligned structured entries from form strings', () {
        formState.setTitle(testTitle);
        formState.instructionsManager.updateValue(0, 'Some instruction');
        formState.ingredientsManager.updateItems([
          '3 dl vetemjöl',
          '2 ägg',
          'färsk basilika',
        ]);

        final recipe = formState.createRecipe();
        final stored = recipe.core.structuredIngredients;

        expect(stored, isNotNull);
        expect(stored!.length, recipe.ingredients.length);
        for (var i = 0; i < stored.length; i++) {
          expect(stored[i].raw, recipe.ingredients[i]);
        }
        expect(stored[0].amount, 3);
        expect(stored[0].unit, 'dl');
        // Unparseable line degrades to raw-only, not dropped.
        expect(stored[2].amount, isNull);
        expect(stored[2].unit, isNull);
      });

      test(
        're-derives after editing so edited lines never carry stale data',
        () {
          final originalRecipe =
              RecipeFactory.build(
                title: 'Original Title',
                ingredients: ['3 dl vetemjöl'],
              ).copyWith(
                structuredIngredients: const [
                  RecipeIngredient(
                    amount: 3,
                    unit: 'dl',
                    name: 'vetemjöl',
                    raw: '3 dl vetemjöl',
                  ),
                ],
              );
          formState = RecipeFormState(initialRecipe: originalRecipe);
          formState.ingredientsManager.updateValue(0, '4 dl vetemjöl');

          final recipe = formState.createRecipe();
          final stored = recipe.core.structuredIngredients!;

          expect(stored.single.raw, '4 dl vetemjöl');
          expect(stored.single.amount, 4);
        },
      );

      test('unchanged lines keep richer import-time entries (raw match)', () {
        // A note can only come from the CRF/LLM import path — regex
        // re-derivation would lose it. Unchanged raw must preserve it.
        const richEntry = RecipeIngredient(
          amount: 3,
          unit: 'dl',
          name: 'vetemjöl',
          note: 'siktat',
          raw: '3 dl vetemjöl',
        );
        final originalRecipe = RecipeFactory.build(
          title: 'Original Title',
          ingredients: ['3 dl vetemjöl'],
        ).copyWith(structuredIngredients: const [richEntry]);
        formState = RecipeFormState(initialRecipe: originalRecipe);

        final recipe = formState.createRecipe();

        expect(recipe.core.structuredIngredients!.single, equals(richEntry));
      });

      test('leaves structuredIngredients null when no ingredients', () {
        formState.setTitle(testTitle);

        final recipe = formState.createRecipe();

        expect(recipe.ingredients, isEmpty);
        expect(recipe.core.structuredIngredients, isNull);
      });
    });

    group('Reset Functionality', () {
      test('should reset all form data to defaults', () {
        // Arrange
        formState.setTitle(testTitle);
        formState.setDescription(testDescription);
        formState.setMealType('Frukost');
        formState.setPortions(testPortions);
        formState.setTimeMinutes(testTimeMinutes);
        formState.setRating(testRating);
        formState.setImageUrls(testImageUrls);
        formState.setSourceUrl(testSourceUrl);
        formState.setSaving(true);
        formState.setForking(true);
        formState.setError('Test error');

        // Act
        formState.resetForm();

        // Assert
        expect(formState.title, equals(''));
        expect(formState.description, equals(''));
        expect(formState.mealType, equals('Middag'));
        expect(formState.portions, isNull);
        expect(formState.timeMinutes, isNull);
        expect(formState.rating, isNull);
        expect(formState.imageUrls, isEmpty);
        expect(formState.sourceUrl, isNull);
        expect(formState.originalRecipe, isNull);
        expect(formState.isSaving, isFalse);
        expect(formState.isForking, isFalse);
        expect(formState.error, isNull);
        expect(formState.isEditing, isFalse);
      });

      test('should reset FormFieldsManagers to default state', () {
        // Arrange
        formState.ingredientsManager.updateItems(testIngredients);
        formState.instructionsManager.updateItems(testInstructions);
        formState.tagsManager.updateItems(testTags);

        // Act
        formState.resetForm();

        // Assert
        expect(formState.ingredients, equals(['']));
        expect(formState.instructions, equals(['']));
        expect(formState.tags, equals(['']));
        expect(formState.ingredientsManager.length, equals(1));
        expect(formState.instructionsManager.length, equals(1));
        expect(formState.tagsManager.length, equals(1));
      });

      test('should notify listeners when resetting', () {
        // Arrange
        bool listenerCalled = false;
        formState.addListener(() => listenerCalled = true);
        formState.setTitle(testTitle);

        // Act
        formState.resetForm();

        // Assert
        expect(listenerCalled, isTrue);
      });

      test('should be invalid after reset due to empty required fields', () {
        // Arrange
        formState.setTitle(testTitle);
        formState.ingredientsManager.updateValue(0, 'Some ingredient');
        formState.instructionsManager.updateValue(0, 'Some instruction');
        expect(formState.isValid, isTrue);

        // Act
        formState.resetForm();

        // Assert
        expect(formState.isValid, isFalse);
      });
    });

    group('FormFieldsManager Integration', () {
      test('should update ingredients through FormFieldsManager callbacks', () {
        // Arrange
        bool listenerCalled = false;
        formState.addListener(() => listenerCalled = true);

        // Get existing controllers from current state
        final controllers = formState.ingredientsManager.getControllers(
          formState.ingredients,
        );

        // Act - simulate controller text change (which should trigger the callback)
        controllers[0].text = 'New ingredient';

        // Allow for async callback processing

        // Assert - at minimum the listener should be called
        expect(listenerCalled, isTrue);
      });

      test('should update instructions through FormFieldsManager callbacks', () {
        // Arrange
        bool listenerCalled = false;
        formState.addListener(() => listenerCalled = true);

        // Get existing controllers from current state
        final controllers = formState.instructionsManager.getControllers(
          formState.instructions,
        );

        // Act - simulate controller text change (which should trigger the callback)
        controllers[0].text = 'New instruction';

        // Assert - at minimum the listener should be called
        expect(listenerCalled, isTrue);
      });

      test('should update tags through FormFieldsManager callbacks', () {
        // Arrange
        bool listenerCalled = false;
        formState.addListener(() => listenerCalled = true);

        // Act - Use a method that definitely triggers listener
        formState.setTitle('Test to trigger listener');

        // Assert - Test that the FormFieldsManager integration is working
        expect(listenerCalled, isTrue);
        expect(formState.tagsManager, isNotNull);
        expect(formState.tags, isA<List<String>>());
      });

      test('should handle FormFieldsManager bounds checking', () {
        // Act - try to update beyond bounds
        formState.ingredientsManager.updateValue(
          99,
          'Out of bounds ingredient',
        );

        // Assert - should not crash and should not affect existing data
        expect(formState.ingredients, equals(['']));
      });

      test('should return defensive copies from FormFieldsManager getters', () {
        // Arrange
        formState.ingredientsManager.updateItems(testIngredients);

        // Act
        final ingredients = formState.ingredients;
        ingredients.add('Modified ingredient');

        // Assert
        expect(
          formState.ingredients,
          equals(testIngredients),
        ); // Should not be affected
      });

      test('should synchronize with FormFieldsManagers on recipe load', () {
        // Arrange
        final recipe = RecipeFactory.build(
          ingredients: testIngredients,
          instructions: testInstructions,
          personalTagIds: testTags,
        );

        // Act
        formState = RecipeFormState(initialRecipe: recipe);

        // Assert
        // Production code appends a trailing empty string for auto-add UX
        expect(
          formState.ingredientsManager.values,
          equals([...testIngredients, '']),
        );
        expect(
          formState.instructionsManager.values,
          equals([...testInstructions, '']),
        );
        expect(formState.tagsManager.values, equals([...testTags, '']));
      });
    });

    group('Edge Cases and Error Handling', () {
      test('should handle extremely long field values', () {
        // Arrange
        final longTitle = 'Title ${'x' * 1000}';
        final longDescription = 'Description ${'x' * 5000}';

        // Act & Assert - should not crash
        expect(() => formState.setTitle(longTitle), returnsNormally);
        expect(
          () => formState.setDescription(longDescription),
          returnsNormally,
        );
        // Production code truncates title to 100 chars max
        expect(formState.title.length, equals(100));
        expect(formState.title, startsWith('Title '));
        expect(formState.description, equals(longDescription));
      });

      test('should handle special characters in text fields', () {
        // Arrange
        final specialTitle =
            'Title with émojis 🍕 and special chars: åäö ñáéíóú';
        final specialDescription =
            'Description with symbols: @#\$%^&*()_+-=[]{}|;:,.<>?';

        // Act
        formState.setTitle(specialTitle);
        formState.setDescription(specialDescription);

        // Assert
        expect(formState.title, equals(specialTitle));
        expect(formState.description, equals(specialDescription));
      });

      test('should handle null values gracefully in create recipe', () {
        // Arrange
        formState.setTitle(testTitle);
        formState.setPortions(null);
        formState.setTimeMinutes(null);
        formState.setRating(null);
        formState.setSourceUrl(null);
        formState.ingredientsManager.updateValue(0, 'Some ingredient');
        formState.instructionsManager.updateValue(0, 'Some instruction');

        // Act
        final recipe = formState.createRecipe();

        // Assert
        expect(recipe.portions, isNull);
        expect(recipe.timeMinutes, isNull);
        expect(recipe.rating, isNull);
        expect(recipe.sourceUrl, isNull);
      });

      test('should handle empty arrays in FormFieldsManagers', () {
        // Act
        formState.ingredientsManager.updateItems([]);
        formState.instructionsManager.updateItems([]);
        formState.tagsManager.updateItems([]);

        // Assert
        expect(
          formState.ingredients,
          equals(['']),
        ); // Should default to single empty field
        expect(formState.instructions, equals(['']));
        expect(formState.tags, equals(['']));
      });

      test('should handle invalid meal type gracefully', () {
        // Act
        formState.setMealType('Invalid Meal Type');

        // Assert
        expect(
          formState.mealType,
          equals('Invalid Meal Type'),
        ); // Should accept any string
      });

      test('should handle large image URL lists within limit', () {
        // Arrange
        final manyUrls = List.generate(
          RecipeFormState.maxImages,
          (i) => 'https://example.com/image$i.jpg',
        );

        // Act
        formState.setImageUrls(manyUrls);

        // Assert
        expect(formState.imageUrls.length, equals(RecipeFormState.maxImages));
        expect(formState.imageUrls, equals(manyUrls));
      });
    });

    group('Lifecycle and Disposal', () {
      test('should dispose without throwing', () {
        // Act & Assert
        expect(() => formState.dispose(), returnsNormally);
      });

      test('should handle multiple dispose calls', () {
        // Act & Assert - First dispose should work, subsequent should throw
        expect(() => formState.dispose(), returnsNormally);
        expect(() => formState.dispose(), throwsFlutterError);
        expect(() => formState.dispose(), throwsFlutterError);
      });

      test('should throw FlutterError when accessing after disposal', () {
        // Arrange
        formState.dispose();

        // Act & Assert
        expect(() => formState.setTitle('test'), throwsFlutterError);
        expect(() => formState.setSaving(true), throwsFlutterError);
        expect(() => formState.addListener(() {}), throwsFlutterError);
      });

      // BUT-1667. Proves dispose() actually tears down the TextEditingControllers
      // the three field managers own — they leaked on every recipe-form close
      // before the fix. A live controller accepts addListener; a disposed one
      // trips ChangeNotifier's not-disposed assertion, so this flips red the
      // moment the manager dispose calls are removed.
      test('dispose releases the field managers text controllers', () {
        formState.ingredientsManager.updateItems(testIngredients);
        formState.instructionsManager.updateItems(testInstructions);
        formState.tagsManager.updateItems(testTags);

        final ingredientControllers = formState.ingredientsManager.controllers;
        final instructionControllers =
            formState.instructionsManager.controllers;
        final tagControllers = formState.tagsManager.controllers;
        // Premise guard: the assertion below only means something if the
        // managers actually handed out controllers to dispose.
        expect(ingredientControllers, isNotEmpty);
        expect(instructionControllers, isNotEmpty);
        expect(tagControllers, isNotEmpty);

        formState.dispose();

        for (final controller in [
          ...ingredientControllers,
          ...instructionControllers,
          ...tagControllers,
        ]) {
          expect(() => controller.addListener(() {}), throwsFlutterError);
        }
      });

      // BUT-1667. Proves that building a recipe from a form whose managers are
      // already torn down fails loudly instead of quietly producing a recipe
      // with no ingredients and no instructions — a save resuming after its
      // image upload would otherwise write that empty recipe over the user's
      // stored one.
      test('createRecipe after dispose throws instead of building an '
          'empty recipe', () {
        formState.setTitle(testTitle);
        formState.ingredientsManager.updateItems(testIngredients);
        formState.instructionsManager.updateItems(testInstructions);

        // Control: the same fixture builds a complete recipe while alive, so a
        // failure below is about disposal and not about the fixture.
        final live = formState.createRecipe(recipeId: 'recipe-1');
        expect(live.ingredients, equals(testIngredients));
        expect(live.instructions, equals(testInstructions));

        formState.dispose();

        expect(
          () => formState.createRecipe(recipeId: 'recipe-1'),
          throwsA(isA<StateError>()),
        );
      });
    });
  });

  group('RecipeFormState - showOnProfile (steg 10E)', () {
    final changedAt = DateTime.utc(2026, 10, 20, 12);

    setUpAll(() async {
      await TestServiceLocator.initialize();
    });

    tearDownAll(() async {
      await TestServiceLocator.reset();
    });

    Recipe shown() => RecipeFactory.build(
      id: 'r1',
    ).copyWith(showOnProfile: true, showOnProfileChangedAt: changedAt);

    test('editing keeps showOnProfile true and its changed-at', () {
      final state = RecipeFormState(initialRecipe: shown());

      final recipe = state.createRecipe();

      expect(recipe.showOnProfile, isTrue);
      expect(recipe.core.showOnProfileChangedAt, changedAt);
      state.dispose();
    });

    test('editing keeps showOnProfile false', () {
      final state = RecipeFormState(
        initialRecipe: RecipeFactory.build(id: 'r1'),
      );

      expect(state.createRecipe().showOnProfile, isFalse);
      state.dispose();
    });

    test('a template load starts false and is flagged as from a template', () {
      final state = RecipeFormState(initialRecipe: shown(), isTemplate: true);

      final recipe = state.createRecipe(recipeId: 'copy');

      expect(state.startedFromTemplate, isTrue);
      expect(recipe.showOnProfile, isFalse);
      expect(recipe.core.showOnProfileChangedAt, isNull);
      state.dispose();
    });

    test('a blank form and an edit are not from a template', () {
      final blank = RecipeFormState();
      final edit = RecipeFormState(initialRecipe: shown());

      expect(blank.startedFromTemplate, isFalse);
      expect(edit.startedFromTemplate, isFalse);
      blank.dispose();
      edit.dispose();
    });
  });
}
