/// Intent: the multi-select box carries the count and every bulk action,
/// and stays inside the screen at the largest text on the smallest phone.
library;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/feature_flags/recipe_invitations_gate.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/recipe_list_viewmodel.dart';
import 'package:butlery/views/mina_recept/selection_box.dart';

import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../test_support/invited_recipes.dart';

class _VM extends Mock implements RecipeListViewModel {}

_VM _vm({int selected = 3, bool all = false}) {
  final vm = _VM();
  when(() => vm.selectedCount).thenReturn(selected);
  when(() => vm.allSelected).thenReturn(all);
  when(() => vm.matchingCount).thenReturn(12);
  when(() => vm.selectAll()).thenReturn(null);
  when(() => vm.deselectAll()).thenReturn(null);
  return vm;
}

Future<void> _pump(
  WidgetTester tester,
  _VM vm, {
  Size size = const Size(360, 800),
  double textScale = 1.0,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.lightTheme,
      locale: const Locale('sv'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: Scaffold(
        body: const SizedBox.expand(),
        bottomNavigationBar: MinaReceptSelectionBox(viewModel: vm),
      ),
    ),
  );
}

void main() {
  testWidgets('shows the count, Markera alla N and Radera N recept', (
    tester,
  ) async {
    await _pump(tester, _vm());
    expect(find.text('3 valda'), findsOneWidget);
    expect(find.text('Markera alla 12'), findsOneWidget);
    expect(find.text('Radera 3 recept'), findsOneWidget);
    for (final k in [
      'mina-recept-bulk-add-to-menu',
      'mina-recept-bulk-tag',
      'mina-recept-bulk-share',
      'mina-recept-bulk-export',
      'mina-recept-bulk-delete',
    ]) {
      expect(find.byKey(ValueKey(k)), findsOneWidget, reason: k);
    }
  });

  testWidgets('the select-all button ticks, and unticks when all are ticked', (
    tester,
  ) async {
    final vm = _vm();
    await _pump(tester, vm);
    await tester.tap(find.byKey(const ValueKey('mina-recept-bulk-select-all')));
    verify(() => vm.selectAll()).called(1);

    final all = _vm(selected: 12, all: true);
    await _pump(tester, all);
    expect(find.text('Avmarkera alla'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('mina-recept-bulk-select-all')));
    verify(() => all.deselectAll()).called(1);
  });

  testWidgets('with nothing selected the actions are off', (tester) async {
    await _pump(tester, _vm(selected: 0));
    await tester.tap(
      find.byKey(const ValueKey('mina-recept-bulk-delete')),
      warnIfMissed: false,
    );
    await tester.pump();
    expect(find.byType(Dialog), findsNothing);
  });

  testWidgets('at 320 dp, 568 high and 200 % text the box stays inside the '
      'screen and its last button can be scrolled to', (tester) async {
    await _pump(
      tester,
      _vm(),
      size: const Size(320, 568),
      textScale: 2.0,
    );
    expect(tester.takeException(), isNull);
    final box = tester.getRect(find.byKey(MinaReceptSelectionBox.boxKey));
    expect(box.height, lessThanOrEqualTo(568 * 0.6 + 0.5));
    expect(box.bottom, lessThanOrEqualTo(568));
    await tester.ensureVisible(
      find.byKey(const ValueKey('mina-recept-bulk-delete')),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  // BUT-2660: an invited recipe can be left, never deleted.
  group('with recipe invitations on', () {
    setUpAll(() => production.ServiceLocator.initialize(DIContainer()));

    setUp(() {
      GetIt.instance.registerSingleton<RecipeInvitationsGate>(
        invitationsGate(() => true),
      );
    });

    tearDown(() => GetIt.instance.reset());

    _VM selecting(List<Recipe> recipes) {
      final vm = _vm(selected: recipes.length);
      when(() => vm.selectedRecipes).thenReturn(recipes);
      return vm;
    }

    testWidgets('Radera counts the own recipes and Lämna the invited ones', (
      tester,
    ) async {
      await _pump(
        tester,
        selecting([RecipeFactory.build(id: 'own'), invitedRecipe('r1')]),
      );

      expect(find.text('2 valda'), findsOneWidget);
      expect(find.text('Radera 1 recept'), findsOneWidget);
      expect(find.text('Lämna 1 recept'), findsOneWidget);
    });

    testWidgets('only invited ones selected: no Radera', (tester) async {
      await _pump(tester, selecting([invitedRecipe('r1')]));

      expect(
        find.byKey(const ValueKey('mina-recept-bulk-delete')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('mina-recept-bulk-leave')),
        findsOneWidget,
      );
    });
  });
}
