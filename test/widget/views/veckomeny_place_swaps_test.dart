/// BUT-2488: placing a suggested week hands its swaps to the calendar, which
/// saves them with their dishes. Without them a dish would be placed as
/// written after the suggestion showed it with a swap.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';

import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/models/menu/week_admission.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/viewmodels/menu/menu_generator/dish_wish_placement.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/viewmodels/menu_viewmodel.dart';
import 'package:butlery/views/veckomeny_view/veckomeny_placement_flow.dart';
import 'package:butlery/views/veckomeny_view/veckomeny_rewind_flow.dart';
import 'package:butlery/widgets/menu/veckomeny_selection_widgets.dart';

import '../../infrastructure/builders/recipe_builder.dart';
import '../../infrastructure/helpers/widget_test_app.dart';

class _MockPlanVm extends Mock implements WeeklyMenuPlanViewModel {}

class _MockMenuVm extends Mock implements MenuViewModel {}

class _Host extends StatefulWidget {
  const _Host();

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host>
    with VeckomenyRewindFlow<_Host>, VeckomenyPlacementFlow<_Host> {
  @override
  TextEditingController get promptController => TextEditingController();
  @override
  FocusNode get promptFocusNode => FocusNode();
  @override
  Future<void> setViewMode(VeckomenyViewMode mode) async {}
  @override
  void markRevealing() {}
  @override
  void markSuggestionPlaced(bool placed) {}
  @override
  Future<void> rememberReading(String text, {required bool isWish}) async {}
  @override
  bool get fillPantryFocus => false;
  @override
  Set<DayOfWeek> get usualDinnerDays => const {};
  @override
  Set<DayOfWeek> lunchboxDaysFor(ParsedMenuRequest? parsed) => const {};
  @override
  Future<void> afterMenuGenerated({
    required String text,
    required bool pantryFocus,
  }) async {}

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: () => applyGeneratedToCalendar(skipConfirm: true),
    child: const Text('placera'),
  );
}

void main() {
  const swaps = {
    'cream': SuggestedSwap(variants: [], freeOf: {'mjölk'}),
  };
  final menu = {
    'Middag': [RecipeBuilder().withId('cream').withTitle('cream').build()],
  };

  testWidgets('the suggestion\'s swaps go with its dishes into the week', (
    tester,
  ) async {
    final menuVm = _MockMenuVm();
    when(() => menuVm.hasMenu).thenReturn(true);
    when(() => menuVm.menu).thenReturn(menu);
    when(() => menuVm.dishSwaps).thenReturn(swaps);
    when(() => menuVm.lastDishWishes).thenReturn(DishWishPlacementResult.none);
    when(menuVm.parsedRequestForLastPrompt).thenAnswer((_) async => null);
    final planVm = _MockPlanVm();
    when(() => planVm.currentWeekStart).thenReturn(DateTime(2026, 12, 7));
    when(() => planVm.loadWeek(any())).thenAnswer((_) async {});
    when(
      () => planVm.applyGeneratedMenu(
        any(),
        replaceExisting: any(named: 'replaceExisting'),
        lunchboxDays: any(named: 'lunchboxDays'),
        dishSwaps: any(named: 'dishSwaps'),
        dishWishes: any(named: 'dishWishes'),
      ),
    ).thenAnswer((_) async => 1);

    await tester.pumpWidget(
      createLocalizedTestApp(
        child: MultiProvider(
          providers: [
            ChangeNotifierProvider<MenuViewModel>.value(value: menuVm),
            ChangeNotifierProvider<WeeklyMenuPlanViewModel>.value(
              value: planVm,
            ),
          ],
          child: const _Host(),
        ),
      ),
    );
    await tester.tap(find.text('placera'));
    await tester.pumpAndSettle();

    final handed = verify(
      () => planVm.applyGeneratedMenu(
        menu,
        replaceExisting: any(named: 'replaceExisting'),
        lunchboxDays: any(named: 'lunchboxDays'),
        dishSwaps: captureAny(named: 'dishSwaps'),
        dishWishes: any(named: 'dishWishes'),
      ),
    ).captured.single;
    expect(handed, swaps);
  });
}
