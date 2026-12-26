/// BUT-2540: Hem stays built while the user is elsewhere, so an evening of
/// leftovers is judged again each time Hem is back on screen. Run in the real
/// shell, since that is what tells a tab it is shown.
library;

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/keyboard/app_actions.dart'
    show mainTabSwitchRequest;
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/hem/hem_leftover_dinner.dart';
import 'package:butlery/viewmodels/hem/hem_viewmodel.dart';
import 'package:butlery/viewmodels/menu/meal_allergen_scope.dart';
import 'package:butlery/viewmodels/menu/weekly_allergen_marks.dart';
import 'package:butlery/views/hem/hem_section.dart';
import 'package:butlery/widgets/common/layout/layout_scaffolds.dart';
import 'package:butlery/widgets/home/hem_leftover_reread.dart';

import '../../../unit/viewmodels/menu/leftover_dinner_vm_harness.dart';
import '../../../views/design_states/state_harness.dart';
import '../../../views/design_states/state_hosts.dart'
    show registerHostFallbacks;
import '../../../views/design_states/state_runner.dart';
import '../../../views/golden_linux/golden_hosts.dart';

final _wednesday = DateTime(2026, 4, 8, 17);
final _tuesday = DateTime(2026, 4, 7, 17);

void main() {
  setUpAll(registerHostFallbacks);

  late UserAllergenPreferences allergies;
  late int weeksRead;
  late HemViewModel vm;

  setUp(() {
    mainTabSwitchRequest.value = LayoutScaffolds.homeTab;
    allergies = avoidsNothing;
    weeksRead = 0;
    final recipes = <String, Recipe>{
      'stew': dish('stew', 'Linsgryta', gluten: TriState.contains),
      'soup': soup,
    };
    vm = HemViewModel(
      readWeek: (_) async {
        weeksRead++;
        return WeeklyMenuPlanRead(plan: weekWithEvening(), readFailed: false);
      },
      recipeById: (id) => recipes[id],
      pantry: () async => const [],
      isOnline: () => true,
      leftoverDinner: HemLeftoverDinner(
        recipeById: (id) => recipes[id],
        householdSize: (_) => 2,
        allergenScope: (_) async => MealAllergenScope(household: allergies),
      ),
    );
  });

  tearDown(() => vm.dispose());

  /// Hem in the shell on [now], where the evening was judged safe.
  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await vm.load();
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('sv'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        theme: AppTheme.lightTheme,
        home: LayoutScaffolds.mainMenu(
          tabBuilder: (i) => i == LayoutScaffolds.homeTab
              ? HemLeftoverReread(hem: vm, child: const Text('hem'))
              : Text('tab $i'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(weeksRead, 1);
  }

  void at(
    DateTime now,
    String description,
    Future<void> Function(WidgetTester tester) body,
  ) => testWidgets(
    description,
    (tester) => withClock(Clock.fixed(now), () => body(tester)),
  );

  Future<void> tapTab(WidgetTester tester, String route) async {
    await tester.tap(find.byKey(ValueKey('test-nav-$route')));
    await tester.pumpAndSettle();
  }

  at(_wednesday, 'back from another tab, where the allergies were changed', (
    tester,
  ) async {
    await open(tester);
    expect(vm.hero!.leftoverVerdict, LunchboxVerdict.safe);

    await tapTab(tester, Routes.more);
    allergies = avoidsGluten;
    expect(weeksRead, 1);
    await tapTab(tester, Routes.home);

    expect(vm.hero!.leftoverVerdict, LunchboxVerdict.unsafe);
    expect(weeksRead, 2);
  });

  at(_wednesday, 'back from a page opened over Hem', (tester) async {
    await open(tester);
    final navigator = Navigator.of(tester.element(find.text('hem')));
    navigator.push(MaterialPageRoute<void>(builder: (_) => const Text('kost')));
    await tester.pumpAndSettle();
    allergies = avoidsGluten;

    navigator.pop();
    await tester.pumpAndSettle();

    expect(vm.hero!.leftoverVerdict, LunchboxVerdict.unsafe);
  });

  Future<void> leaveAndResume(WidgetTester tester) async {
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pumpAndSettle();
  }

  at(_wednesday, 'the app resumed on Hem', (tester) async {
    await open(tester);
    allergies = avoidsGluten;

    await leaveAndResume(tester);

    expect(vm.hero!.leftoverVerdict, LunchboxVerdict.unsafe);
  });

  at(_wednesday, 'the app resumed on another tab waits for Hem', (
    tester,
  ) async {
    await open(tester);
    await tapTab(tester, Routes.more);

    await leaveAndResume(tester);
    expect(weeksRead, 1);

    await tapTab(tester, Routes.home);
    expect(weeksRead, 2);
  });

  at(_tuesday, 'with any other dinner nothing is read again', (tester) async {
    await open(tester);

    await tapTab(tester, Routes.more);
    await tapTab(tester, Routes.home);
    await leaveAndResume(tester);

    expect(weeksRead, 1);
  });

  testWidgets('the real Hem is watched, with the week it shows', (
    tester,
  ) async {
    late StateRun run;
    await withClock(Clock.fixed(goldenNow), () async {
      run = await pumpState(
        tester,
        StateRow(
          view: 'mina_recept',
          state: 'DEFAULT',
          drawing: '-',
          evidence: '-',
          host: '-',
          hostFile: '-',
          hostNote: null,
          block288Category: '-',
          ownerNow: null,
        ),
        Brightness.light,
        size: const Size(400, 1600),
        host: minaReceptHost,
      );
    });

    final shown = tester.widget<HemSection>(find.byType(HemSection)).viewModel;
    final watched = tester.widget<HemLeftoverReread>(
      find.byType(HemLeftoverReread),
    );
    run.capture.restore();
    expect(watched.hem, same(shown));
    expect(
      find.descendant(
        of: find.byType(HemLeftoverReread),
        matching: find.byType(HemSection),
      ),
      findsOneWidget,
    );
    await finishState(tester, run);
  });
}
