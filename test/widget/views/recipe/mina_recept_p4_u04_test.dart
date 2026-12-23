/// P4-U04: Mina recept takes in the new components.
///
/// - The selection mode shows the count and "Klar" (HM-32) in place of the
///   back arrow, never an X.
/// - A chosen card is surface.selected with a real border, never a tint
///   (tokens.json:116-119, opacityLadder :40-53).
/// - The empty library has exactly one saffron action
/// - The recipe card follows its own focus node for the ring.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/recipe_list_viewmodel.dart';
import 'package:butlery/widgets/common/state/hem_empty_state.dart';
import 'package:butlery/views/mina_recept/recipe_card_widget.dart';
import '../../../infrastructure/helpers/mina_recept_selection_bar.dart';
import 'package:butlery/widgets/common/butlery_control_focus.dart';
import 'package:butlery/widgets/common/hoverable_card.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/recipe/recipe_card.dart';

import '../../../infrastructure/builders/recipe_builder.dart';
import '../../../test_support/base_unit_test.dart';

class _MockRecipeListViewModel extends Mock implements RecipeListViewModel {}

Widget _app(Widget child, {ThemeData? theme}) => MaterialApp(
  theme: theme ?? AppTheme.lightTheme,
  locale: const Locale('sv'),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: child,
);

/// Filled buttons on screen whose resting fill is the saffron action colour.
int _heroCount(WidgetTester tester, Brightness b) => tester
    .widgetList<FilledButton>(find.byWidgetPredicate((w) => w is FilledButton))
    .where(
      (button) =>
          button.style?.backgroundColor?.resolve(const {}) ==
          AppModeColors.actionPrimary(b),
    )
    .length;

