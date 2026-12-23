/// Intent: the Filter chip tells the user how many panel filters are active,
/// and the chips row can carry a leading widget before "Alla" (Sortera follows Filter there).
library;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/services/search_service.dart';
import 'package:butlery/viewmodels/recipe_list_viewmodel.dart';
import 'package:butlery/views/mina_recept/filter_chip_helpers.dart';
import 'package:butlery/widgets/common/search_filter/quick_filter_chips.dart';

class _VM extends Mock implements RecipeListViewModel {}

Widget _host(Widget child) => MaterialApp(
  locale: const Locale('sv'),
  supportedLocales: AppLocalizations.supportedLocales,
  localizationsDelegates: const [
    AppLocalizations.delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
  ],
  home: Scaffold(body: Center(child: child)),
);

_VM _vm({
  Set<String> time = const {},
  Set<String> meal = const {},
  Set<String> rating = const {},
  Set<String> allergen = const {},
  Set<String> dietary = const {},
  Set<String> tags = const {},
  Set<String> excluded = const {},
}) {
  final vm = _VM();
  when(() => vm.activeTimeFilters).thenReturn(time);
  when(() => vm.activeMealTypeFilters).thenReturn(meal);
  when(() => vm.activeRatingFilters).thenReturn(rating);
  when(() => vm.activeAllergenFilters).thenReturn(allergen);
  when(() => vm.activeDietaryFilters).thenReturn(dietary);
  when(() => vm.activePersonalTagFilters).thenReturn(tags);
  when(() => vm.excludedPersonalTagFilters).thenReturn(excluded);
  return vm;
}

void main() {
  group('minaReceptPanelFilterCount', () {
    test('is 0 with nothing active', () {
      expect(minaReceptPanelFilterCount(_vm()), 0);
    });

    test('adds up one filter from each of the seven panel lists', () {
      final vm = _vm(
        time: {'a'},
        meal: {'b'},
        rating: {'c'},
        allergen: {'d'},
        dietary: {'e'},
        tags: {'f'},
        excluded: {'g'},
      );
      expect(minaReceptPanelFilterCount(vm), 7);
    });
  });

  group('MinaReceptFilterChip', () {
    testWidgets('reads "Filter" at 0 and "Filter 3" at 3', (tester) async {
      await tester.pumpWidget(
        _host(MinaReceptFilterChip(count: 0, onTap: () {})),
      );
      expect(find.text('Filter'), findsOneWidget);
      await tester.pumpWidget(
        _host(MinaReceptFilterChip(count: 3, onTap: () {})),
      );
      expect(find.text('Filter 3'), findsOneWidget);
    });

    testWidgets('is a labelled button and fires onTap', (tester) async {
      final handle = tester.ensureSemantics();
      var taps = 0;
      await tester.pumpWidget(
        _host(MinaReceptFilterChip(count: 2, onTap: () => taps++)),
      );
      final data = tester
          .getSemantics(find.byType(MinaReceptFilterChip))
          .getSemanticsData();
      expect(data.label, 'Filter 2');
      await tester.tap(find.byType(MinaReceptFilterChip));
      expect(taps, 1);
      handle.dispose();
    });
  });

  testWidgets('QuickFilterChips puts the leading widget before "Alla"', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        QuickFilterChips(
          options: const [QuickFilterOption(id: 'x', label: 'Favoriter')],
          selectedIds: const {},
          onFilterToggle: (_) {},
          allOptionLabel: 'Alla',
          leading: const SizedBox(key: Key('lead'), width: 40, height: 20),
        ),
      ),
    );
    final lead = tester.getTopLeft(find.byKey(const Key('lead'))).dx;
    final alla = tester.getTopLeft(find.text('Alla')).dx;
    expect(lead, lessThan(alla));
  });

  group('MinaReceptSortChip (HM-23)', () {
    testWidgets('shows the chosen sorting, and says it to a screen reader', (
      tester,
    ) async {
      final vm = _VM();
      when(() => vm.sortCriteria).thenReturn(SortCriteria.lastCooked);
      when(() => vm.sortAscending).thenReturn(false);

      await tester.pumpWidget(_host(MinaReceptSortChip(viewModel: vm)));

      expect(find.text('Senast lagad'), findsOneWidget);
      expect(find.text('Sortera'), findsNothing);
      expect(
        find.bySemanticsLabel(RegExp(r'^Sortera: Senast lagad')),
        findsOneWidget,
      );
    });
  });
}
