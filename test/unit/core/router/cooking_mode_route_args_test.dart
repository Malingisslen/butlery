/// R-87: the amount in the cooking-mode route arguments reaches the view.
library;

import 'package:firebase_auth_platform_interface/firebase_auth_platform_interface.dart'; // ignore: depend_on_referenced_packages
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_core_platform_interface/test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

import 'package:butlery/core/bootstrap/handlers/app_shell_readiness.dart';
import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/router/app_router.dart';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/guest_needs.dart';
import 'package:butlery/models/recipe/batch_size.dart';
import 'package:butlery/views/cooking_mode_view.dart';

import '../../../infrastructure/factories/recipe_factory.dart';

// The route is behind sign-in, so the router needs a signed-in Firebase user.
class _SignedInAuth extends Mock
    with MockPlatformInterfaceMixin
    implements FirebaseAuthPlatform {}

class _User extends Mock
    with MockPlatformInterfaceMixin
    implements UserPlatform {}

class _Context extends Mock implements BuildContext {}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    setupFirebaseCoreMocks();
    final app = await Firebase.initializeApp();
    final auth = _SignedInAuth();
    final user = _User();
    when(() => user.uid).thenReturn('u1');
    // Stubbing what FirebaseAuth itself calls.
    // ignore: invalid_use_of_protected_member
    when(() => auth.delegateFor(app: app)).thenReturn(auth);
    when(
      // ignore: invalid_use_of_protected_member
      () => auth.setInitialValues(
        currentUser: any(named: 'currentUser'),
        languageCode: any(named: 'languageCode'),
      ),
    ).thenReturn(auth);
    when(() => auth.currentUser).thenReturn(user);
    FirebaseAuthPlatform.instance = auth;
    AppShellReadiness.markReady('u1');
  });

  tearDownAll(AppShellReadiness.reset);

  test('cooking mode gets the amount from the route arguments', () {
    final recipe = RecipeFactory.build(portions: null);

    final route =
        AppRouter.generateRoute(
              RouteSettings(
                name: Routes.cookingMode,
                arguments: <String, dynamic>{
                  'recipe': recipe,
                  'batch': BatchSize.two,
                  'chosenPortions': 6,
                },
              ),
            )
            as MaterialPageRoute<dynamic>;
    final page = route.builder(_Context());

    expect(page, isA<CookingModeView>());
    expect((page as CookingModeView).batch, BatchSize.two);
    expect(page.chosenPortions, 6);
  });

  // BUT-2488: a lost argument would cook the dish as the recipe is written.
  test('cooking mode gets the week dish\'s swaps from the route '
      'arguments', () {
    const swaps = [
      EntryVariant(
        kind: EntryVariantKind.swap,
        ingredientIndex: 0,
        lineHash: '0123456789abcdef',
        chosen: '2 dl havregrädde',
      ),
    ];

    final route =
        AppRouter.generateRoute(
              RouteSettings(
                name: Routes.cookingMode,
                arguments: <String, dynamic>{
                  'recipe': RecipeFactory.build(),
                  'weekVariants': swaps,
                },
              ),
            )
            as MaterialPageRoute<dynamic>;

    expect((route.builder(_Context()) as CookingModeView).weekVariants, swaps);
  });

  test("cooking mode gets what a party's guests need", () {
    const needs = GuestNeeds({'nötter'});
    final route =
        AppRouter.generateRoute(
              RouteSettings(
                name: Routes.cookingMode,
                arguments: <String, dynamic>{
                  'recipe': RecipeFactory.build(),
                  'guestNeeds': needs,
                },
              ),
            )
            as MaterialPageRoute<dynamic>;

    expect((route.builder(_Context()) as CookingModeView).guestNeeds, needs);
  });
}
