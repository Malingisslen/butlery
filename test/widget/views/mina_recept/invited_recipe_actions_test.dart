// BUT-2660: an invited recipe is not the user's to share or export, and is
// left only after a yes.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/views/mina_recept/invited_recipe_actions.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/helpers/widget_test_app.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/base_unit_test.dart';
import '../../../test_support/invited_recipes.dart';

void main() {
  final l10n = AppLocalizationsSv();
  final first = invitedRecipe('r1');
  final second = invitedRecipe('r2');
  late MockUnifiedRecipeService service;

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
  });

  setUp(() async {
    await TestServiceLocator.initialize();
    production.ServiceLocator.initialize(DIContainer());
    service = MockUnifiedRecipeService();
    when(
      () => service.leaveInvitedRecipe(first),
    ).thenAnswer((_) async => true);
    when(
      () => service.leaveInvitedRecipe(second),
    ).thenAnswer((_) async => true);
    TestServiceLocator.registerMock<UnifiedRecipeService>(service);
  });

  tearDown(() async {
    await TestServiceLocator.reset();
  });

  Future<BuildContext> pump(WidgetTester tester) async {
    late BuildContext context;
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: Builder(
          builder: (c) {
            context = c;
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    return context;
  }

  testWidgets('invited recipes are left out of a share, and it says so', (
    tester,
  ) async {
    final context = await pump(tester);
    final own = Recipe(core: first.core, type: first.type);

    final kept = withoutInvited(context, [first, own, second]);
    await tester.pump();

    expect(kept, [own]);
    expect(find.text(l10n.bulkInvitedSkipped(2)), findsOneWidget);
  });

  testWidgets('cancelling leaves nothing', (tester) async {
    final context = await pump(tester);

    final left = confirmAndLeaveRecipes(context, [first]);
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.commonCancel));
    await tester.pumpAndSettle();

    expect(await left, isFalse);
    verifyNever(() => service.leaveInvitedRecipe(first));
  });

  testWidgets('a yes leaves every chosen recipe', (tester) async {
    final context = await pump(tester);

    final left = confirmAndLeaveRecipes(context, [first, second]);
    await tester.pumpAndSettle();
    verifyNever(() => service.leaveInvitedRecipe(first));
    await tester.tap(find.text(l10n.recipeLeaveAction));
    await tester.pumpAndSettle();

    expect(await left, isTrue);
    verify(() => service.leaveInvitedRecipe(first)).called(1);
    verify(() => service.leaveInvitedRecipe(second)).called(1);
    expect(find.text(l10n.recipeLeftMany(2)), findsOneWidget);
  });

  testWidgets('one that could not be left is not reported as left', (
    tester,
  ) async {
    when(
      () => service.leaveInvitedRecipe(second),
    ).thenAnswer((_) async => false);
    final context = await pump(tester);

    final left = confirmAndLeaveRecipes(context, [first, second]);
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.recipeLeaveAction));
    await tester.pumpAndSettle();

    expect(await left, isFalse);
    expect(find.textContaining(l10n.recipeLeaveFailed), findsOneWidget);
    expect(find.text(l10n.recipeLeftMany(2)), findsNothing);
  });
}
