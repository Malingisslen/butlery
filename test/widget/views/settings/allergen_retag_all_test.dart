// BUT-2704: "Uppdatera alla recept" reads the whole library once and saves for
// a long time after. A recipe edited or deleted meanwhile must not come back as
// it was, one the app does not hold in memory must still be updated, and every
// save goes through saveRetagged (ingredient ids and personal tag rules).

import 'package:firebase_auth/firebase_auth.dart' show User;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as prod;
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/auth_service.dart';
import 'package:butlery/services/tagging/ingredient_lookup_service.dart';
import 'package:butlery/services/tagging/tagging_service.dart';
import 'package:butlery/services/unified/operations/personal_recipe_operations.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/views/settings/allergen_preferences_view.dart';
import 'package:butlery/widgets/common/dialogs/retag_progress_dialog.dart';

import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/helpers/own_preferences_stub.dart';
import '../../../infrastructure/helpers/registry_snapshot.dart';
import '../../../infrastructure/mocks/production_mocks.dart'
    show FakePermissionService, MockUserService;

class _Recipes extends Mock implements UnifiedRecipeService {}

class _Auth extends Mock implements AuthService {}

class _User extends Mock implements User {}

void main() {
  final sv = AppLocalizationsSv();
  late TaggingService tagging;
  late _Auth auth;
  late _Recipes service;
  late List<Recipe> server;
  late List<Recipe> memory;
  late List<Recipe> saved;
  late void Function() onSaved;

  User signedIn(String uid) {
    final user = _User();
    when(() => user.uid).thenReturn(uid);
    return user;
  }

  setUpAll(() async {
    registerFallbackValue(RecipeFactory.build());
    tagging = TaggingService(
      lookupService: IngredientLookupService(
        ingredientRepository: await registrySnapshot(),
        userIngredientRepository: NoUserIngredients(),
      ),
      permissionService: FakePermissionService(),
    );
  });

  setUp(() async {
    await GetIt.instance.reset();
    server = [
      for (var i = 0; i < 13; i++)
        RecipeFactory.build(id: 'r$i', ingredients: ['1 dl mjölk']),
    ];
    memory = [...server];
    saved = [];
    onSaved = () {};

    final userService = MockUserService();
    stubOwnPreferences(userService, UserAllergenPreferences.none);
    auth = _Auth();
    final malin = signedIn('malin');
    when(() => auth.currentUser).thenReturn(malin);
    when(() => auth.isAuthenticated).thenReturn(true);

    service = _Recipes();
    when(() => service.personal).thenReturn(PersonalRecipeOperations(service));
    when(() => service.recipes).thenAnswer((_) => [...memory]);
    when(() => service.getRecipeById(any())).thenAnswer(
      (call) => memory
          .where((r) => r.id == call.positionalArguments.single)
          .firstOrNull,
    );
    when(
      () => service.fetchAllUserRecipes('malin'),
    ).thenAnswer((_) async => [...server]);
    Future<void> save(Invocation call) async {
      final recipe = call.positionalArguments.single as Recipe;
      saved.add(recipe);
      memory = [for (final r in memory) r.id == recipe.id ? recipe : r];
      onSaved();
    }

    when(() => service.saveRetagged(any())).thenAnswer(save);
    when(() => service.saveRecipeRaw(any())).thenAnswer(save);

    GetIt.instance
      ..registerSingleton<UserService>(userService)
      ..registerSingleton<AuthService>(auth)
      ..registerSingleton<TaggingService>(tagging)
      ..registerSingleton<UnifiedRecipeService>(service);
    prod.ServiceLocator.initialize(DIContainer());
  });

  tearDown(() async {
    prod.ServiceLocator.reset();
    await GetIt.instance.reset();
  });

  Future<void> updateAll(WidgetTester tester) async {
    tester.view.physicalSize = const Size(900, 4000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        locale: const Locale('sv', 'SE'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: const AllergenPreferencesView(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(sv.allergenTabDisplay));
    await tester.pumpAndSettle();
    await tester.tap(find.text(sv.allergenRetagRow));
    // Two batches, with a second between them.
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  testWidgets('a recipe edited or deleted between two batches is not written '
      'back as it was, and each save runs the tag rules', (tester) async {
    onSaved = () {
      if (saved.length != 10) return;
      memory = [
        for (final r in memory)
          if (r.id == 'r11')
            r.copyWith(title: 'Nytt namn')
          else if (r.id != 'r12')
            r,
      ];
    };

    await updateAll(tester);

    expect(saved.map((r) => r.id), [for (var i = 0; i < 12; i++) 'r$i']);
    expect(saved.last.title, 'Nytt namn');
    expect(memory.map((r) => r.id), isNot(contains('r12')));
    for (final r in saved) {
      expect(r.tagResult!.allergenStatus['mjölk'], TriState.contains);
    }
    verify(() => service.saveRetagged(any())).called(12);
    verifyNever(() => service.saveRecipeRaw(any()));
    verify(() => service.fetchAllUserRecipes('malin')).called(1);
    expect(find.byType(RetagProgressDialog), findsNothing);
    expect(find.text(sv.retagRecipesRetagged(12)), findsOneWidget);
  });

  testWidgets('recipes the app holds only on the server are updated too', (
    tester,
  ) async {
    memory = memory.take(5).toList();

    await updateAll(tester);

    expect(saved.map((r) => r.id), [for (final r in server) r.id]);
  });

  testWidgets('nothing more is saved after another account signs in', (
    tester,
  ) async {
    memory = [];
    final johan = signedIn('johan');
    onSaved = () {
      if (saved.length != 10) return;
      when(() => auth.currentUser).thenReturn(johan);
    };

    await updateAll(tester);

    expect(saved, hasLength(10));
  });
}
