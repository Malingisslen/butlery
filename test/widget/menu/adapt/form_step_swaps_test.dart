/// The swap notes in the form opened by "Justera stegen" (BUT-2488).
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:provider/provider.dart';

import 'package:butlery/widgets/common/menus/butlery_menu.dart';
import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/services/cooking/shown_swaps.dart';
import 'package:butlery/widgets/recipe/recipe_form/step_swap_notes.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/services/auth_service.dart';
import 'package:butlery/services/offline_service.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/social_recipe_service.dart';
import 'package:butlery/services/tagging/personal_tag_service.dart';
import 'package:butlery/services/upload/image_upload_service.dart';
import 'package:butlery/viewmodels/collaborative_status_viewmodel.dart';
import 'package:butlery/viewmodels/personal_tag_viewmodel.dart';
import 'package:butlery/viewmodels/recipe_form_viewmodel.dart';
import 'package:butlery/views/skriv_sjalv_recept_view.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/mock_factory.dart';
import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/helpers/widget_test_app.dart';
import '../../../infrastructure/mocks/production_mocks.dart' as mocks;
import '../../../test_support/base_unit_test.dart';
import '../../../infrastructure/helpers/image_upload_service_from_get_it.dart';

void main() {
  group('the steps of "Justera stegen"', () {
    setUpAll(() async {
      await BaseUnitTest.setupUnit();
      production.ServiceLocator.initialize(DIContainer());
    });

    setUp(() async {
      await TestServiceLocator.initialize();
      // The editor writes a draft from the first edit (P6-U08a),
      // so the real auto-save manager reaches SharedPreferences in every test.
      SharedPreferences.setMockInitialValues({});
      // Both views build a real RecipeFormViewModel; EditRecipeView also
      // resolves CollaborativeStatusViewModel in initState. Same seam the
      // BUT-1309 tab-order suite uses (focus_traversal_group_test.dart).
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

    const swap = ShownSwap(
      index: 0,
      name: 'havregrädde',
      row: '2 dl havregrädde',
      original: 'vispgrädde',
      originalRow: '2 dl vispgrädde',
    );
    const note = 'Havregrädde i stället för vispgrädde';

    Future<RecipeFormViewModel> pumpForm(
      WidgetTester tester, {
      List<ShownSwap> swaps = const [swap],
      List<String> steps = const [
        'Fräs löken.',
        'Häll i grädden.',
        'Servera.',
      ],
    }) async {
      tester.view.physicalSize = const Size(400, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        createLocalizedTestApp(
          child: SkrivSjalvReceptView(
            initialRecipe: RecipeFactory.build(
              title: 'Lasagne',
              ingredients: const ['2 dl havregrädde'],
              instructions: steps,
            ),
            isTemplate: true,
            adjustSteps: swaps.isNotEmpty,
            stepSwaps: swaps,
          ),
          wrapInScaffold: false,
        ),
      );
      await tester.pumpAndSettle();
      return tester
          .element(find.byType(ButleryDropdown<String>))
          .read<RecipeFormViewModel>();
    }

    Finder underStep(int line) => find.descendant(
      of: find.byKey(ValueKey('step_ing_line_$line')),
      matching: find.text(note),
    );

    void expectOnlyUnder(int line) {
      expect(underStep(line), findsOneWidget);
      expect(find.text(note), findsOneWidget);
    }

    testWidgets('the note stands under the step that names the food', (
      tester,
    ) async {
      await pumpForm(tester);
      expectOnlyUnder(1);
    });

    testWidgets('rewriting the word moves the swap above the steps', (
      tester,
    ) async {
      final viewModel = await pumpForm(tester);
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Häll i grädden.'),
        'Häll i havregrädden.',
      );
      await tester.pump();

      expect(underStep(1), findsNothing);
      // Still said once: no step names the food any more.
      expect(find.text(note), findsOneWidget);
      expect(
        tester.getTopLeft(find.text(note)).dy,
        lessThan(
          tester.getTopLeft(find.byKey(const ValueKey('step_ing_line_0'))).dy,
        ),
      );
      expect(viewModel.instructions[1], 'Häll i havregrädden.');
    });

    testWidgets('the note follows a step that is moved, added or deleted', (
      tester,
    ) async {
      final viewModel = await pumpForm(tester);

      viewModel.moveInstructionRow(1, 0);
      await tester.pumpAndSettle();
      expectOnlyUnder(0);

      viewModel.addInstruction();
      await tester.pumpAndSettle();
      expectOnlyUnder(0);

      viewModel.removeInstruction(0);
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(StepSwapNotes),
          matching: find.text(note),
        ),
        findsOneWidget,
      );
      for (var line = 0; line < viewModel.instructions.length; line++) {
        expect(underStep(line), findsNothing);
      }
    });

    testWidgets('a merged step keeps the note', (tester) async {
      final viewModel = await pumpForm(tester);
      viewModel.mergeInstructionWithNext(0);
      await tester.pumpAndSettle();
      expectOnlyUnder(0);
    });

    testWidgets('a form opened without swaps shows none', (tester) async {
      await pumpForm(tester, swaps: const []);
      expect(find.byType(StepSwapNotes), findsNothing);
      expect(find.textContaining('i stället för'), findsNothing);
    });
  });
}
