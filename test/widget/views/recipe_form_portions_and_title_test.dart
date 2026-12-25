// FO-24: portions are chosen with minus and plus, an empty value stays
// possible and an odd imported one is shown as it is. FO-25: a save without a
// title scrolls back to the title and focuses it.

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/services/auth_service.dart';
import 'package:butlery/services/offline_service.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/social_recipe_service.dart';
import 'package:butlery/services/tagging/personal_tag_service.dart';
import 'package:butlery/services/upload/image_upload_service.dart';
import 'package:butlery/viewmodels/collaborative_status_viewmodel.dart';
import 'package:butlery/viewmodels/personal_tag_viewmodel.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/viewmodels/recipe_form_viewmodel.dart';
import 'package:butlery/views/edit_recipe_view.dart';
import 'package:butlery/views/skriv_sjalv_recept_view.dart';
import 'package:butlery/widgets/recipe/recipe_form/portions_and_time_fields.dart';
import 'package:butlery/widgets/recipe/recipe_form/portions_field.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/factories/recipe_factory.dart';
import '../../infrastructure/factories/mock_factory.dart';
import '../../infrastructure/helpers/widget_test_app.dart';
import '../../infrastructure/mocks/production_mocks.dart' as mocks;
import '../../test_support/base_unit_test.dart';
import '../../infrastructure/helpers/image_upload_service_from_get_it.dart';

