// The recipe card's ⋯ menu (HM-34: a sheet from below): its six actions, and
// which card style carries a swipe.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/unified/unified_shopping_service.dart';
import 'package:butlery/viewmodels/recipe_list_viewmodel.dart';
import 'package:butlery/views/mina_recept/recipe_card_widget.dart';
import 'package:butlery/widgets/common/dialogs/recipe_add_to_list_dialog.dart';
import 'package:butlery/widgets/common/dialogs/slot_picker_dialog.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_header.dart';

import '../../../infrastructure/builders/recipe_builder.dart';
import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../infrastructure/helpers/widget_test_app.dart';
import '../../../test_support/base_unit_test.dart';
import '../../../test_support/invited_recipes.dart';

class _MockRecipeListViewModel extends Mock implements RecipeListViewModel {}

class _MockPlanService extends Mock implements WeeklyMenuPlanService {
  @override
  Stream<void> get savedOrWritten => const Stream<void>.empty();
}

void main() {
  late _MockRecipeListViewModel viewModel;
  late List<Recipe> deleted;

  final l10n = AppLocalizationsSv();
  final menuButton = find.byKey(const ValueKey('recipe-actions-r1'));

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
  });

  tearDown(() async {
    await TestServiceLocator.reset();
  });

  setUp(() async {
    await TestServiceLocator.initialize();
    final plan = _MockPlanService();
    when(() => plan.readWeek(any())).thenAnswer(
      (i) async => WeeklyMenuPlanRead(
        plan: WeeklyMenuPlan.empty(
          userId: 'u',
          date: IsoWeekUtils.weekStartOf(
            i.positionalArguments.single as DateTime,
          ),
        ),
        readFailed: false,
      ),
    );
    TestServiceLocator.registerMock<WeeklyMenuPlanService>(plan);
    production.ServiceLocator.initialize(DIContainer());
    deleted = [];
    viewModel = _MockRecipeListViewModel();
    when(() => viewModel.selectedIds).thenReturn(const <String>{});
    when(() => viewModel.isSelectionMode).thenReturn(false);
    when(() => viewModel.isGridView).thenReturn(false);
    when(() => viewModel.pantryOnly).thenReturn(false);
    when(() => viewModel.pantryMatches).thenReturn(const {});
    when(() => viewModel.pooledStats).thenReturn(const {});
    when(() => viewModel.enterSelectionMode(any())).thenReturn(null);
    when(() => viewModel.clearSelection()).thenReturn(null);
  });

  Recipe makeRecipe() =>
      (RecipeBuilder()
            ..id = 'r1'
            ..title = 'Köttbullar'
            ..imageUrls = [])
          .build();

  Future<void> pumpCard(
    WidgetTester tester, {
    required bool grid,
    Recipe? of,
  }) async {
    when(() => viewModel.isGridView).thenReturn(grid);
    final recipe = of ?? makeRecipe();
    await tester.pumpWidget(
      createLocalizedTestApp(
        wrapInScaffold: false,
        child: Scaffold(
          body: Center(
            child: SizedBox(
              width: 360,
              child: MinaReceptRecipeCard(
                viewModel: viewModel,
                recipe: recipe,
                onDelete: deleted.add,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> openMenu(WidgetTester tester, {bool grid = false}) async {
    await pumpCard(tester, grid: grid);
    await tester.tap(menuButton);
    await tester.pumpAndSettle();
  }

  Finder action(String name) => find.byKey(ValueKey('recipe-action-$name'));

  for (final grid in [false, true]) {
    final style = grid ? 'grid' : 'list';

    testWidgets('$style: the menu is a sheet from below, titled with the '
        'recipe, with the six actions', (tester) async {
      await openMenu(tester, grid: grid);

      expect(find.byType(BottomSheet), findsOneWidget);
      expect(
        tester
            .widget<ButlerySheetHeader>(find.byType(ButlerySheetHeader))
            .title,
        'Köttbullar',
      );
      for (final (name, label) in [
        ('edit', l10n.commonEdit),
        ('weekMenu', l10n.bulkAddToMenu),
        ('shoppingList', l10n.recipeCreateShoppingList),
        ('share', l10n.commonShare),
        ('select', l10n.selectionEnter),
        ('delete', l10n.recipeDeleteAction),
      ]) {
        expect(
          find.descendant(of: action(name), matching: find.text(label)),
          findsOneWidget,
          reason: name,
        );
      }
    });
  }

  testWidgets('Välj makes this recipe the selection and keeps it selected', (
    tester,
  ) async {
    await openMenu(tester);

    await tester.tap(action('select'));
    await tester.pumpAndSettle();

    verify(() => viewModel.enterSelectionMode('r1')).called(1);
    // The bulk actions clear the selection when they finish; Välj must not.
    verifyNever(() => viewModel.clearSelection());
  });

  testWidgets('Radera asks first and deletes nothing until confirmed', (
    tester,
  ) async {
    await openMenu(tester);

    await tester.tap(action('delete'));
    await tester.pumpAndSettle();

    expect(find.text(l10n.commonCancel), findsOneWidget);
    expect(deleted, isEmpty);
    expect(find.byType(BottomSheet), findsNothing);
  });

  testWidgets('the grid card has no swipe', (tester) async {
    await pumpCard(tester, grid: true);

    expect(find.byType(Dismissible), findsNothing);
    expect(menuButton, findsOneWidget);
  });

  testWidgets('the list card keeps its swipe', (tester) async {
    await pumpCard(tester, grid: false);

    expect(find.byType(Dismissible), findsOneWidget);
  });

  // BUT-2660: a recipe the user is invited to is not theirs to edit, share or
  // delete.
  Future<void> pumpInvited(WidgetTester tester, {required bool grid}) async {
    when(() => viewModel.isGridView).thenReturn(grid);
    await tester.pumpWidget(
      createLocalizedTestApp(
        wrapInScaffold: false,
        child: Scaffold(
          body: Center(
            child: SizedBox(
              width: 360,
              child: MinaReceptRecipeCard(
                viewModel: viewModel,
                recipe: invitedRecipe('r1', title: 'Annas lasagne'),
                onDelete: deleted.add,
              ),
            ),
          ),
        ),
      ),
    );
  }

  for (final grid in [false, true]) {
    final style = grid ? 'grid' : 'list';

    testWidgets('$style: an invited recipe says whose it is and offers Lämna '
        'in place of Redigera, Dela and Radera', (tester) async {
      await pumpInvited(tester, grid: grid);
      expect(
        find.text(l10n.recipeInvitedOwner('Annas', 'Anna')),
        findsOneWidget,
      );

      await tester.tap(menuButton);
      await tester.pumpAndSettle();

      for (final name in ['weekMenu', 'shoppingList', 'copy', 'select']) {
        expect(action(name), findsOneWidget, reason: name);
      }
      expect(action('leave'), findsOneWidget);
      for (final name in ['edit', 'share', 'delete']) {
        expect(action(name), findsNothing, reason: name);
      }
    });
  }

  testWidgets('an invited recipe swipes one way only, to Lämna', (
    tester,
  ) async {
    await pumpInvited(tester, grid: false);

    expect(
      tester.widget<Dismissible>(find.byType(Dismissible)).direction,
      DismissDirection.endToStart,
    );
  });

  testWidgets('an own recipe has no owner line', (tester) async {
    await pumpCard(tester, grid: false);

    expect(find.textContaining('recept'), findsNothing);
  });

  // The card sits in the Mina recept list, where no RecipeDetailViewModel
  // is provided; both actions must still reach their dialog.
  testWidgets('Veckomeny opens the slot picker for this recipe', (
    tester,
  ) async {
    when(() => viewModel.selectedRecipes).thenReturn([makeRecipe()]);
    await openMenu(tester);

    await tester.tap(action('weekMenu'));
    await tester.pumpAndSettle();

    expect(find.byType(SlotPickerDialog), findsOneWidget);
    verify(() => viewModel.enterSelectionMode('r1')).called(1);
  });

  testWidgets('Inköpslista opens the add-to-list dialog without a detail '
      'view model', (tester) async {
    TestServiceLocator.registerMock<UnifiedShoppingService>(
      MockUnifiedShoppingService(),
    );
    await openMenu(tester);

    await tester.tap(action('shoppingList'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byType(RecipeAddToListDialog), findsOneWidget);
    expect(find.text('Köttbullar'), findsWidgets);
  });

  // FO-50: a recipe that names no portions is never given a made-up count.
  for (final (portions, reason) in [(null, 'no count'), (4, 'control')]) {
    testWidgets('Inköpslista adds the amounts as written ($reason)', (
      tester,
    ) async {
      TestServiceLocator.registerMock<UnifiedShoppingService>(
        MockUnifiedShoppingService(),
      );
      await pumpCard(
        tester,
        grid: false,
        of: RecipeFactory.build(
          id: 'r1',
          title: 'Vispad grädde',
          ingredients: ['3 dl grädde'],
          portions: portions,
        ),
      );
      await tester.tap(menuButton);
      await tester.pumpAndSettle();

      await tester.tap(action('shoppingList'));
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: find.byType(RecipeAddToListDialog),
          matching: find.textContaining('3 dl'),
        ),
        findsOneWidget,
      );
    });
  }
}
