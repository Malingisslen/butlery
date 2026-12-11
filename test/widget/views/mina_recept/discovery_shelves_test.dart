// Hem's discovery shelf is ONE shelf with tabs. These tests pin which tabs
// exist, in what order, what each shows, and that the whole thing survives
// 320 dp at 200% text with all three tabs.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/seasonal/seasonal_month.dart';
import 'package:butlery/services/seasonal/seasonal_hero_service.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/recipe/recipe_query_viewmodel.dart';
import 'package:butlery/views/mina_recept/discovery_shelves_widget.dart';
import 'package:butlery/widgets/common/illustrations/vegetable_illustration.dart';
import 'package:butlery/widgets/home/seasonal_hero_header.dart';
import 'package:butlery/widgets/recipe/recipe_shelf.dart';

import '../../../infrastructure/builders/recipe_builder.dart';

class _MockQuery extends Mock implements RecipeQueryViewModel {}

const _april = SeasonalMonth(
  monthIndex: 4,
  monthKey: 'april',
  ingredients: ['sparris'],
  vegetableType: VegetableType.asparagus,
);

Recipe _recipe(String title, {List<String> ingredients = const ['1 lök']}) =>
    (RecipeBuilder()
          ..title = title
          ..ingredients = ingredients)
        .build();

void main() {
  final dormant = [_recipe('Kålpudding'), _recipe('Fiskgratäng')];
  final forgotten = [_recipe('Köttbullar')];
  final asparagus = [
    _recipe('Sparrissoppa', ingredients: ['500 g sparris']),
    _recipe('Sparrisrisotto', ingredients: ['Sparris']),
  ];

  Widget harness({
    List<Recipe> dormantRecipes = const [],
    List<Recipe> forgottenRecipes = const [],
    List<Recipe> personal = const [],
    SeasonalMonth? month,
    double textScale = 1,
  }) {
    final query = _MockQuery();
    when(query.getDormantRecipes).thenReturn(dormantRecipes);
    when(query.getForgottenFavorites).thenReturn(forgottenRecipes);
    when(() => query.personalRecipes).thenReturn(personal);
    final service = SeasonalHeroService()
      ..debugInjectMonths(const <int, SeasonalMonth>{});
    return MaterialApp(
      locale: const Locale('sv'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      theme: AppTheme.lightTheme,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: Scaffold(
        body: SingleChildScrollView(
          child: MinaReceptDiscoveryShelves(
            queryVm: query,
            seasonalMonthFuture: Future.value(month),
            seasonalHeroService: service,
          ),
        ),
      ),
    );
  }

  Finder tab(String label) => find.descendant(
    of: find.byKey(MinaReceptDiscoveryShelves.tabsKey),
    matching: find.text(label),
  );

  // Tab labels in on-screen order, read from the tab strip itself.
  // The tab value type is private to the widget, hence dynamic.
  List<String> tabLabels(WidgetTester tester) {
    final dynamic tabs = tester.widget(
      find.byKey(MinaReceptDiscoveryShelves.tabsKey),
    );
    return [
      for (final Object? v in tabs.values as Iterable<Object?>)
        (tabs.labelOf as dynamic)(v) as String,
    ];
  }

  const dormantLabel = 'Prova något du sparat';
  const forgottenLabel = 'Glömda favoriter';
  const seasonalLabel = 'I säsong';

  testWidgets('only dormant recipes gives one tab and no forgotten tab', (
    tester,
  ) async {
    await tester.pumpWidget(harness(dormantRecipes: dormant));
    await tester.pumpAndSettle();

    expect(tabLabels(tester), [dormantLabel]);
    expect(tab(forgottenLabel), findsNothing);
    expect(find.text('Kålpudding'), findsOneWidget);
  });

  testWidgets('several non-empty tabs come in order dormant, forgotten, '
      'seasonal', (tester) async {
    await tester.pumpWidget(
      harness(
        dormantRecipes: dormant,
        forgottenRecipes: forgotten,
        personal: asparagus,
        month: _april,
      ),
    );
    await tester.pumpAndSettle();

    expect(tabLabels(tester), [dormantLabel, forgottenLabel, seasonalLabel]);
  });

  testWidgets('tapping a tab swaps the cards shown', (tester) async {
    await tester.pumpWidget(
      harness(
        dormantRecipes: dormant,
        forgottenRecipes: forgotten,
        personal: asparagus,
        month: _april,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Kålpudding'), findsOneWidget);
    expect(find.text('Köttbullar'), findsNothing);
    expect(find.byType(SeasonalHeroHeader), findsNothing);

    await tester.tap(tab(forgottenLabel));
    await tester.pumpAndSettle();
    expect(find.text('Köttbullar'), findsOneWidget);
    expect(find.text('Kålpudding'), findsNothing);

    await tester.tap(tab(seasonalLabel));
    await tester.pumpAndSettle();
    expect(find.text('Sparrissoppa'), findsOneWidget);
    expect(find.text('Köttbullar'), findsNothing);
    expect(find.byType(SeasonalHeroHeader), findsOneWidget);

    await tester.tap(tab(dormantLabel));
    await tester.pumpAndSettle();
    expect(find.text('Kålpudding'), findsOneWidget);
    expect(find.byType(SeasonalHeroHeader), findsNothing);
  });

  testWidgets('an empty tab is left out and the first present one is '
      'selected', (tester) async {
    await tester.pumpWidget(harness(forgottenRecipes: forgotten));
    await tester.pumpAndSettle();

    expect(tabLabels(tester), [forgottenLabel]);
    expect(tab(dormantLabel), findsNothing);
    expect(find.text('Köttbullar'), findsOneWidget);
  });

  testWidgets('nothing to show draws no tabs and no shelf', (tester) async {
    await tester.pumpWidget(harness(month: _april));
    await tester.pumpAndSettle();

    expect(find.byKey(MinaReceptDiscoveryShelves.tabsKey), findsNothing);
    expect(find.byType(RecipeShelf), findsNothing);
    expect(
      tester.getSize(find.byType(MinaReceptDiscoveryShelves)).height,
      0,
    );
  });

  testWidgets('the seasonal tab needs two matching recipes', (tester) async {
    await tester.pumpWidget(
      harness(
        dormantRecipes: dormant,
        personal: [asparagus.first, _recipe('Pannkakor')],
        month: _april,
      ),
    );
    await tester.pumpAndSettle();
    expect(tabLabels(tester), [dormantLabel]);
    expect(tab(seasonalLabel), findsNothing);

    await tester.pumpWidget(
      harness(dormantRecipes: dormant, personal: asparagus, month: _april),
    );
    await tester.pumpAndSettle();
    expect(tabLabels(tester), [dormantLabel, seasonalLabel]);
  });

  testWidgets('without a curated month there is no seasonal tab', (
    tester,
  ) async {
    await tester.pumpWidget(
      harness(dormantRecipes: dormant, personal: asparagus),
    );
    await tester.pumpAndSettle();

    expect(tabLabels(tester), [dormantLabel]);
  });

  testWidgets('three tabs at 320 dp and 200% text do not overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      harness(
        dormantRecipes: dormant,
        forgottenRecipes: forgotten,
        personal: asparagus,
        month: _april,
        textScale: 2,
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(tabLabels(tester), hasLength(3));

    // The strip scrolls sideways at this size, so bring each tab on screen
    // first; a tap that misses would leave the dormant cards showing.
    await tester.ensureVisible(tab(forgottenLabel));
    await tester.tap(tab(forgottenLabel));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text(forgotten.first.title), findsWidgets);

    await tester.ensureVisible(tab(seasonalLabel));
    await tester.tap(tab(seasonalLabel));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(SeasonalHeroHeader), findsOneWidget);
  });
}
