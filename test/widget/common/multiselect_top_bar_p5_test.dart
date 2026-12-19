// P5-U31 / P5-U32: multi-select as a top-bar state.
//
// "Välj" is the visible way in (B-46), shown from two rows
// In selection mode the counter replaces the title
// and Avbryt the back arrow, and the bar changes content, not height
// Actions that need a selection are off at zero with
// their names readable, in the disabled role and never
// through opacity (tokens.json:71-74, :198). "Markera alla" is a toggle

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/pantry/pantry_selection_manager.dart';
import 'package:butlery/viewmodels/personal_tags/personal_tag_selection_manager.dart';
import 'package:butlery/viewmodels/recipe_list/recipe_selection_manager.dart';
import 'package:butlery/viewmodels/recipe_list_viewmodel.dart';
import 'package:butlery/viewmodels/shopping/shopping_selection_manager.dart';
import 'package:butlery/views/mina_recept/selection_app_bar.dart';
import '../../infrastructure/helpers/mina_recept_selection_bar.dart';
import 'package:butlery/views/mina_recept_view.dart';
import 'package:butlery/widgets/common/butlery_top_bar.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/selection_bulk_bar.dart';

import '../../infrastructure/builders/recipe_builder.dart';
import '../../test_support/base_unit_test.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';

class _MockRecipeListViewModel extends Mock implements RecipeListViewModel {}

