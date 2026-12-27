/// Which recipes the app lets have an open link (BUT-681).
library;

import 'package:flutter/material.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/l10n/app_localizations.dart';

import 'package:butlery/models/permissions/resource_permission.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/auth_service.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/feature_flags/recipe_links_gate.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/recipe/own_recipe_link_service.dart';
import 'package:butlery/services/share_service.dart';
import 'package:butlery/views/recipe_detail/recipe_detail_actions.dart';
import 'package:butlery/views/recipe_detail/recipe_share_flow.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/mock_factory.dart';
import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/helpers/widget_test_app.dart';

class _MockLinks extends Mock implements OwnRecipeLinkService {}

class _MockShare extends Mock implements ShareService {}

class _MockFlags extends Mock implements FeatureFlagService {}

class _MockActions extends Mock implements RecipeDetailActions {}

class _MockAuth extends Mock implements AuthService {}

class _FakeContext extends Fake implements BuildContext {}

void main() {
  setUpAll(() => registerFallbackValue(_FakeContext()));

  Recipe recipe({
    String? createdBy,
    RecipeType type = RecipeType.personal,
    Map<String, ResourcePermission>? members,
  }) {
    final base = RecipeFactory.build(id: 'r1');
    return Recipe(
      core: base.core.copyWith(createdBy: createdBy),
      type: type,
      socialData: members == null
          ? null
          : RecipeSocialData(memberPermissions: members),
    );
  }

  group('with the gate on', () {
    late _MockLinks links;

    setUp(() async {
      production.ServiceLocator.initialize(DIContainer());
      await TestServiceLocator.initialize();
      links = _MockLinks();
      when(() => links.read(any())).thenAnswer((_) async => null);
      final flags = _MockFlags();
      when(
        () => flags.isEnabled(FeatureFlags.enableRecipeLinks),
      ).thenReturn(true);
      TestServiceLocator.registerMock<RecipeLinksGate>(
        RecipeLinksGate(featureFlags: () => flags, complete: true),
      );
      TestServiceLocator.registerMock<PermissionService>(
        MockFactory.createPermissionService(currentUserId: 'me'),
      );
      TestServiceLocator.registerMock<OwnRecipeLinkService>(links);
      TestServiceLocator.registerMock<ShareService>(_MockShare());
    });
    tearDown(() async => TestServiceLocator.reset());

    Future<AppLocalizations> openFor(
      WidgetTester tester,
      Recipe shown, {
      bool publicCopy = false,
      RecipeDetailActions? actions,
    }) async {
      await tester.pumpWidget(
        createLocalizedTestApp(
          child: Builder(
            builder: (context) => TextButton(
              onPressed: () => openRecipeShare(
                context,
                recipe: shown,
                actions: actions ?? RecipeDetailActions(),
                publicCopy: publicCopy,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      return AppLocalizations.of(tester.element(find.text('open')));
    }

    testWidgets('the own recipe gets the link rows', (tester) async {
      final l10n = await openFor(tester, recipe(createdBy: 'me'));

      expect(find.text(l10n.recipeShareSendLink), findsOneWidget);
      verify(() => links.read('r1')).called(1);
    });

    testWidgets('a recipe only shown gets text and no friends row', (
      tester,
    ) async {
      final l10n = await openFor(
        tester,
        recipe(createdBy: 'me'),
        publicCopy: true,
      );

      expect(find.text(l10n.recipeShareAsText), findsOneWidget);
      expect(find.text(l10n.recipeShareSendLink), findsNothing);
      expect(find.text(l10n.recipeShareWithFriends), findsNothing);
      verifyNever(() => links.read(any()));
    });

    testWidgets('"as text" shares without the sign-in link', (tester) async {
      final actions = _MockActions();
      when(
        () => actions.shareRecipe(any(), withLink: any(named: 'withLink')),
      ).thenAnswer((_) async {});
      final l10n = await openFor(
        tester,
        recipe(createdBy: 'other'),
        actions: actions,
      );

      await tester.tap(find.text(l10n.recipeShareAsText));
      await tester.pumpAndSettle();

      verify(
        () => actions.shareRecipe(any(), withLink: false),
      ).called(1);
    });

    testWidgets('a guest asking for a link meets the account question', (
      tester,
    ) async {
      final auth = _MockAuth();
      when(() => auth.currentUser).thenReturn(MockUser(isAnonymous: true));
      TestServiceLocator.registerMock<AuthService>(auth);
      final l10n = await openFor(tester, recipe(createdBy: 'me'));

      await tester.tap(find.text(l10n.recipeCopyLink));
      await tester.pumpAndSettle();

      expect(find.text(l10n.guestSheetShareTitle), findsOneWidget);
      verifyNever(() => links.read(any()));
      verifyNever(() => links.open(any()));
    });

    testWidgets('with the gate off the sheet without links opens', (
      tester,
    ) async {
      TestServiceLocator.registerMock<RecipeLinksGate>(
        RecipeLinksGate(featureFlags: () => null),
      );
      final l10n = await openFor(tester, recipe(createdBy: 'me'));

      expect(find.text(l10n.recipeShareExternal), findsOneWidget);
      expect(find.text(l10n.recipeShareSendLink), findsNothing);
      verifyNever(() => links.read(any()));
    });
  });

  test('only the own, personal recipe without members', () {
    expect(canHaveOpenLink(recipe(createdBy: 'me'), 'me'), isTrue);
    expect(canHaveOpenLink(recipe(createdBy: 'other'), 'me'), isFalse);
    expect(canHaveOpenLink(recipe(createdBy: 'me'), null), isFalse);
    expect(
      canHaveOpenLink(
        recipe(createdBy: 'me', type: RecipeType.collaborative),
        'me',
      ),
      isFalse,
    );
    expect(
      canHaveOpenLink(
        recipe(createdBy: 'me', members: {'me': ResourcePermission.admin}),
        'me',
      ),
      isFalse,
    );
  });
}
