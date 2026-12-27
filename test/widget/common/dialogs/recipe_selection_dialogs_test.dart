/// Widget tests for the `recipe_selection_dialogs` family.
///
/// Covers the list items inside the two dialogs, [RecipeShareListItem] and
/// [MenuRecipeListItem]: recipe metadata, the Swedish "Delad" badge and the
/// tap/checkbox callbacks.
library;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/friend_category.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/widgets/common/dialogs/recipe_selection/friend_recipe_sharing_dialog.dart';
import 'package:butlery/widgets/common/dialogs/recipe_selection/group_recipe_sharing_dialog.dart';
import 'package:butlery/widgets/common/dialogs/recipe_selection/recipe_share_list_item.dart';
import 'package:butlery/widgets/common/dialogs/recipe_selection/menu_recipe_selection_dialog.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/input/butlery_checkbox.dart';
import 'package:butlery/theme/app_colors.dart';
import 'package:butlery/theme/app_colors_dark.dart';
import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/viewmodels/recipe_list_viewmodel.dart';
import 'package:butlery/widgets/common/navigation/add_sheet.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/mocks/production_mocks.dart';

Widget _wrap(Widget child) => MaterialApp(
  theme: AppTheme.lightTheme,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  locale: const Locale('sv'),
  home: Scaffold(body: child),
);

UserProfile _friend({String name = 'Anna', String uid = 'friend-1'}) {
  return UserProfile(
    uid: uid,
    displayName: name,
    email: 'anna@example.com',
    joinedAt: DateTime.utc(2024, 1, 1),
    lastActiveAt: DateTime.utc(2024, 1, 1),
  );
}

Recipe _recipe({
  String id = 'recipe-1',
  String title = 'Carbonara',
  String mealType = 'Middag',
  String description = 'Klassisk italiensk pasta',
  int? timeMinutes = 30,
  int? portions = 4,
  List<String> imageUrls = const [],
  TagResult? tagResult,
}) {
  return Recipe(
    core: RecipeCore(
      id: id,
      title: title,
      description: description,
      ingredients: const ['pasta', 'agg', 'bacon'],
      instructions: const ['Koka pasta'],
      mealType: mealType,
      timeMinutes: timeMinutes,
      portions: portions,
      imageUrls: imageUrls,
      tagResult: tagResult,
    ),
    type: RecipeType.personal,
  );
}

Widget _wrapThemed(Widget child, ThemeData theme) => MaterialApp(
  theme: theme,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  locale: const Locale('sv'),
  home: Scaffold(body: child),
);

BoxDecoration _boxAround(WidgetTester tester, Finder of) => tester
    .widgetList<Container>(
      find.ancestor(of: of, matching: find.byType(Container)),
    )
    .map((c) => c.decoration)
    .whereType<BoxDecoration>()
    .firstWhere((d) => d.color != null);

/// A recipe list that has loaded and holds nothing.
class _EmptyRecipeList extends Fake
    with ChangeNotifier
    implements RecipeListViewModel {
  @override
  bool get isLoading => false;

  @override
  bool get hasError => false;

  @override
  List<Recipe> get recipes => const [];

  @override
  List<Recipe> get allMatching => recipes;
}

class _FixedRecipeList extends Fake
    with ChangeNotifier
    implements RecipeListViewModel {
  _FixedRecipeList(this._recipes);
  final List<Recipe> _recipes;

  @override
  bool get isLoading => false;

  @override
  bool get hasError => false;

  @override
  List<Recipe> get recipes => _recipes.take(50).toList();

  @override
  List<Recipe> get allMatching => _recipes;
}

