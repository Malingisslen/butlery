// HM-25/HM-32: Hem's recipe heading, "Dina recept · N" with the chosen
// sorting under it and "Välj" to the right; in selection mode "Klar" takes
// Välj's place.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/search_service.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/recipe_list_viewmodel.dart';
import 'package:butlery/views/mina_recept/library_header_row.dart';
import 'package:butlery/widgets/common/butlery_top_bar.dart';

import '../../../infrastructure/builders/recipe_builder.dart';
import '../../../test_support/base_unit_test.dart';

class _MockRecipeListViewModel extends Mock implements RecipeListViewModel {}

Recipe _recipe(String id) =>
    (RecipeBuilder()
          ..id = id
          ..title = 'Recept $id'
          ..imageUrls = [])
        .build();

void main() {
  late _MockRecipeListViewModel viewModel;

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
  });

  setUp(() {
    viewModel = _MockRecipeListViewModel();
    final stubbed = [_recipe('r1'), _recipe('r2'), _recipe('r3')];
    when(() => viewModel.recipes).thenReturn(stubbed);
    when(() => viewModel.matchingCount).thenReturn(stubbed.length);
    when(() => viewModel.libraryTotal).thenReturn(stubbed.length);
    when(() => viewModel.isSelectionMode).thenReturn(false);
    when(() => viewModel.sortCriteria).thenReturn(SortCriteria.title);
    when(() => viewModel.sortAscending).thenReturn(true);
  });

  Future<void> pump(
    WidgetTester tester, {
    ThemeData? theme,
    double width = 412,
  }) async {
    tester.view.physicalSize = Size(width, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: theme ?? AppTheme.lightTheme,
        locale: const Locale('sv'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Column(
            children: [MinaReceptLibraryHeader(viewModel: viewModel)],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder row() => find.byKey(MinaReceptLibraryHeader.rowKey);

  testWidgets('the heading counts the whole library, not the loaded page', (
    tester,
  ) async {
    when(() => viewModel.libraryTotal).thenReturn(120);
    await pump(tester);

    expect(find.text('Dina recept · 120'), findsOneWidget);
  });

  testWidgets('the line under the heading names the chosen sorting', (
    tester,
  ) async {
    when(() => viewModel.sortCriteria).thenReturn(SortCriteria.lastCooked);
    await pump(tester);

    expect(find.text('Sorterat på senast lagad'), findsOneWidget);
  });

  testWidgets('a shuffled library says so instead of naming a sorting', (
    tester,
  ) async {
    when(() => viewModel.sortCriteria).thenReturn(SortCriteria.random);
    await pump(tester);

    expect(find.text('Slumpad ordning'), findsOneWidget);
    expect(find.textContaining('Sorterat på'), findsNothing);
  });

  for (final (mode, theme) in [
    ('light', AppTheme.lightTheme),
    ('dark', AppTheme.darkTheme),
  ]) {
    testWidgets('a text.primary heading, read as a header, with Välj to the '
        'right ($mode)', (tester) async {
      await pump(tester, theme: theme);

      final heading = tester.widget<Text>(
        find.byKey(MinaReceptLibraryHeader.headingKey),
      );
      expect(heading.data, 'Dina recept · 3');
      expect(heading.style?.color, theme.colorScheme.onSurface);
      final semantics = tester.ensureSemantics();
      await tester.pump();
      expect(
        tester.getSemantics(find.byKey(MinaReceptLibraryHeader.headingKey)),
        matchesSemantics(label: 'Dina recept · 3', isHeader: true),
      );
      semantics.dispose();

      final select = find.descendant(
        of: row(),
        matching: find.byType(ButlerySelectButton),
      );
      expect(select, findsOneWidget);
      expect(
        tester.getTopLeft(select).dx,
        greaterThan(
          tester.getTopRight(find.byKey(MinaReceptLibraryHeader.headingKey)).dx,
        ),
      );
      // Välj takes text.primary: no bar gives it a colour here.
      final selectText = find.descendant(
        of: select,
        matching: find.byType(Text),
      );
      expect(
        DefaultTextStyle.of(tester.element(selectText)).style.color,
        theme.colorScheme.onSurface,
      );
    });
  }

  testWidgets('no Välj under two recipes', (tester) async {
    final stubbed = [_recipe('r1')];
    when(() => viewModel.recipes).thenReturn(stubbed);
    when(() => viewModel.matchingCount).thenReturn(stubbed.length);
    when(() => viewModel.libraryTotal).thenReturn(stubbed.length);
    await pump(tester);
    expect(find.byType(ButlerySelectButton), findsNothing);
    expect(find.text('Dina recept · 1'), findsOneWidget);
  });

  testWidgets('Välj enters selection mode', (tester) async {
    when(() => viewModel.startSelection()).thenReturn(null);
    await pump(tester);
    await tester.tap(find.byType(ButlerySelectButton));
    verify(() => viewModel.startSelection()).called(1);
  });

  for (final width in [412.0, 320.0]) {
    testWidgets('selection mode: "Klar" replaces Välj, the heading stays and '
        'the row keeps its height (${width.toInt()} dp)', (tester) async {
      await pump(tester, width: width);
      final before = tester.getSize(row()).height;

      when(() => viewModel.isSelectionMode).thenReturn(true);
      when(() => viewModel.clearSelection()).thenReturn(null);
      await pump(tester, width: width);

      expect(tester.takeException(), isNull);
      expect(find.text('Dina recept · 3'), findsOneWidget);
      expect(find.byType(ButlerySelectButton), findsNothing);
      expect(tester.getSize(row()).height, before, reason: 'no height jump');

      await tester.tap(find.widgetWithText(TextButton, 'Klar'));
      verify(() => viewModel.clearSelection()).called(1);
    });
  }
}