Widget _app(Widget child, {ThemeData? theme, double textScale = 1.0}) =>
    MaterialApp(
      theme: theme ?? AppTheme.lightTheme,
      locale: const Locale('sv'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: MediaQuery.withClampedTextScaling(
        minScaleFactor: textScale,
        maxScaleFactor: textScale,
        child: child,
      ),
    );

Recipe _recipe(String id) =>
    (RecipeBuilder()
          ..id = id
          ..title = 'Recept $id'
          ..imageUrls = [])
        .build();

void main() {
  setUpAll(() async {
    await BaseUnitTest.setupUnit();
  });

  group('ButlerySelectButton.shownFor', () {
    test('no entry below two rows', () {
      expect(ButlerySelectButton.shownFor(0), isFalse);
      expect(ButlerySelectButton.shownFor(1), isFalse);
      expect(ButlerySelectButton.shownFor(2), isTrue);
      expect(ButlerySelectButton.shownFor(40), isTrue);
    });
  });

  group('the bar changes content, not height', () {
    Future<double> barHeight(
      WidgetTester tester,
      PreferredSizeWidget bar, {
      double textScale = 1.0,
    }) async {
      await tester.pumpWidget(
        _app(Scaffold(appBar: bar), textScale: textScale),
      );
      await tester.pumpAndSettle();
      return tester.getSize(find.byType(ButleryTopBar)).height;
    }

    for (final scale in [1.0, 2.0]) {
      testWidgets('root bar at text scale $scale', (tester) async {
        final normal = await barHeight(
          tester,
          ButleryTopBar.rot(
            title: 'Inköp',
            secondaryLine: 'Veckans inköp · 4 av 16 klara',
            actions: [
              ButlerySelectButton(onPressed: () {}),
              IconButton(
                icon: const ButleryIcon(ButleryIcons.moreVertical),
                onPressed: () {},
              ),
            ],
          ),
          textScale: scale,
        );
        final selecting = await barHeight(
          tester,
          ButleryTopBar.rot(
            title: '3 valda',
            secondaryLine: 'Veckans inköp · 4 av 16 klara',
            leading: ButleryCancelSelectionButton(onPressed: () {}),
          ),
          textScale: scale,
        );

        expect(selecting, normal);
      });

      testWidgets('subpage bar at text scale $scale', (tester) async {
        final normal = await barHeight(
          tester,
          ButleryTopBar.undersida(
            title: 'Egna taggar',
            onBack: () {},
            actions: [ButlerySelectButton(onPressed: () {})],
          ),
          textScale: scale,
        );
        final selecting = await barHeight(
          tester,
          ButleryTopBar.undersida(
            title: '0 valda',
            leading: ButleryCancelSelectionButton(onPressed: () {}),
            actions: const [
              IconButton(
                icon: ButleryIcon(ButleryIcons.trash2),
                onPressed: null,
              ),
            ],
          ),
          textScale: scale,
        );

        expect(selecting, normal);
      });
    }
  });

  group('off at zero, in the disabled role (P5-U32)', () {
    for (final (name, theme, brightness) in [
      ('light', AppTheme.lightTheme, Brightness.light),
      ('dark', AppTheme.darkTheme, Brightness.dark),
    ]) {
      testWidgets('root bar icon action ($name)', (tester) async {
        await tester.pumpWidget(
          _app(
            Scaffold(
              appBar: ButleryTopBar.rot(
                title: '0 valda',
                actions: const [
                  IconButton(
                    icon: ButleryIcon(ButleryIcons.tag),
                    onPressed: null,
                  ),
                ],
              ),
            ),
            theme: theme,
          ),
        );
        await tester.pumpAndSettle();

        final icon = tester.widget<CustomPaint>(
          find.descendant(
            of: find.byIcon(ButleryIcons.tag),
            matching: find.byType(CustomPaint),
          ),
        );
        expect(
          (icon.painter! as ButleryGlyphPainter).color,
          AppModeColors.textDisabled(brightness),
        );
        expect(
          find.ancestor(
            of: find.byIcon(ButleryIcons.tag),
            matching: find.byType(Opacity),
          ),
          findsNothing,
        );
      });

      testWidgets('bottom bulk bar delete ($name)', (tester) async {
        await tester.pumpWidget(
          _app(
            Scaffold(
              bottomNavigationBar: SelectionBulkBar(
                count: 0,
                label: '0 valda',
                onClose: () {},
                onDelete: () {},
              ),
            ),
            theme: theme,
          ),
        );
        await tester.pumpAndSettle();

        final delete = find.ancestor(
          of: find.text('Ta bort'),
          matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
        );
        expect(tester.widget<ButtonStyleButton>(delete).onPressed, isNull);
        final label = tester.widget<RichText>(
          find.descendant(
            of: find.text('Ta bort'),
            matching: find.byType(RichText),
          ),
        );
        // The name stays readable: text.disabled.onRaised on surface.raised.
        expect(label.text.style?.color, AppModeColors.textDisabled(brightness));
        expect(
          find.ancestor(of: delete, matching: find.byType(Opacity)),
          findsNothing,
        );
      });
    }
  });

  group('the recipe list (P5-U31)', () {
    late _MockRecipeListViewModel viewModel;

    setUp(() {
      viewModel = _MockRecipeListViewModel();
      when(() => viewModel.selectedIds).thenReturn(const {});
      when(() => viewModel.selectedCount).thenReturn(0);
      when(() => viewModel.isSelectionMode).thenReturn(true);
    });

    Future<List<Widget>> entry(WidgetTester tester) async {
      late List<Widget> result;
      await tester.pumpWidget(
        _app(
          Builder(
            builder: (context) {
              result = buildMinaReceptSelectEntry(context, viewModel);
              return Scaffold(
                appBar: ButleryTopBar.rot(
                  title: 'Mina recept',
                  actions: result,
                ),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      return result;
    }

    testWidgets('one recipe gives no Välj', (tester) async {
      final stubbed = [_recipe('r1')];
      when(() => viewModel.recipes).thenReturn(stubbed);
      when(() => viewModel.matchingCount).thenReturn(stubbed.length);
      when(() => viewModel.libraryTotal).thenReturn(stubbed.length);

      expect(await entry(tester), isEmpty);
    });

    testWidgets('two recipes give "Välj", named "Välj recept", which starts '
        'selection with nothing ticked', (tester) async {
      final stubbed = [_recipe('r1'), _recipe('r2')];
      when(() => viewModel.recipes).thenReturn(stubbed);
      when(() => viewModel.matchingCount).thenReturn(stubbed.length);
      when(() => viewModel.libraryTotal).thenReturn(stubbed.length);
      when(() => viewModel.startSelection()).thenReturn(null);

      expect(await entry(tester), hasLength(1));
      expect(find.text('Välj'), findsOneWidget);
      expect(find.bySemanticsLabel('Välj recept'), findsOneWidget);

      await tester.tap(find.text('Välj'));
      verify(() => viewModel.startSelection()).called(1);
    });

    // B-46: the entry sits in Mina recept's own bar, first among its
    // actions like on the other surfaces
    Future<List<Widget>> rootActions(WidgetTester tester) async {
      late List<Widget> result;
      when(() => viewModel.isGridView).thenReturn(false);
      await tester.pumpWidget(
        _app(
          Builder(
            builder: (context) {
              result = minaReceptRootActions(context, viewModel);
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      return result;
    }

    testWidgets('the Mina recept bar carries "Välj" first from two recipes', (
      tester,
    ) async {
      final stubbed = [_recipe('r1'), _recipe('r2')];
      when(() => viewModel.recipes).thenReturn(stubbed);
      when(() => viewModel.matchingCount).thenReturn(stubbed.length);
      when(() => viewModel.libraryTotal).thenReturn(stubbed.length);

      final actions = await rootActions(tester);
      expect(actions.first, isA<ButlerySelectButton>());
      expect(actions.first.key, const ValueKey('mina-recept-select-enter'));
    });

    testWidgets('"Välj" follows the matching recipes, not the loaded page', (
      tester,
    ) async {
      when(() => viewModel.recipes).thenReturn([_recipe('r1')]);
      when(() => viewModel.matchingCount).thenReturn(120);
      when(() => viewModel.libraryTotal).thenReturn(120);

      final actions = await rootActions(tester);
      expect(actions.first, isA<ButlerySelectButton>());
    });

    testWidgets('the Mina recept bar has no "Välj" with one recipe', (
      tester,
    ) async {
      final stubbed = [_recipe('r1')];
      when(() => viewModel.recipes).thenReturn(stubbed);
      when(() => viewModel.matchingCount).thenReturn(stubbed.length);
      when(() => viewModel.libraryTotal).thenReturn(stubbed.length);

      final actions = await rootActions(tester);
      expect(actions.whereType<ButlerySelectButton>(), isEmpty);
      // The ingredient search and the grid/list toggle. Q6-16 = B: the
      // offline icon went with the top bar; Hem's offline banner says it.
      expect(actions, hasLength(2));
    });

    Future<void> pumpBox(WidgetTester tester) async {
      await tester.pumpWidget(
        _app(buildMinaReceptSelectionBoxScaffold(viewModel)),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('"Markera alla" counts every match, not the loaded page', (
      tester,
    ) async {
      when(() => viewModel.recipes).thenReturn([_recipe('r1')]);
      when(() => viewModel.matchingCount).thenReturn(120);
      when(() => viewModel.libraryTotal).thenReturn(120);
      when(() => viewModel.allSelected).thenReturn(false);

      await pumpBox(tester);

      expect(find.text('Markera alla 120'), findsOneWidget);
    });

    testWidgets('"Markera alla" counts the list and selects all', (
      tester,
    ) async {
      final stubbed = [_recipe('r1'), _recipe('r2')];
      when(() => viewModel.recipes).thenReturn(stubbed);
      when(() => viewModel.matchingCount).thenReturn(stubbed.length);
      when(() => viewModel.libraryTotal).thenReturn(stubbed.length);
      when(() => viewModel.allSelected).thenReturn(false);
      when(() => viewModel.selectAll()).thenReturn(null);

      await pumpBox(tester);
      await tester.tap(find.text('Markera alla 2'));
      await tester.pumpAndSettle();

      verify(() => viewModel.selectAll()).called(1);
    });

    testWidgets('with everything ticked it unticks, and selection stays', (
      tester,
    ) async {
      final stubbed = [_recipe('r1'), _recipe('r2')];
      when(() => viewModel.recipes).thenReturn(stubbed);
      when(() => viewModel.matchingCount).thenReturn(stubbed.length);
      when(() => viewModel.libraryTotal).thenReturn(stubbed.length);
      when(() => viewModel.selectedIds).thenReturn(const {'r1', 'r2'});
      when(() => viewModel.selectedCount).thenReturn(2);
      when(() => viewModel.allSelected).thenReturn(true);
      when(() => viewModel.deselectAll()).thenReturn(null);

      await pumpBox(tester);
      await tester.tap(find.text('Avmarkera alla'));
      await tester.pumpAndSettle();

      verify(() => viewModel.deselectAll()).called(1);
      verifyNever(() => viewModel.clearSelection());
    });

    testWidgets('at zero the box keeps disabled names readable, no fade', (
      tester,
    ) async {
      final stubbed = [_recipe('r1'), _recipe('r2')];
      when(() => viewModel.recipes).thenReturn(stubbed);
      when(() => viewModel.matchingCount).thenReturn(stubbed.length);
      when(() => viewModel.libraryTotal).thenReturn(stubbed.length);
      when(() => viewModel.allSelected).thenReturn(false);

      await pumpBox(tester);

      for (final key in [
        'mina-recept-bulk-export',
        'mina-recept-bulk-delete',
      ]) {
        final button = find.byKey(ValueKey(key));
        final label = tester.widget<RichText>(
          find.descendant(of: button, matching: find.byType(RichText)).first,
        );
        // The delete button is a filled danger button, so its disabled label
        // is the filled-button disabled ink, not the outlined one.
        expect(
          label.text.style?.color,
          key == 'mina-recept-bulk-delete'
              ? AppTheme.lightTheme.colorScheme.onSurface
              : AppModeColors.textSecondaryOnRaised(Brightness.light),
          reason: key,
        );
        expect(
          find.ancestor(of: button, matching: find.byType(Opacity)),
          findsNothing,
          reason: key,
        );
      }
    });
  });

  group('selection managers: Välj and the toggle', () {
    test('startSelection enters at zero; deselectAll keeps the mode', () {
      final recipe = RecipeSelectionManager()..startSelection();
      expect((recipe.isSelectionMode, recipe.selectedCount), (true, 0));
      recipe
        ..selectAll(['a', 'b'])
        ..deselectAll();
      expect((recipe.isSelectionMode, recipe.selectedCount), (true, 0));

      final shopping = ShoppingSelectionManager()..startSelection();
      expect((shopping.isSelectionMode, shopping.selectedCount), (true, 0));
      shopping
        ..toggleSelection('a')
        ..deselectAll();
      expect((shopping.isSelectionMode, shopping.selectedCount), (true, 0));

      final pantry = PantrySelectionManager()..startSelection();
      expect((pantry.isSelectionMode, pantry.selectedCount), (true, 0));
      pantry
        ..toggleSelection('a')
        ..deselectAll();
      expect((pantry.isSelectionMode, pantry.selectedCount), (true, 0));

      final tags = PersonalTagSelectionManager()..startSelection();
      expect((tags.isSelectionMode, tags.selectedCount), (true, 0));
      tags
        ..toggle('a')
        ..deselectAll();
      expect((tags.isSelectionMode, tags.selectedCount), (true, 0));
    });

    test('taking the last tick off a row still leaves the mode', () {
      final pantry = PantrySelectionManager()
        ..startSelection()
        ..toggleSelection('a')
        ..toggleSelection('a');
      expect(pantry.isSelectionMode, isFalse);
    });
  });
}
