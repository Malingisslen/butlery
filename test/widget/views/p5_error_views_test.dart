// P5-U10 and P5-U12: account security and the recipe editor show a failed
// save as the three-part failure (content-style-guide.md:87-97): what did
// not happen and why, what was kept when typed content is at stake, and
// Försök igen or Stäng. Never OK.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/recipe_unified.dart';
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
import 'package:butlery/views/edit_recipe_view.dart';
import 'package:butlery/views/more/account_email_sheet.dart';
import 'package:butlery/views/more/account_password_sheet.dart';
import 'package:butlery/widgets/common/feedback/inline_error.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/factories/mock_factory.dart';
import '../../infrastructure/factories/recipe_factory.dart';
import '../../infrastructure/helpers/widget_test_app.dart';
import '../../infrastructure/mocks/production_mocks.dart' as mocks;
import '../../test_support/base_unit_test.dart';
import '../../infrastructure/helpers/image_upload_service_from_get_it.dart';
import 'more/account_sheet_test_host.dart';

void main() {
  final l10n = AppLocalizationsSv();
  late mocks.MockAuthService auth;

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    production.ServiceLocator.initialize(DIContainer());
  });

  setUp(() async {
    await TestServiceLocator.initialize();
    // The editor writes a draft from the first edit (P6-U08a),
    // so the real auto-save manager reaches SharedPreferences in every test.
    SharedPreferences.setMockInitialValues({});
    auth = MockFactory.createAuthService(
      isAuthenticated: true,
      userId: 'test-user-123',
    );
    TestServiceLocator.registerMock<AuthService>(auth);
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
    final tags = mocks.MockPersonalTagService();
    TestServiceLocator.registerMock<PersonalTagService>(tags);
    TestServiceLocator.registerMock<OfflineService>(
      OfflineService(
        authRepository: TestServiceLocator.get<AuthRepository>(),
      ),
    );
    TestServiceLocator.registerFactory<PersonalTagViewModel>(
      () => PersonalTagViewModel(service: tags),
    );
  });

  tearDown(() async {
    await TestServiceLocator.reset();
    BaseUnitTest.resetMocks();
  });

  tearDownAll(() async {
    await BaseUnitTest.teardownUnit();
  });

  group('account security (P5-U10)', () {
    // A failure is said in the sheet, where a snackbar would sit under it;
    // a failure that retrying cannot fix carries no action at all.
    Future<void> pumpView(WidgetTester tester) =>
        openAccountSheet(tester, showAccountPasswordSheet);

    Finder failureAction() => find.byKey(InlineError.actionKey);

    Finder passwordField(String key) => find.descendant(
      of: find.byKey(ValueKey(key)),
      matching: find.byType(TextField),
    );

    Future<void> fillPassword(WidgetTester tester) async {
      for (final (key, value) in [
        ('accountPassword.current', 'current123'),
        ('accountPassword.new', 'newPassword123'),
        ('accountPassword.confirm', 'newPassword123'),
      ]) {
        await tester.enterText(passwordField(key), value);
      }
    }

    Future<void> failChange(WidgetTester tester, String? cause) async {
      auth.setAuthState(isAuthenticated: true, error: cause);
      when(
        () => auth.reauthenticateWithPassword(any()),
      ).thenAnswer((_) async => true);
      when(() => auth.changePassword(any())).thenAnswer((_) async => false);

      await pumpView(tester);
      await fillPassword(tester);
      await tester.ensureVisible(
        find.text(l10n.accountSecurityChangePassword),
      );
      await tester.tap(find.text(l10n.accountSecurityChangePassword));
      await tester.pumpAndSettle();
    }

    testWidgets('a failure without a cause offers Försök igen', (
      tester,
    ) async {
      await failChange(tester, null);

      expect(
        find.text(l10n.accountSecurityPasswordChangeFailed),
        findsOneWidget,
      );
      expect(find.text('OK'), findsNothing);

      await tester.ensureVisible(find.text(l10n.commonRetry));
      await tester.tap(find.text(l10n.commonRetry));
      await tester.pumpAndSettle();
      verify(() => auth.changePassword('newPassword123')).called(2);
    });

    testWidgets('a named cause is shown without Försök igen', (tester) async {
      await failChange(tester, l10n.errorNetwork);

      expect(
        find.text(
          l10n.accountSecurityPasswordChangeFailedBecause(l10n.errorNetwork),
        ),
        findsOneWidget,
      );
      expect(failureAction(), findsNothing);
      expect(find.text(l10n.commonRetry), findsNothing);
    });

    testWidgets('a form error gets no Försök igen', (tester) async {
      await pumpView(tester);
      await tester.ensureVisible(
        find.text(l10n.accountSecurityChangePassword),
      );
      await tester.tap(find.text(l10n.accountSecurityChangePassword));
      await tester.pumpAndSettle();

      expect(find.text(l10n.validationPasswordRequired), findsWidgets);
      expect(failureAction(), findsNothing);
      expect(find.text(l10n.commonRetry), findsNothing);
    });

    group('email', () {
      Future<void> failEmailChange(WidgetTester tester, String? cause) async {
        auth.setAuthState(isAuthenticated: true, error: cause);
        when(
          () => auth.reauthenticateWithPassword(any()),
        ).thenAnswer((_) async => true);
        when(() => auth.changeEmail(any())).thenAnswer((_) async => false);

        await openAccountSheet(tester, showAccountEmailSheet);
        await tester.enterText(
          passwordField('accountEmail.password'),
          'current123',
        );
        await tester.enterText(
          find.byKey(const ValueKey('accountEmail.newEmail')),
          'ny@example.com',
        );
        final button = find.text(l10n.accountSecurityChangeEmail);
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pumpAndSettle();
      }

      testWidgets('a failure without a cause offers Försök igen', (
        tester,
      ) async {
        await failEmailChange(tester, null);

        expect(
          find.text(l10n.accountSecurityEmailChangeFailed),
          findsOneWidget,
        );
        expect(find.text('OK'), findsNothing);

        await tester.ensureVisible(find.text(l10n.commonRetry));
        await tester.tap(find.text(l10n.commonRetry));
        await tester.pumpAndSettle();
        verify(() => auth.changeEmail('ny@example.com')).called(2);
      });

      testWidgets('a named cause is shown without Försök igen', (
        tester,
      ) async {
        await failEmailChange(tester, l10n.errorNetwork);

        expect(
          find.text(
            l10n.accountSecurityEmailChangeFailedBecause(l10n.errorNetwork),
          ),
          findsOneWidget,
        );
        expect(failureAction(), findsNothing);
        expect(find.text(l10n.commonRetry), findsNothing);
      });
    });
  });

  group('recipe editor (P5-U12)', () {
    testWidgets('a failed save says the edits are kept and offers Försök '
        'igen, and the editor stays open', (tester) async {
      final Recipe recipe = RecipeFactory.build(
        id: 'recipe-p5-u12',
        // The signed-in user's own recipe; someone else's would open in
        // suggestion mode (Q6-08 = A).
        createdBy: 'test-user-123',
        title: 'Testrecept',
        description: 'Beskrivning',
        ingredients: const ['Mjöl', 'Socker'],
        instructions: const ['Blanda', 'Grädda'],
      );
      await tester.pumpWidget(
        createLocalizedTestApp(
          child: EditRecipeView(recipe: recipe),
          wrapInScaffold: false,
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Testrecept'),
        'Testrecept 2',
      );
      await tester.pumpAndSettle();
      final save = find.byKey(const ValueKey('edit-recipe-save'));
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();

      final failure = find.byWidgetPredicate(
        (w) =>
            w is Text &&
            (w.data ?? '').endsWith(l10n.errorPreservedRecipeEdits),
      );
      expect(failure, findsOneWidget);
      expect(find.byType(EditRecipeView), findsOneWidget);
      expect(
        find.widgetWithText(TextFormField, 'Testrecept 2'),
        findsOneWidget,
        reason: 'the edits are still in the form',
      );
      expect(find.text('OK'), findsNothing);
      expect(
        find.text(l10n.commonRetry).evaluate().isNotEmpty ||
            find.text(l10n.commonClose).evaluate().isNotEmpty,
        isTrue,
      );
      final text = tester.widget<Text>(failure).data!;
      expect(
        text,
        anyOf(
          SnackBarUtils.failureMessage(
            l10n.recipeSaveFailed,
            l10n.errorPreservedRecipeEdits,
          ),
          SnackBarUtils.failureMessage(
            l10n.recipeSaveNoPermission,
            l10n.errorPreservedRecipeEdits,
          ),
        ),
      );
    });

    testWidgets('a retry after the steps were cleared names what is missing '
        'and offers Stäng, not a retry that cannot work', (tester) async {
      final Recipe recipe = RecipeFactory.build(
        id: 'recipe-p5-u12-empty',
        title: 'Testrecept',
        description: 'Beskrivning',
        ingredients: const ['Mjöl'],
        instructions: const ['Blanda'],
      );
      await tester.pumpWidget(
        createLocalizedTestApp(
          child: EditRecipeView(recipe: recipe),
          wrapInScaffold: false,
        ),
      );
      await tester.pumpAndSettle();

      final save = find.byKey(const ValueKey('edit-recipe-save'));
      final vm = Provider.of<RecipeFormViewModel>(
        tester.element(save),
        listen: false,
      );
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      // The save buttons are off while the recipe is incomplete, so the way
      // to save one is Försök igen on an earlier failure.
      expect(vm.lastSaveFailure, RecipeSaveFailure.failed);

      // The only step is cleared. The form's own validators let an empty
      // step through; the view model refuses it (RecipeFormState.isValid).
      vm.instructionControllers.first.text = '';
      vm.updateInstruction(0, '');
      await tester.pump();
      await tester.tap(find.text(l10n.commonRetry));
      await tester.pumpAndSettle();

      expect(vm.lastSaveFailure, RecipeSaveFailure.incomplete);
      expect(
        find.text(
          SnackBarUtils.failureMessage(
            l10n.recipeSaveIncomplete,
            l10n.errorPreservedRecipeEdits,
          ),
        ),
        findsOneWidget,
      );
      expect(find.text(l10n.commonRetry), findsNothing);
      expect(find.text(l10n.commonClose), findsOneWidget);
      expect(find.byType(EditRecipeView), findsOneWidget);
    });
  });
}