void main() {
  late _MockRecipeListViewModel viewModel;

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
  });

  Recipe recipe() =>
      (RecipeBuilder()
            ..id = 'r1'
            ..title = 'Pannbiffar med lök'
            ..imageUrls = [])
          .build();

  setUp(() {
    viewModel = _MockRecipeListViewModel();
    when(() => viewModel.selectedIds).thenReturn(const {'r1'});
    when(() => viewModel.selectedCount).thenReturn(1);
    when(() => viewModel.isSelectionMode).thenReturn(true);
    when(() => viewModel.isGridView).thenReturn(false);
    when(() => viewModel.pantryOnly).thenReturn(false);
    when(() => viewModel.pantryMatches).thenReturn(const {});
    when(() => viewModel.pooledStats).thenReturn(const {});
    // P5-U31: the kebab's "Markera alla" is a toggle that counts the list.
    when(() => viewModel.allSelected).thenReturn(false);
    final stubbed = [recipe(), recipe(), recipe()];
    when(() => viewModel.recipes).thenReturn(stubbed);
    when(() => viewModel.matchingCount).thenReturn(stubbed.length);
    when(() => viewModel.libraryTotal).thenReturn(stubbed.length);
  });

  group('selection bar', () {
    Future<void> pumpBar(WidgetTester tester) async {
      await tester.pumpWidget(
        _app(
          Builder(
            builder: (context) => Scaffold(
              appBar: buildMinaReceptSelectionAppBar(
                context,
                viewModel,
                secondaryLine: '12 recept',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('shows the count and Klar, no X, no back', (
      tester,
    ) async {
      await pumpBar(tester);

      expect(find.widgetWithText(TextButton, 'Klar'), findsOneWidget);
      expect(find.byIcon(ButleryIcons.x), findsNothing);
      expect(find.byType(BackButton), findsNothing);
      expect(find.byIcon(ButleryIcons.arrowLeft), findsNothing);
    });

    testWidgets('Klar leaves the selection', (tester) async {
      when(() => viewModel.clearSelection()).thenReturn(null);
      await pumpBar(tester);

      await tester.tap(find.widgetWithText(TextButton, 'Klar'));
      verify(() => viewModel.clearSelection()).called(1);
    });

    Future<void> pumpBox(WidgetTester tester) async {
      await tester.pumpWidget(
        _app(buildMinaReceptSelectionBoxScaffold(viewModel)),
      );
      await tester.pumpAndSettle();
    }

    for (final width in [320.0, 390.0]) {
      testWidgets('fits a $width dp phone without overflow', (tester) async {
        tester.view.physicalSize = Size(width, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await pumpBar(tester);

        expect(tester.takeException(), isNull);
        expect(find.text('1 vald'), findsOneWidget);
        // The header row carries no actions at any width; they live in the
        // box at the bottom.
        expect(
          find.byKey(const ValueKey('mina-recept-bulk-share')),
          findsNothing,
        );

        await pumpBox(tester);
        expect(tester.takeException(), isNull);
        expect(
          find.byKey(const ValueKey('mina-recept-bulk-share')),
          findsOneWidget,
        );
        expect(find.text('Dela'), findsOneWidget);
      });
    }

    for (final (mode, theme) in [
      ('light', AppTheme.lightTheme),
      ('dark', AppTheme.darkTheme),
    ]) {
      testWidgets('Klar is text.primary on the bar ($mode)', (tester) async {
        await tester.pumpWidget(
          _app(
            Builder(
              builder: (context) => Scaffold(
                appBar: buildMinaReceptSelectionAppBar(context, viewModel),
              ),
            ),
            theme: theme,
          ),
        );
        await tester.pumpAndSettle();
        final text = tester.widget<DefaultTextStyle>(
          find
              .ancestor(
                of: find.text('Klar'),
                matching: find.byType(DefaultTextStyle),
              )
              .first,
        );
        expect(text.style.color, theme.colorScheme.onSurface);
      });
    }

    testWidgets('the bar has no actions; the box holds them, delete last', (
      tester,
    ) async {
      await pumpBar(tester);
      final actions = find.descendant(
        of: find.byKey(const ValueKey('butleryTopBar.actions')),
        matching: find.byType(Tooltip),
      );
      expect(actions, findsNothing);
      expect(
        find.byKey(const ValueKey('mina-recept-bulk-more')),
        findsNothing,
      );

      await pumpBox(tester);
      for (final key in [
        'mina-recept-bulk-add-to-menu',
        'mina-recept-bulk-tag',
        'mina-recept-bulk-share',
        'mina-recept-bulk-export',
        'mina-recept-bulk-select-all',
        'mina-recept-bulk-delete',
      ]) {
        expect(find.byKey(ValueKey(key)), findsOneWidget, reason: key);
      }
      // "Markera alla 3", a toggle (P5-U31).
      expect(find.text('Markera alla 3'), findsOneWidget);
      expect(find.text('Radera 1 recept'), findsOneWidget);
      expect(
        tester
            .getTopLeft(find.byKey(const ValueKey('mina-recept-bulk-delete')))
            .dy,
        greaterThan(
          tester
              .getTopLeft(find.byKey(const ValueKey('mina-recept-bulk-export')))
              .dy,
        ),
        reason: 'delete is last',
      );
    });
  });

  group('chosen card', () {
    for (final (mode, theme) in [
      ('light', AppTheme.lightTheme),
      ('dark', AppTheme.darkTheme),
    ]) {
      testWidgets('is surface.selected with a text.primary border ($mode)', (
        tester,
      ) async {
        await tester.pumpWidget(
          _app(
            Scaffold(
              body: SizedBox(
                width: 360,
                child: MinaReceptRecipeCard(
                  viewModel: viewModel,
                  recipe: recipe(),
                  onDelete: (_) {},
                ),
              ),
            ),
            theme: theme,
          ),
        );
        await tester.pumpAndSettle();

        final cs = theme.colorScheme;
        final card = tester.widget<HoverableCard>(find.byType(HoverableCard));
        final deco = card.restDecoration as BoxDecoration;
        // surface.selected,
        // fully opaque.
        expect(deco.color, cs.surfaceContainerHighest);
        expect(deco.color!.a, 1.0);
        final border = deco.border! as Border;
        expect(border.top.color, cs.onSurface);
        expect(border.top.width, 1.5);
        // No tinted layer over the card.
        expect(
          find.descendant(
            of: find.byType(Stack),
            matching: find.byWidgetPredicate(
              (w) =>
                  w is Container &&
                  w.color != null &&
                  w.color!.a > 0 &&
                  w.color!.a < 1,
            ),
          ),
          findsNothing,
        );
        expect(
          tester.widget<RecipeCard>(find.byType(RecipeCard)).isSelected,
          isTrue,
        );
      });
    }

    testWidgets('the card rings its own focus, not its buttons\'', (
      tester,
    ) async {
      when(() => viewModel.isSelectionMode).thenReturn(false);
      await tester.pumpWidget(
        _app(
          Scaffold(
            body: SizedBox(
              width: 360,
              child: MinaReceptRecipeCard(
                viewModel: viewModel,
                recipe: recipe(),
                onDelete: (_) {},
              ),
            ),
          ),
        ),
      );
      expect(
        find.descendant(
          of: find.byType(InkWell),
          matching: find.byType(ButleryAncestorFocusRing),
        ),
        findsWidgets,
      );
    });
  });

  group('empty library', () {
    for (final (mode, theme) in [
      ('light', AppTheme.lightTheme),
      ('dark', AppTheme.darkTheme),
    ]) {
      testWidgets('has exactly one saffron action ($mode)', (tester) async {
        // HEM-HERO: the empty library is Hem's empty state
        await tester.pumpWidget(
          _app(const Scaffold(body: HemEmptyState()), theme: theme),
        );
        await tester.pumpAndSettle();

        expect(
          find.text('Butlery blir användbar med ett recept'),
          findsOneWidget,
        );
        expect(_heroCount(tester, theme.brightness), 1);
        expect(find.byKey(HemEmptyState.addRecipeKey), findsOneWidget);
      });
    }

    // FO-26: the archive is one tap from an empty Hem.
    testWidgets('the Butlery archive row opens the archive import', (
      tester,
    ) async {
      final pushed = <String?>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          locale: const Locale('sv'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(body: HemEmptyState()),
          onGenerateRoute: (settings) {
            pushed.add(settings.name);
            return MaterialPageRoute<void>(
              builder: (_) => const SizedBox.shrink(),
              settings: settings,
            );
          },
        ),
      );
      await tester.pumpAndSettle();

      final row = find.text(AppLocalizationsSv().addSheetButlerysRecipes);
      await tester.ensureVisible(row);
      await tester.tap(row);
      await tester.pumpAndSettle();

      expect(pushed, [Routes.importFromArchive]);
    });
  });
}