void main() {
  group('recipe form: portions and the title jump', () {
    setUpAll(() async {
      await BaseUnitTest.setupUnit();
      production.ServiceLocator.initialize(DIContainer());
    });

    // Same seam as recipe_form_meal_type_dropdown_test.dart: the view builds a
    // real RecipeFormViewModel, so its dependencies have to be resolvable.
    setUp(() async {
      await TestServiceLocator.initialize();
      TestServiceLocator.registerMock<AuthService>(
        MockFactory.createAuthService(
          isAuthenticated: true,
          userId: 'test-user-123',
        ),
      );
      TestServiceLocator.registerMock<PermissionService>(
        MockFactory.createPermissionService(currentUserId: 'test-user-123'),
      );
      TestServiceLocator.registerMock<SocialRecipeService>(
        MockFactory.createSocialRecipeService(),
      );
      TestServiceLocator.registerFactory<CollaborativeStatusViewModel>(
        () => CollaborativeStatusViewModel(),
      );
      TestServiceLocator.registerMock<ImageUploadService>(
        imageUploadServiceFromGetIt(),
      );
      final mockTagService = mocks.MockPersonalTagService();
      TestServiceLocator.registerMock<PersonalTagService>(mockTagService);
      TestServiceLocator.registerMock<OfflineService>(
        OfflineService(
          authRepository: TestServiceLocator.get<AuthRepository>(),
        ),
      );
      TestServiceLocator.registerFactory<PersonalTagViewModel>(
        () => PersonalTagViewModel(service: mockTagService),
      );
    });

    tearDown(() async {
      await TestServiceLocator.reset();
      BaseUnitTest.resetMocks();
    });

    tearDownAll(() async {
      await BaseUnitTest.teardownUnit();
    });

    Recipe stored({String title = 'Testrecept', int? portions = 4}) =>
        RecipeFactory.build(
          id: 'recipe-fo-24',
          title: title,
          description: 'Beskrivning',
          ingredients: const ['Mjöl', 'Socker'],
          instructions: const ['Blanda', 'Grädda'],
          portions: portions,
          createdBy: 'test-user-123',
        );

    // The draft indicator animates on after a change, so the tree never
    // settles.
    Future<void> frames(WidgetTester tester) async {
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> pumpForm(WidgetTester tester, Widget view) async {
      await tester.pumpWidget(
        createLocalizedTestApp(child: view, wrapInScaffold: false),
      );
      await tester.pumpAndSettle();
    }

    final field = find.byType(RecipeFormPortionsField);
    final fewer = find.byKey(RecipeFormPortionsField.fewerKey);
    final more = find.byKey(RecipeFormPortionsField.moreKey);

    RecipeFormViewModel viewModel(WidgetTester tester) =>
        tester.element(field).read<RecipeFormViewModel>();

    Finder shown(String text) =>
        find.descendant(of: field, matching: find.text(text));

    Future<void> press(WidgetTester tester, Finder button) async {
      await tester.ensureVisible(button);
      await frames(tester);
      await tester.tap(button);
      await frames(tester);
    }

    testWidgets('an empty value says "Vet inte" and plus starts at 4', (
      tester,
    ) async {
      await pumpForm(tester, const SkrivSjalvReceptView());

      expect(shown('Vet inte'), findsOneWidget);
      expect(viewModel(tester).portions, isNull);

      await press(tester, more);
      expect(viewModel(tester).portions, 4);
      expect(shown('4'), findsOneWidget);
    });

    testWidgets('minus below one empties the value again', (tester) async {
      await pumpForm(tester, EditRecipeView(recipe: stored(portions: 1)));

      await press(tester, fewer);

      expect(viewModel(tester).portions, isNull);
      expect(shown('Vet inte'), findsOneWidget);
    });

    final ger = find.byKey(PortionsAndTimeFields.yieldKey);

    testWidgets('"Ger" is offered only while the portions are unknown and '
        'keeps its text across them', (tester) async {
      await pumpForm(tester, const SkrivSjalvReceptView());
      expect(find.text('Ger (valfritt)'), findsOneWidget);
      expect(find.text('Till exempel 20 bullar'), findsOneWidget);

      await tester.enterText(
        find.descendant(of: ger, matching: find.byType(EditableText)),
        '20 bullar',
      );
      await frames(tester);
      expect(viewModel(tester).yieldText, '20 bullar');

      await press(tester, more);
      expect(ger, findsNothing);

      for (var i = 0; i < 4; i++) {
        await press(tester, fewer);
      }
      expect(viewModel(tester).portions, isNull);
      expect(find.text('20 bullar'), findsOneWidget);
    });

    testWidgets('a stored "Ger" is shown when the recipe is edited', (
      tester,
    ) async {
      final recipe = stored();
      await pumpForm(
        tester,
        EditRecipeView(
          recipe: recipe.copyWith(portions: null, yieldText: 'en stor form'),
        ),
      );
      expect(find.text('en stor form'), findsOneWidget);
    });

    testWidgets('unknown portions and "Ger" fit 320 px at double text size', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 4000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      await pumpForm(tester, const SkrivSjalvReceptView());

      expect(shown('Vet inte'), findsOneWidget);
      expect(ger, findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Tid (min)')).dy,
        greaterThan(tester.getBottomLeft(more).dy),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('"Vet inte" stands on one line on a phone', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await pumpForm(tester, const SkrivSjalvReceptView());

      final paragraph = tester.renderObject<RenderParagraph>(
        shown('Vet inte'),
      );
      expect(
        paragraph.size.width,
        greaterThanOrEqualTo(paragraph.getMaxIntrinsicWidth(double.infinity)),
      );
    });

    testWidgets('a screen reader hears "Vet inte" for unknown portions', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpForm(tester, const SkrivSjalvReceptView());
      expect(
        tester.getSemantics(find.bySemanticsLabel('Portioner').first).value,
        'Vet inte',
      );
      handle.dispose();
    });

    testWidgets('a large stored value is shown, refused on save and kept', (
      tester,
    ) async {
      await pumpForm(tester, EditRecipeView(recipe: stored(portions: 150)));

      expect(shown('150'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('recipe-form-save')));
      await frames(tester);

      expect(viewModel(tester).portions, 150);
      expect(
        find.descendant(of: field, matching: find.textContaining('100')),
        findsOneWidget,
      );
    });

    Future<void> saveWithoutTitle(WidgetTester tester) async {
      final title = find.byType(EditableText).first;
      await tester.enterText(title, '');
      FocusManager.instance.primaryFocus?.unfocus();
      await frames(tester);
      final scroll = tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position;
      scroll.jumpTo(scroll.maxScrollExtent);
      await frames(tester);
      expect(scroll.pixels, greaterThan(0));

      await tester.tap(find.byKey(const ValueKey('recipe-form-save')));
      await frames(tester);

      final editable = tester.widget<EditableText>(
        find.byType(EditableText).first,
      );
      expect(editable.focusNode.hasFocus, isTrue);
      final box = tester.getRect(find.byType(EditableText).first);
      expect(box.top, greaterThan(0));
      expect(box.bottom, lessThan(tester.view.physicalSize.height));
    }

    testWidgets('creating without a title jumps to the title', (tester) async {
      await pumpForm(
        tester,
        SkrivSjalvReceptView(initialRecipe: stored()),
      );
      await saveWithoutTitle(tester);
    });

    testWidgets('editing without a title jumps to the title', (tester) async {
      await pumpForm(tester, EditRecipeView(recipe: stored()));
      await saveWithoutTitle(tester);
    });
  });
}
