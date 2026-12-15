import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/viewmodels/shopping/shopping_dietary_hints_controller.dart';
import 'package:butlery/services/family/household_links.dart';
import 'package:butlery/viewmodels/shopping/household_shopping_choices.dart';
import 'package:butlery/widgets/common/layout/main_tab_shown.dart';
import 'package:butlery/widgets/shopping/shopping_dietary_hints_scope.dart';

void main() {
  // The shell keeps the Inköp tab built, so opening the tab again is not a
  // new mount: the household's shares are read again when the tab returns.
  testWidgets('a tab that comes back reads the household choices again, '
      'and one that stays does not', (tester) async {
    SharedPreferences.setMockInitialValues({});
    var loads = 0;
    final controller = ShoppingDietaryHintsController(
      loadChoices: () async {
        loads++;
        return const HouseholdChoices();
      },
      lookup: (names) async => [for (final _ in names) null],
      currentUserId: () => 'me',
    );
    addTearDown(controller.dispose);
    final source = ValueNotifier<int>(0);
    addTearDown(source.dispose);
    final tab = ValueNotifier<int>(0);
    addTearDown(tab.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: ValueListenableBuilder<int>(
          valueListenable: tab,
          builder: (context, index, _) => IndexedStack(
            index: index,
            children: [
              MainTabShown(
                shown: index == 0,
                child: ShoppingDietaryHintsScope(
                  source: source,
                  rows: () => const <UnifiedShoppingItem>[],
                  controller: controller,
                  child: const SizedBox(),
                ),
              ),
              const SizedBox(),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final afterMount = loads;
    expect(afterMount, 1);

    tab.value = 1;
    await tester.pumpAndSettle();
    expect(loads, afterMount, reason: 'leaving the tab reads nothing');

    tab.value = 0;
    await tester.pumpAndSettle();
    expect(loads, afterMount + 1, reason: 'coming back reads again');
  });

  test('refresh drops a cached answer that named a member, so the next read '
      'does not serve it', () async {
    HouseholdShoppingChoices.forget();
    addTearDown(HouseholdShoppingChoices.forget);
    HouseholdShoppingChoices.seedCache(
      'me',
      const HouseholdChoices(
        namesByKey: {
          'laktos': {'Anna'},
        },
      ),
    );
    HouseholdChoices? last;
    final choices = HouseholdShoppingChoices(
      links: HouseholdLinks(
        featureFlags: () => null,
        households: () => null,
        dinerProfiles: () => null,
        roster: () => null,
        householdService: () => null,
        allergenShares: () => null,
        currentUserId: () => 'me',
      ),
      ownProfile: () => null,
      includeDinerProfiles: false,
    );
    final controller = ShoppingDietaryHintsController(
      loadChoices: () async => last = await choices.load(),
      lookup: (names) async => [for (final _ in names) null],
      currentUserId: () => 'me',
    );
    addTearDown(controller.dispose);

    await controller.update(const []);
    expect(
      last?.namesByKey,
      {
        'laktos': {'Anna'},
      },
      reason: 'premise: the seeded answer is served from the cache',
    );

    await controller.refresh(const []);

    expect(last?.namesByKey, isEmpty);
  });
}
