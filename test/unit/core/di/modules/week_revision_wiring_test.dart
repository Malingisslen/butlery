/// BUT-2546: each screen gets its own week view model from the container, and
/// one follows what another saves only if the registration hands it the
/// service's revisions.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/modules/ui_module.dart';
import 'package:butlery/services/menu/party_edits.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/shopping/menu_shopping_list_generator.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/shopping/two_week_pair_store.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';

import '../../../../infrastructure/di/test_service_locator.dart';
import '../../../../infrastructure/mocks/production_mocks.dart';
import '../../../../test_support/base_unit_test.dart';
import '../../../../test_support/party_fixtures.dart';
import '../../../../test_support/party_week_harness.dart';

class _Shopping extends Mock implements MenuShoppingListGenerator {}

class _Pairs extends Mock implements TwoWeekPairStore {}

void main() {
  setUpAll(() async {
    await BaseUnitTest.setupUnitWithProductionLocator();
  });

  tearDownAll(() async {
    await TestServiceLocator.reset();
    await BaseUnitTest.teardownUnit();
  });

  test('a week view model from UIModule follows another one\'s save', () async {
    final week = PartyWeek(
      partyWeek(entries: [partyDish('e-main', DayOfWeek.sat)]),
    );
    addTearDown(week.dispose);
    final container = GetIt.asNewInstance();
    addTearDown(container.reset);
    await UIModule().configure(container);
    void use<T extends Object>(T instance) {
      if (container.isRegistered<T>()) container.unregister<T>();
      container.registerSingleton<T>(instance);
    }

    use<WeeklyMenuPlanService>(week.service);
    use<UserService>(MockUserService());
    use<UnifiedRecipeService>(
      MockUnifiedRecipeService()..setRecipeState(isInitialized: true),
    );
    use<MenuShoppingListGenerator>(_Shopping());
    use<TwoWeekPairStore>(_Pairs());

    final menu = container<WeeklyMenuPlanViewModel>();
    addTearDown(menu.dispose);
    final hem = container<WeeklyMenuPlanViewModel>();
    addTearDown(hem.dispose);
    await menu.loadWeek(partyMonday);
    await hem.loadWeek(partyMonday);

    await hem.editParty(
      (p) => PartyEdits.make(p, day: DayOfWeek.sat, count: 8),
    );
    await pumpEventQueue();

    expect(menu.plan!.isPartyOn(DayOfWeek.sat), isTrue);
  });
}