void main() {
  group('Recipe selection dialog widgets', () {
    test('FriendRecipeSharingDialog can be constructed with a friend', () {
      // Construction is pure (no ServiceLocator access) — only build() reads
      // from DI. Verifying construction protects the public API.
      final w = FriendRecipeSharingDialog(friend: _friend());
      expect(w.friend.uid, 'friend-1');
    });

    test(
      'MenuRecipeSelectionDialog can be constructed with a categoryName',
      () {
        final w = const MenuRecipeSelectionDialog(categoryName: 'Lunch');
        expect(w.categoryName, 'Lunch');
      },
    );
  });

  group('RecipeShareListItem rendering', () {
    testWidgets('renders title, mealType, description, time, and portions', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          RecipeShareListItem(
            recipe: _recipe(),
            isSelected: false,
            isAlreadyShared: false,
            onSelectionChanged: (_) {},
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Carbonara'), findsOneWidget);
      expect(find.text('Middag'), findsOneWidget);
      expect(find.text('Klassisk italiensk pasta'), findsOneWidget);
      expect(find.text('30 min'), findsOneWidget);
      expect(find.text('4 port.'), findsOneWidget);
    });

    testWidgets('checkbox value reflects isSelected=true', (tester) async {
      await tester.pumpWidget(
        _wrap(
          RecipeShareListItem(
            recipe: _recipe(),
            isSelected: true,
            isAlreadyShared: false,
            onSelectionChanged: (_) {},
          ),
        ),
      );
      await tester.pump();

      final cb = tester.widget<Checkbox>(find.byType(Checkbox));
      expect(cb.value, isTrue);
    });

    testWidgets('row tap fires onSelectionChanged with the inverted value', (
      tester,
    ) async {
      bool? lastValue;
      await tester.pumpWidget(
        _wrap(
          RecipeShareListItem(
            recipe: _recipe(),
            isSelected: false,
            isAlreadyShared: false,
            onSelectionChanged: (v) => lastValue = v,
          ),
        ),
      );
      await tester.pump();

      await tester.tap(find.byType(ListTile));
      await tester.pump();

      expect(
        lastValue,
        isTrue,
        reason: 'tapping an unselected row should propose selection',
      );
    });

    testWidgets('checkbox tap fires onSelectionChanged with the new value', (
      tester,
    ) async {
      bool? lastValue;
      await tester.pumpWidget(
        _wrap(
          RecipeShareListItem(
            recipe: _recipe(),
            isSelected: false,
            isAlreadyShared: false,
            onSelectionChanged: (v) => lastValue = v,
          ),
        ),
      );
      await tester.pump();

      await tester.tap(find.byType(Checkbox));
      await tester.pump();

      expect(lastValue, isTrue);
    });

    testWidgets('isAlreadyShared shows the Swedish "Delad" badge', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          RecipeShareListItem(
            recipe: _recipe(),
            isSelected: false,
            isAlreadyShared: true,
            onSelectionChanged: (_) {},
          ),
        ),
      );
      await tester.pump();

      // From app_sv.arb → "dialogAlreadyShared": "Delad"
      expect(find.text('Delad'), findsOneWidget);
    });

    testWidgets('isAlreadyShared=false hides the "Delad" badge', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          RecipeShareListItem(
            recipe: _recipe(),
            isSelected: false,
            isAlreadyShared: false,
            onSelectionChanged: (_) {},
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Delad'), findsNothing);
    });

    testWidgets('empty description suppresses the description Text widget', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          RecipeShareListItem(
            recipe: _recipe(description: ''),
            isSelected: false,
            isAlreadyShared: false,
            onSelectionChanged: (_) {},
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Klassisk italiensk pasta'), findsNothing);
    });

    testWidgets('null timeMinutes hides the access_time icon and minute text', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          RecipeShareListItem(
            recipe: _recipe(timeMinutes: null),
            isSelected: false,
            isAlreadyShared: false,
            onSelectionChanged: (_) {},
          ),
        ),
      );
      await tester.pump();

      expect(find.byIcon(ButleryIcons.clock), findsNothing);
      expect(find.text('30 min'), findsNothing);
    });

    testWidgets('null portions hides the people icon and "port" text', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          RecipeShareListItem(
            recipe: _recipe(portions: null),
            isSelected: false,
            isAlreadyShared: false,
            onSelectionChanged: (_) {},
          ),
        ),
      );
      await tester.pump();

      expect(find.byIcon(ButleryIcons.users), findsNothing);
      expect(find.text('4 port.'), findsNothing);
    });

    testWidgets(
      'empty imageUrls renders the restaurant_menu placeholder icon',
      (tester) async {
        await tester.pumpWidget(
          _wrap(
            RecipeShareListItem(
              recipe: _recipe(),
              isSelected: false,
              isAlreadyShared: false,
              onSelectionChanged: (_) {},
            ),
          ),
        );
        await tester.pump();

        expect(find.byIcon(ButleryIcons.utensils), findsOneWidget);
      },
    );
  });

  testWidgets('a long name takes two lines at normal text size', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        Center(
          child: SizedBox(
            width: 280,
            child: RecipeShareListItem(
              recipe: _recipe(title: 'Köttbullar med potatis och lingon'),
              isSelected: false,
              isAlreadyShared: false,
              onSelectionChanged: (_) {},
            ),
          ),
        ),
      ),
    );
    final title = tester.widget<Text>(find.textContaining('Köttbullar'));
    expect(title.maxLines, 2);
    final height = tester.getSize(find.textContaining('Köttbullar')).height;
    expect(
      height,
      greaterThan(tester.getSize(find.text('Middag')).height * 1.5),
    );
  });

  // BUT-2208: the friend dialog's copy of this row spaced the time, the dot
  // and the portions with heights, so they ran together.
  testWidgets('the time, the dot and the portions sit apart', (tester) async {
    await tester.pumpWidget(
      _wrap(
        RecipeShareListItem(
          recipe: _recipe(),
          isSelected: false,
          isAlreadyShared: false,
          onSelectionChanged: (_) {},
        ),
      ),
    );
    await tester.pump();
    double gap(Finder left, Finder right) =>
        tester.getTopLeft(right).dx - tester.getTopRight(left).dx;
    expect(
      gap(find.byIcon(ButleryIcons.clock), find.text('30 min')),
      AppDimensions.space4,
    );
    expect(gap(find.text('30 min'), find.text('·')), AppDimensions.space8);
    expect(
      gap(find.text('·'), find.byIcon(ButleryIcons.users)),
      AppDimensions.space8,
    );
  });

  group('MenuRecipeListItem rendering', () {
    testWidgets('renders title, mealType, time, and portions', (tester) async {
      await tester.pumpWidget(
        _wrap(
          MenuRecipeListItem(
            recipe: _recipe(),
            isSelected: false,
            onSelectionChanged: (_) {},
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Carbonara'), findsOneWidget);
      expect(find.text('Middag'), findsOneWidget);
      expect(find.text('30 min'), findsOneWidget);
      expect(find.text('4 port.'), findsOneWidget);
    });

    testWidgets('checkbox reflects isSelected=true', (tester) async {
      await tester.pumpWidget(
        _wrap(
          MenuRecipeListItem(
            recipe: _recipe(),
            isSelected: true,
            onSelectionChanged: (_) {},
          ),
        ),
      );
      await tester.pump();

      final cb = tester.widget<Checkbox>(find.byType(Checkbox));
      expect(cb.value, isTrue);
    });

    testWidgets('row tap on a selected item proposes deselect (false)', (
      tester,
    ) async {
      bool? lastValue;
      await tester.pumpWidget(
        _wrap(
          MenuRecipeListItem(
            recipe: _recipe(),
            isSelected: true,
            onSelectionChanged: (v) => lastValue = v,
          ),
        ),
      );
      await tester.pump();

      await tester.tap(find.byType(ListTile));
      await tester.pump();

      expect(lastValue, isFalse);
    });

    testWidgets('row tap on an unselected item proposes select (true)', (
      tester,
    ) async {
      bool? lastValue;
      await tester.pumpWidget(
        _wrap(
          MenuRecipeListItem(
            recipe: _recipe(),
            isSelected: false,
            onSelectionChanged: (v) => lastValue = v,
          ),
        ),
      );
      await tester.pump();

      await tester.tap(find.byType(ListTile));
      await tester.pump();

      expect(lastValue, isTrue);
    });

    testWidgets('checkbox tap fires onSelectionChanged', (tester) async {
      bool? lastValue;
      await tester.pumpWidget(
        _wrap(
          MenuRecipeListItem(
            recipe: _recipe(),
            isSelected: false,
            onSelectionChanged: (v) => lastValue = v,
          ),
        ),
      );
      await tester.pump();

      await tester.tap(find.byType(Checkbox));
      await tester.pump();

      expect(lastValue, isTrue);
    });

    testWidgets('empty description hides the description Text', (tester) async {
      await tester.pumpWidget(
        _wrap(
          MenuRecipeListItem(
            recipe: _recipe(description: ''),
            isSelected: false,
            onSelectionChanged: (_) {},
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Klassisk italiensk pasta'), findsNothing);
    });

    testWidgets('null timeMinutes hides the time icon and text', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          MenuRecipeListItem(
            recipe: _recipe(timeMinutes: null),
            isSelected: false,
            onSelectionChanged: (_) {},
          ),
        ),
      );
      await tester.pump();

      expect(find.byIcon(ButleryIcons.clock), findsNothing);
      expect(find.text('30 min'), findsNothing);
    });

    testWidgets('null portions hides the people icon and text', (tester) async {
      await tester.pumpWidget(
        _wrap(
          MenuRecipeListItem(
            recipe: _recipe(portions: null),
            isSelected: false,
            onSelectionChanged: (_) {},
          ),
        ),
      );
      await tester.pump();

      expect(find.byIcon(ButleryIcons.users), findsNothing);
      expect(find.text('4 port.'), findsNothing);
    });

    testWidgets(
      'empty imageUrls renders the restaurant_menu placeholder icon',
      (tester) async {
        await tester.pumpWidget(
          _wrap(
            MenuRecipeListItem(
              recipe: _recipe(),
              isSelected: false,
              onSelectionChanged: (_) {},
            ),
          ),
        );
        await tester.pump();

        expect(find.byIcon(ButleryIcons.utensils), findsOneWidget);
      },
    );
  });

  // BUT-2183 5b: fills leave the old opacity steps. "Delad" is a done notice
  // (B83-2: tint fill, no border) and the placeholder tile is surface.raised,
  // or surface.tint.success once the recipe is shared.
  group('recipe selection tokens (BUT-2183)', () {
    for (final (name, theme, raised, successTint, onSuccess) in [
      (
        'light',
        AppTheme.lightTheme,
        AppColors.lightColorScheme.surfaceContainerHighest,
        AppColors.surfaceTintSuccess,
        AppColors.onSuccessContainer,
      ),
      (
        'dark',
        AppTheme.darkTheme,
        AppColors.darkColorScheme.surfaceContainerHighest,
        AppColorsDark.surfaceTintSuccess,
        AppColorsDark.onSuccessContainer,
      ),
    ]) {
      testWidgets('$name: the "Delad" badge is tint.success without a border '
          'and carries onSuccessContainer text', (tester) async {
        await tester.pumpWidget(
          _wrapThemed(
            RecipeShareListItem(
              recipe: _recipe(),
              isSelected: false,
              isAlreadyShared: true,
              onSelectionChanged: (_) {},
            ),
            theme,
          ),
        );
        await tester.pump();

        final badge = find.text('Delad');
        final box = _boxAround(tester, badge);
        expect(box.color, successTint);
        expect(box.border, isNull);
        expect(tester.widget<Text>(badge).style?.color, onSuccess);
      });

      testWidgets('$name: the friend placeholder is surface.raised, and '
          'tint.success when already shared', (tester) async {
        for (final shared in [false, true]) {
          await tester.pumpWidget(
            _wrapThemed(
              RecipeShareListItem(
                recipe: _recipe(),
                isSelected: false,
                isAlreadyShared: shared,
                onSelectionChanged: (_) {},
              ),
              theme,
            ),
          );
          await tester.pump();

          final box = _boxAround(tester, find.byIcon(ButleryIcons.utensils));
          expect(box.color, shared ? successTint : raised);
        }
      });

      testWidgets('$name: the menu placeholder is surface.raised', (
        tester,
      ) async {
        await tester.pumpWidget(
          _wrapThemed(
            MenuRecipeListItem(
              recipe: _recipe(),
              isSelected: false,
              onSelectionChanged: (_) {},
            ),
            theme,
          ),
        );
        await tester.pump();

        final box = _boxAround(tester, find.byIcon(ButleryIcons.utensils));
        expect(box.color, raised);
      });
    }
  });

  group('the empty-recipes action opens the add sheet', () {
    setUp(() async {
      await TestServiceLocator.reset();
      await TestServiceLocator.initialize();
      production.ServiceLocator.initialize(DIContainer());
    });

    tearDown(TestServiceLocator.reset);

    testWidgets('MenuRecipeSelectionDialog: no row is painted below the list, '
        'over the buttons', (tester) async {
      tester.view.physicalSize = const Size(420, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      TestServiceLocator.registerMock<RecipeListViewModel>(
        _FixedRecipeList([
          for (var i = 0; i < 30; i++)
            _recipe(id: 'r$i', title: 'Rätt $i', timeMinutes: null),
        ]),
      );
      final painted = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: painted,
          child: _wrap(const MenuRecipeSelectionDialog(categoryName: 'Lunch')),
        ),
      );
      await tester.pumpAndSettle();

      final list = tester.getRect(find.byType(ListView));
      late int below;
      late int row;
      await tester.runAsync(() async {
        final image =
            await (painted.currentContext!.findRenderObject()!
                    as RenderRepaintBoundary)
                .toImage();
        final bytes = (await image.toByteData())!;
        int at(double x, double y) =>
            bytes.getUint32((y.floor() * image.width + x.floor()) * 4);
        // Left of the text and the buttons.
        below = at(list.left + 3, list.bottom + 4);
        row = at(list.left + 3, list.top + 30);
        image.dispose();
      });
      final surface = AppTheme.lightTheme.dialogTheme.backgroundColor!;
      int channel(double value) => (value * 255).round();
      final dialog =
          channel(surface.r) << 24 |
          channel(surface.g) << 16 |
          channel(surface.b) << 8 |
          channel(surface.a);

      expect(row, isNot(dialog), reason: 'a row has a colour of its own');
      expect(below, dialog);
    });

    final addRecipes = AppLocalizationsSv().stateAddRecipes;

    Future<void> openDialog(WidgetTester tester, Widget dialog) async {
      await tester.pumpWidget(
        _wrap(
          Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  showDialog<void>(context: context, builder: (_) => dialog),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    testWidgets(
      'MenuRecipeSelectionDialog: closes itself and opens the sheet',
      (
        tester,
      ) async {
        TestServiceLocator.registerMock<RecipeListViewModel>(
          _EmptyRecipeList(),
        );

        await openDialog(
          tester,
          const MenuRecipeSelectionDialog(categoryName: 'Lunch'),
        );
        // Positive anchor: the empty state is what is on screen.
        expect(find.text(addRecipes), findsOneWidget);
        expect(find.byType(ButleryAddSheet), findsNothing);

        await tester.tap(find.text(addRecipes));
        await tester.pumpAndSettle();

        expect(find.byType(ButleryAddSheet), findsOneWidget);
        expect(find.byType(MenuRecipeSelectionDialog), findsNothing);
      },
    );

    testWidgets(
      'MenuRecipeSelectionDialog: adds a recipe past the first page of the '
      'library',
      (tester) async {
        TestServiceLocator.registerMock<RecipeListViewModel>(
          _FixedRecipeList([
            for (var i = 0; i < 60; i++)
              _recipe(id: 'r$i', title: 'Ärtsoppa', description: ''),
            _recipe(id: 'last', title: 'Rabarberpaj', description: ''),
          ]),
        );
        List<Recipe>? added;
        await tester.pumpWidget(
          _wrap(
            Builder(
              builder: (context) => TextButton(
                onPressed: () async => added = await showDialog<List<Recipe>>(
                  context: context,
                  builder: (_) =>
                      const MenuRecipeSelectionDialog(categoryName: 'Lunch'),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        );
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextField), 'rabarberpaj');
        await tester.pumpAndSettle();
        await tester.tap(find.text('Rabarberpaj'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Lägg till (1)'));
        await tester.pumpAndSettle();

        expect(added?.map((r) => r.id), ['last']);
      },
    );

    testWidgets(
      'MenuRecipeSelectionDialog: typing an auto-tag word finds a recipe '
      'whose title does not contain it',
      (tester) async {
        TestServiceLocator.registerMock<RecipeListViewModel>(
          _FixedRecipeList([
            _recipe(
              id: 'a',
              title: 'Mammas special',
              description: '',
              tagResult: TagResult(
                tags: const {'fredagsmys'},
                allergenStatus: const {},
                dietaryStatus: const {},
                coverage: 1.0,
                generatedAt: DateTime(2026, 1, 1),
              ),
            ),
            _recipe(id: 'b', title: 'Ärtsoppa', description: ''),
          ]),
        );

        await openDialog(
          tester,
          const MenuRecipeSelectionDialog(categoryName: 'Lunch'),
        );
        expect(find.text('Mammas special'), findsOneWidget);
        expect(find.text('Ärtsoppa'), findsOneWidget);

        await tester.enterText(find.byType(TextField), 'fredagsmys');
        await tester.pumpAndSettle();

        expect(find.text('Mammas special'), findsOneWidget);
        expect(find.text('Ärtsoppa'), findsNothing);
      },
    );

    group('a no the search cannot read is asked about:', () {
      final soup = _recipe(id: 'b', title: 'Ärtsoppa', description: '');

      Future<void> expectAsked(WidgetTester tester, Widget dialog) async {
        await openDialog(tester, dialog);
        expect(find.text('Ärtsoppa'), findsOneWidget);
        await tester.enterText(find.byType(TextField).first, 'räkor kliar');
        await tester.pumpAndSettle();
        expect(find.textContaining('Vi är osäkra på ”kliar”'), findsOneWidget);
      }

      void registerRecipes() =>
          TestServiceLocator.registerMock<UnifiedRecipeService>(
            MockUnifiedRecipeService()
              ..setRecipeState(recipes: [soup], isInitialized: true),
          );

      testWidgets('MenuRecipeSelectionDialog', (tester) async {
        TestServiceLocator.registerMock<RecipeListViewModel>(
          _FixedRecipeList([soup]),
        );
        await expectAsked(
          tester,
          const MenuRecipeSelectionDialog(categoryName: 'Lunch'),
        );
      });

      testWidgets('FriendRecipeSharingDialog', (tester) async {
        registerRecipes();
        await expectAsked(
          tester,
          FriendRecipeSharingDialog(friend: _friend()),
        );
      });

      testWidgets('GroupRecipeSharingDialog', (tester) async {
        registerRecipes();
        await expectAsked(
          tester,
          GroupRecipeSharingDialog(
            group: FriendCategory.create(ownerId: 'me', name: 'Matlaget'),
            members: [_friend()],
          ),
        );
      });
    });

    testWidgets(
      'FriendRecipeSharingDialog: closes itself and opens the sheet',
      (
        tester,
      ) async {
        final recipes = MockUnifiedRecipeService()
          ..setRecipeState(recipes: const [], isInitialized: true);
        TestServiceLocator.registerMock<UnifiedRecipeService>(recipes);

        await openDialog(tester, FriendRecipeSharingDialog(friend: _friend()));
        expect(find.text(addRecipes), findsOneWidget);
        expect(find.byType(ButleryAddSheet), findsNothing);

        await tester.tap(find.text(addRecipes));
        await tester.pumpAndSettle();

        expect(find.byType(ButleryAddSheet), findsOneWidget);
        expect(find.byType(FriendRecipeSharingDialog), findsNothing);
      },
    );

    testWidgets(
      'at 200 % the search scrolls away and the rows stay whole',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        TestServiceLocator.registerMock<RecipeListViewModel>(
          _FixedRecipeList([
            for (var i = 0; i < 6; i++)
              _recipe(id: 'r$i', title: 'Ärtsoppa $i'),
          ]),
        );

        await openDialog(
          tester,
          const MenuRecipeSelectionDialog(categoryName: 'Lunch'),
        );
        final search = find.byType(TextField);
        final before = tester.getTopLeft(search).dy;
        await tester.drag(find.byType(NestedScrollView), const Offset(0, -300));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(
          search.evaluate().isEmpty || tester.getTopLeft(search).dy < before,
          isTrue,
        );
        expect(find.byType(ButleryCheckbox), findsWidgets);
      },
    );
  });
}
