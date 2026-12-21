// BUT-1845: the meal-type dropdown must render whatever value the recipe
// actually carries, instead of asserting on it.
//
// `DropdownButtonFormField` asserts in its CONSTRUCTOR — re-checked on every
// build — that exactly one item matches its value. Both recipe-form views USED
// TO bind `items:` to the six Swedish `RecipeFormState.mealTypes` while
// `initialValue:` held the recipe's stored `mealType`, so any other stored
// value threw on build in debug and rendered a blank control in release. They
// now go through `RecipeFormViewModel.mealTypeOptions`, which is what these
// cases pin.
//
// The form loads the stored value verbatim (`recipe_form_state.dart`,
// `_mealType = recipe.mealType` in `_loadRecipeData`).

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/widgets/common/butlery_top_bar.dart';
import 'package:butlery/widgets/recipe/recipe_image_permission_notice.dart';
import 'package:provider/provider.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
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
import 'package:butlery/viewmodels/recipe_form/recipe_form_state.dart';
import 'package:butlery/viewmodels/recipe_form_viewmodel.dart';
import 'package:butlery/views/edit_recipe_view.dart';
import 'package:butlery/views/skriv_sjalv_recept_view.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/factories/mock_factory.dart';
import '../../infrastructure/factories/recipe_factory.dart';
import '../../infrastructure/helpers/widget_test_app.dart';
import '../../infrastructure/mocks/production_mocks.dart' as mocks;
import '../../test_support/base_unit_test.dart';
import '../../infrastructure/helpers/image_upload_service_from_get_it.dart';

