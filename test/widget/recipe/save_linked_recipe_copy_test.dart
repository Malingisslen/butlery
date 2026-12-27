/// BUT-681: "Spara" on a recipe behind an open link, from the button's own
/// function to what is stored. The copy names nobody, holds no photo and no
/// link, and never reads as free from something nobody has checked.
library;

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/rate_limiting/rate_limiter.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/recipe/linked_recipe.dart';
import 'package:butlery/models/recipe/recipe_serialization.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/feature_flags/recipe_invitations_gate.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/tagging/allergen_verdict.dart';
import 'package:butlery/services/tagging/tag_generator.dart';
import 'package:butlery/services/tagging/tagging_service.dart';
import 'package:butlery/services/unified/modules/personal_recipe_module.dart';
import 'package:butlery/services/unified/types/recipe_types.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/widgets/recipe/save_others_copy.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/factories/linked_recipe_answer.dart';
import '../../infrastructure/factories/recipe_factory.dart';
import '../../infrastructure/mocks/production_mocks.dart';
import '../../test_support/base_unit_test.dart';

class _Tagging extends Mock implements TaggingService {}

class _Flags extends Mock implements FeatureFlagService {}

void main() {
  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    registerFallbackValue(RecipeFactory.build());
  });

  setUp(() async {
    await BaseUnitTest.setupUnitWithProductionLocator();
    RateLimiter().reset();
    TestServiceLocator.registerMock<PermissionService>(
      FakePermissionService()..setPermissionState(currentUserId: 'me'),
    );
  });

  tearDown(() async {
    RateLimiter().reset();
    await TestServiceLocator.reset();
  });

  Recipe linked([Map<String, Object?> changes = const {}]) =>
      LinkedRecipe.fromAnswer(linkedRecipeAnswer(changes)).recipe;

  /// Presses "Spara" and stores what it hands over, tagged by [tagging].
  /// Invitations are on, since a copy's "Från" is dropped anyway when off.
  Future<Recipe> save(
    WidgetTester tester,
    Recipe source, {
    TaggingService? tagging,
  }) async {
    final flags = _Flags();
    when(() => flags.isEnabled(any())).thenReturn(true);
    final module = PersonalRecipeModule(
      recipeRepository: MockRecipeRepository(),
      getCacheHelper: FakeJsonCacheHelper.new,
      getCurrentUserId: () => 'me',
      getCurrentUserDisplayName: () => 'Jag',
      setError: (_) {},
      notifyListeners: () {},
      getServiceAdapter: MockRecipeServiceAdapter.new,
      getFeatureFlags: () => null,
      getRealtimeSync: () => null,
      getAuditRepository: () => null,
      taggingService: tagging,
      invitationsGate: RecipeInvitationsGate(featureFlags: () => flags),
    );
    Recipe? handedOver;
    final personal = MockPersonalRecipeOperations();
    when(() => personal.addUnifiedRecipe(any())).thenAnswer((call) async {
      handedOver = call.positionalArguments.single as Recipe;
      return RecipeOperationResult.success();
    });
    final recipes = MockUnifiedRecipeService()
      ..setRecipeState(
        recipes: const [],
        isInitialized: true,
        personalOperations: personal,
      );
    when(
      () => recipes.fetchFriendRecipe(
        ownerId: any(named: 'ownerId'),
        recipeId: any(named: 'recipeId'),
      ),
    ).thenAnswer((_) async => null);
    TestServiceLocator.registerMock<UnifiedRecipeService>(recipes);

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('sv', 'SE'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  saveOthersRecipeCopy(context, source, fromProfile: false),
              child: const Text('run'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('run'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    final stored = await tester.runAsync(() async {
      expect(await module.createPersonalRecipeFrom(handedOver!), isNotNull);
      return module.popLastCreatedRecipe();
    });
    await tester.pump(const Duration(seconds: 10));
    return stored!;
  }

  void expectGlutenUnknown(Recipe recipe) => expect(
    AllergenVerdict.forAllergen(recipe, 'gluten').effective,
    TriState.unknown,
  );

  TaggingService answering(Future<TagResult?> Function() answer) {
    final tagging = _Tagging();
    when(() => tagging.generateTags(any())).thenAnswer((_) => answer());
    return tagging;
  }

  /// A tagger that has found every row and says free.
  TagResult free() => TagResult(
    tags: const {},
    allergenStatus: const {'gluten': TriState.free},
    dietaryStatus: const {},
    coverage: 1,
    unknownIngredients: const [],
    generatedAt: DateTime(2026, 12, 27),
    generatorVersion: kTagGeneratorVersion,
  );

  testWidgets('the copy is mine and names neither owner, link nor photo', (
    tester,
  ) async {
    final saved = await save(tester, linked());

    expect(saved.createdBy, 'me');
    expect(saved.ingredients, ['1 kg kalvkött', '3 dl grädde', '1 kvist dill']);
    expect(saved.core.structuredIngredients!.last.section, 'Sås');
    expect(saved.core.origin, isNull);
    expect(saved.imageUrls, isEmpty);
    for (final map in [
      RecipeSerialization.toFirestore(saved),
      RecipeSerialization.toDeviceJson(saved),
    ]) {
      expect(map.toString(), isNot(contains(linkedRecipeCode)));
      expect(map.toString(), isNot(contains('recipe_link')));
      expect(map.toString(), isNot(contains('butlery.se')));
    }
  });

  testWidgets('a page that put the photo on the recipe still saves none', (
    tester,
  ) async {
    const photo = 'https://butlery.se/r/$linkedRecipeCode/bild';
    final saved = await save(
      tester,
      linked().copyWith(imageUrls: [photo])..core.thumbnailUrl = photo,
    );

    expect(
      jsonEncode(saved.core.toJson()),
      isNot(contains(linkedRecipeCode)),
    );
  });

  testWidgets('without a tagger the copy is not checked', (tester) async {
    final saved = await save(tester, linked());

    expect(saved.tagResult, isNull);
    expectGlutenUnknown(saved);
  });

  testWidgets('a tagger that throws or answers nothing leaves it not checked', (
    tester,
  ) async {
    for (final tagging in [
      answering(() async => throw StateError('down')),
      answering(() async => null),
    ]) {
      final saved = await save(tester, linked(), tagging: tagging);

      expect(saved.tagResult?.generatorVersion, 'failed');
      expectGlutenUnknown(saved);
    }
  });

  testWidgets('a missing part keeps the copy from ever reading as free', (
    tester,
  ) async {
    final whole = await save(
      tester,
      linked(),
      tagging: answering(() async => free()),
    );
    expect(
      AllergenVerdict.forAllergen(whole, 'gluten').effective,
      TriState.free,
      reason: 'premise: the same tagger does say free of a whole recipe',
    );

    final saved = await save(
      tester,
      linked({
        'missingParts': ['Pot au feu'],
      }),
      tagging: answering(() async => free()),
    );

    expect(saved.core.embeddedParts!.single.isMissing, isTrue);
    expectGlutenUnknown(saved);
  });
}
