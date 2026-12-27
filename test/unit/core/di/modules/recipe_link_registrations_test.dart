/// BUT-681: the open links' production wiring, through the lambdas production
/// uses.
library;

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/modules/content_module.dart';
import 'package:butlery/core/di/modules/recipe_link_registrations.dart';
import 'package:butlery/core/providers/application_provider.dart' as prod;
import 'package:butlery/repositories/firestore_repository.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/interfaces/recipe_link_repository.dart';
import 'package:butlery/services/feature_flags/recipe_links_gate.dart';
import 'package:butlery/services/recipe/linked_recipe_service.dart';
import 'package:butlery/services/recipe/own_recipe_link_service.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';

import '../../../../infrastructure/di/test_service_locator.dart';
import '../../../../infrastructure/factories/linked_recipe_answer.dart';
import '../../../../infrastructure/factories/recipe_factory.dart';
import '../../../../infrastructure/mocks/production_mocks.dart';
import '../../../../test_support/base_unit_test.dart';

class _Firestore extends Mock implements FirestoreRepository {}

void main() {
  late GetIt container;

  setUp(() async => BaseUnitTest.setupUnitWithProductionLocator());

  tearDown(() async {
    await container.reset();
    await TestServiceLocator.reset();
  });

  test("a link of one's own opens the recipe from one's own library", () async {
    final auth = prod.ServiceLocator.get<AuthRepository>() as FakeAuthRepository
      ..setAuthState(
        user: FakeUser(uid: 'me'),
        userId: 'me',
        isAuthenticated: true,
      );
    final mine = RecipeFactory.build(id: 'my-stew', createdBy: 'me');
    final recipes = MockUnifiedRecipeService();
    when(
      () => recipes.fetchFriendRecipe(ownerId: 'me', recipeId: 'my-stew'),
    ).thenAnswer((_) async => mine);
    final global = GetIt.instance;
    if (global.isRegistered<UnifiedRecipeService>()) {
      global.unregister<UnifiedRecipeService>();
    }
    global.registerSingleton<UnifiedRecipeService>(recipes);

    final firestore = FakeFirebaseFirestore();
    await firestore.doc('users/me/recipe_links/my-stew').set({
      'code': linkedRecipeCode,
    });
    final firestoreRepository = _Firestore();
    when(() => firestoreRepository.firestore).thenReturn(firestore);

    container = GetIt.asNewInstance()
      ..registerSingleton<AuthRepository>(auth)
      ..registerSingleton<FirestoreRepository>(firestoreRepository);
    RecipeLinkRegistrations.register(container);

    final opened = await container<LinkedRecipeService>().open(
      linkedRecipeCode,
    );

    expect(opened.isOwn, isTrue);
    expect(opened.recipe, same(mine));

    // No feature flags here, so the sheet is off, but the row is still read.
    expect(container<RecipeLinksGate>().isOn, isFalse);
    final link = await container<OwnRecipeLinkService>().read('my-stew');
    expect(link!.code, linkedRecipeCode);
  });

  test('the content module says it provides them', () {
    container = GetIt.asNewInstance();
    expect(
      ContentModule().provides,
      containsAll([
        RecipeLinkRepository,
        LinkedRecipeService,
        RecipeLinksGate,
        OwnRecipeLinkService,
      ]),
    );
  });
}