void main() {
  group('meal-type dropdown tolerates the value the recipe carries', () {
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

    Recipe recipeWithMealType(String mealType) => RecipeFactory.build(
      id: 'recipe-but-1845',
      title: 'Testrecept',
      description: 'Beskrivning',
      ingredients: const ['Mjöl', 'Socker'],
      instructions: const ['Blanda', 'Grädda'],
      mealType: mealType,
    );

    Future<void> pumpSkrivSjalv(WidgetTester tester, String mealType) async {
      await tester.pumpWidget(
        createLocalizedTestApp(
          child: SkrivSjalvReceptView(
            initialRecipe: recipeWithMealType(mealType),
          ),
          // The view ships its own Scaffold.
          wrapInScaffold: false,
        ),
      );
      await tester.pumpAndSettle();
    }

    /// The dropdown as the framework sees it. Asserting on the widget rather
    /// than on rendered text matters: a dropdown builds EVERY item into an
    /// IndexedStack, so `find.text('Lunch')` matches whether or not that row is
    /// the selected one.
    DropdownButtonFormField<String> mealTypeDropdown(WidgetTester tester) =>
        tester.widget<DropdownButtonFormField<String>>(
          find.byType(DropdownButtonFormField<String>),
        );

    /// The offered values, read off the INNER `DropdownButton` — the form field
    /// does not expose `items`, and this is the widget whose own assert also
    /// has to match. There is only ever one of it: the open menu route builds
    /// item BUTTONS, not a second DropdownButton. It is the item LABELS that
    /// get duplicated, which is why the tap case below needs `hitTestable()`.
    List<String?> offeredValues(WidgetTester tester) => tester
        .widget<DropdownButton<String>>(find.byType(DropdownButton<String>))
        .items!
        .map((item) => item.value)
        .toList();

    testWidgets('an English value renders', (
      tester,
    ) async {
      await pumpSkrivSjalv(tester, 'dinner');

      // Defensive, not the discriminator: a build-time assert already fails
      // the test. This states the intent for the next reader.
      expect(tester.takeException(), isNull);
      expect(mealTypeDropdown(tester).initialValue, 'dinner');
    });

    // In NO list anywhere in the app.
    testWidgets('a Swedish value outside the offered list renders', (
      tester,
    ) async {
      await pumpSkrivSjalv(tester, 'Huvudrätt');

      expect(tester.takeException(), isNull);
      expect(mealTypeDropdown(tester).initialValue, 'Huvudrätt');

      // The value rendering is not enough on its own. The prepend could be
      // right while the vocabulary behind it is SWAPPED — a real candidate is
      // `lib/models/recipe/recipe_factory.dart`'s `getDefaultMealTypes()`
      // (note: the production class, not the test factory imported above),
      // seven Swedish words carrying 'Efterrätt'/'Dryck'/'Bakning' where
      // `mealTypes` has 'Dessert'/'Fika'. `initialValue` would still match,
      // both asserts would hold, and the user would be offered the wrong
      // words. Anchored on RecipeFormState.mealTypes rather than on
      // mealTypeOptions — routing both sides through the seam under test would
      // be a tautology.
      final items = offeredValues(tester);
      expect(items.first, 'Huvudrätt');
      expect(items.sublist(1), RecipeFormState.mealTypes);

      // The LOAD half of "must not change what the screen writes": merely
      // opening the form must leave the stored value alone. This reads the
      // source of truth DIRECTLY rather than through the view's binding.
      // Not independently discriminating today — a rewrite in `_loadRecipeData`
      // also reddens the `initialValue` assertion above, because that value is
      // derived from the same field in the same build. It survives a change
      // that widens at the VIEW instead of at the state.
      expect(
        tester
            .element(find.byType(DropdownButtonFormField<String>))
            .read<RecipeFormViewModel>()
            .mealType,
        'Huvudrätt',
      );
    });

    // The doc comment says the two halves must come from ONE read per build.
    // Nothing ABOVE pins it; below, only the narrowing assertion in "picking an
    // offered value" does, and only in the shrinking direction. Memoising the
    // read (a `late final`, or hoisting it into initState) would leave the list
    // frozen — silent wrong data, where after an external write the control
    // shows the old meal type while the viewmodel and the save hold the new one.
    //
    // This case drives the WIDENING direction, which a user pick can never
    // produce: a picked value is by construction already in the CURRENT
    // `values`, whose only member outside `mealTypes` is the stored value
    // itself — so recomputing can only drop that row (picking an offered one)
    // or reproduce it (picking the injected one). Only a write from OUTSIDE the
    // control can introduce a value the list does not hold — in production that
    // is draft recovery — `RecipeDraftRecoveryHandler` -> `loadFromDraft`
    // -> `recipe_form_state.dart`'s `_mealType = draftData['mealType'] ?? 'Middag'`,
    // which can restore a widened value into a mounted form. This case is not
    // hypothetical; do not delete it as such.
    testWidgets('an external write after first build re-widens the list', (
      tester,
    ) async {
      await pumpSkrivSjalv(tester, 'Middag');
      expect(offeredValues(tester), hasLength(6));

      tester
          .element(find.byType(DropdownButtonFormField<String>))
          .read<RecipeFormViewModel>()
          .setMealType('Huvudrätt');
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(mealTypeDropdown(tester).initialValue, 'Huvudrätt');
      expect(
        offeredValues(tester),
        hasLength(7),
        reason:
            'The list must widen on the rebuild. If it does not, the read was '
            'memoised and the control now disagrees with what will be saved.',
      );
    });

    // `SerializationUtils.safeString` defaults only on null, so a stored empty
    // string survives `Recipe.fromJson` and reaches the form intact.
    testWidgets('an empty stored value renders as an unselected control', (
      tester,
    ) async {
      await pumpSkrivSjalv(tester, '');

      expect(tester.takeException(), isNull);
      expect(
        mealTypeDropdown(tester).initialValue,
        isNull,
        reason:
            'An empty value matches no item, so the control must be unselected '
            'rather than asserting. What the user then sees is the view hint, '
            'or blank where none is declared — deliberate, and better than a '
            'crash either way.',
      );
    });

    // The invariant the whole change rests on: it must not alter what the
    // screen WRITES. Displaying the value correctly and then saving the wrong
    // one would pass every assertion above.
    testWidgets('picking an offered value still writes that value', (
      tester,
    ) async {
      await pumpSkrivSjalv(tester, 'Huvudrätt');

      await tester.ensureVisible(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      // The open menu renders a second copy of each label on top of the
      // IndexedStack one. hitTestable() picks the copy the user can actually
      // tap, without depending on traversal order.
      await tester.tap(find.text('Lunch').hitTestable());
      await tester.pumpAndSettle();

      // The view is a StatelessWidget wrapping a ChangeNotifierProvider, so
      // read the viewmodel from a context BELOW the provider — the dropdown's
      // own element. That is the source of truth the save path reads.
      final viewModel = tester
          .element(find.byType(DropdownButtonFormField<String>))
          .read<RecipeFormViewModel>();
      expect(tester.takeException(), isNull);
      expect(
        viewModel.mealType,
        'Lunch',
        reason:
            'Selecting an offered row must persist it — displaying the value '
            'correctly and then saving a different one would satisfy every '
            'other case here.',
      );
      // The narrowing direction: the injected row is gone once it is no longer
      // the stored value. This does reach `didUpdateWidget` — the parent
      // rebuilds with a changed `initialValue` — but idempotently, since
      // `didChange` already set the same value. Only the external-write case
      // above exercises it with a value the list does not yet contain.
      expect(offeredValues(tester), hasLength(6));
    });

    // EditRecipeView edits the same field through the same seam, so it needs
    // its own case — otherwise its line is unguarded and the mutation probe
    // that swaps initialValue back can only be satisfied on one of the two.
    testWidgets('the edit screen renders an out-of-list value too', (
      tester,
    ) async {
      await tester.pumpWidget(
        createLocalizedTestApp(
          child: EditRecipeView(recipe: recipeWithMealType('Huvudrätt')),
          // The view ships its own Scaffold.
          wrapInScaffold: false,
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(mealTypeDropdown(tester).initialValue, 'Huvudrätt');
    });

    // BUT-2160: the camera and library answers are explained under the image
    // strip on both editors; the notice's own behaviour is pinned in
    // recipe_image_permission_notice_test.dart.
    testWidgets('both editors carry the image permission notice', (
      tester,
    ) async {
      await pumpSkrivSjalv(tester, 'dinner');
      expect(find.byType(RecipeImagePermissionNotice), findsOneWidget);

      await tester.pumpWidget(
        createLocalizedTestApp(
          // Someone else's recipe opens as a suggestion, without images.
          child: EditRecipeView(
            recipe: RecipeFactory.build(
              id: 'recipe-but-2160',
              title: 'Testrecept',
              createdBy: 'test-user-123',
            ),
          ),
          wrapInScaffold: false,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(RecipeImagePermissionNotice), findsOneWidget);
    });

    // The selected value is read through the dropdown's own text style. A
    // style handed to the dropdown REPLACES the themed one, so one that
    // carries no colour leaves the value unpainted by the theme (it drew
    // near-white on the light field). The colour is read off the painted
    // paragraph of the visible selected row, and its contrast against the
    // field fill the theme draws.
    double contrastOf(Color a, Color b) {
      final la = a.computeLuminance();
      final lb = b.computeLuminance();
      final hi = la > lb ? la : lb;
      final lo = la > lb ? lb : la;
      return (hi + 0.05) / (lo + 0.05);
    }

    Future<void> pumpThemed(
      WidgetTester tester,
      Widget child,
      Brightness brightness,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('sv'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: brightness == Brightness.dark
              ? ThemeMode.dark
              : ThemeMode.light,
          home: child,
        ),
      );
      await tester.pumpAndSettle();
    }

    void expectSelectedValueReadable(WidgetTester tester) {
      final dropdown = find.byType(DropdownButton<String>);
      final selected = find.descendant(
        of: dropdown,
        matching: find.text('Lunch'),
      );
      expect(selected, findsOneWidget);
      final theme = Theme.of(tester.element(dropdown));
      final painted = tester.renderObject<RenderParagraph>(selected);
      final color = painted.text.style?.color;
      expect(
        color,
        theme.colorScheme.onSurface,
        reason: 'The selected value must be the themed body-text colour.',
      );
      final fill = theme.inputDecorationTheme.fillColor!;
      expect(contrastOf(color!, fill), greaterThanOrEqualTo(4.5));
    }

    for (final brightness in Brightness.values) {
      testWidgets('Skriv själv: the selected meal type is body text, '
          '${brightness.name}', (tester) async {
        await pumpThemed(
          tester,
          SkrivSjalvReceptView(initialRecipe: recipeWithMealType('Lunch')),
          brightness,
        );
        expectSelectedValueReadable(tester);
      });

      testWidgets('the edit screen: the selected meal type is body text, '
          '${brightness.name}', (tester) async {
        await pumpThemed(
          tester,
          EditRecipeView(recipe: recipeWithMealType('Lunch')),
          brightness,
        );
        expectSelectedValueReadable(tester);
      });
    }

    // P4-U07: the editor is a modal with X; Skriv själv is a subpage; each
    // has one green save, B-158
    int heroCount(WidgetTester tester) => tester
        .widgetList<FilledButton>(find.byType(FilledButton))
        .where(
          (b) =>
              b.style?.backgroundColor?.resolve(const {}) ==
              AppModeColors.actionFill(Brightness.light),
        )
        .length;

    testWidgets('the edit screen is a modal with X and one green save', (
      tester,
    ) async {
      await tester.pumpWidget(
        createLocalizedTestApp(
          child: EditRecipeView(recipe: recipeWithMealType('dinner')),
          wrapInScaffold: false,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('recipe-form-close')), findsOneWidget);
      expect(find.byTooltip('Stäng editorn'), findsOneWidget);
      expect(find.byKey(const ValueKey('butleryTopBar.back')), findsNothing);
      expect(find.byType(AppBar), findsNothing);
      expect(heroCount(tester), 1);
    });

    testWidgets('Skriv själv is a subpage with X and one green save', (
      tester,
    ) async {
      await pumpSkrivSjalv(tester, 'dinner');

      final bar = tester.widget<ButleryTopBar>(find.byType(ButleryTopBar));
      expect(bar.pattern, ButleryTopBarPattern.undersida);
      // One form for every entry: X in the bar, never a back arrow.
      expect(find.byKey(const ValueKey('recipe-form-close')), findsOneWidget);
      expect(find.byKey(const ValueKey('butleryTopBar.back')), findsNothing);
      expect(find.byType(AppBar), findsNothing);
      expect(heroCount(tester), 1);
    });
  });
}
