/// Where the week shows a swapped dish (BUT-2488): a mark and its legend in the
/// calendar, a line in the list, and nothing on the shared picture.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/menu/calendar/calendar_markers.dart';
import 'package:butlery/widgets/menu/week_list/week_meal_row_meta.dart';
import 'package:butlery/widgets/menu/week_share_image.dart';

import 'adapt_harness.dart';

class _MockVm extends Mock implements WeeklyMenuPlanViewModel {}

final _monday = DateTime(2026, 12, 7);

WeeklyMenuPlanEntry _entry(List<EntryVariant> variants) => WeeklyMenuPlanEntry(
  id: 'e1',
  day: DayOfWeek.mon,
  slot: MealSlot.middag,
  recipeId: 'r-gryta',
  recipeTitle: 'Lasagne',
  variants: variants,
);

WeeklyMenuPlan _plan(WeeklyMenuPlanEntry entry) => WeeklyMenuPlan(
  id: 'w',
  userId: 'u1',
  weekStartDate: _monday,
  entries: [entry],
  createdAt: _monday,
  updatedAt: _monday,
);

void main() {
  late _MockVm vm;
  final both = [swapOn(0, '2 dl havregrädde'), swapOn(1, '2 msk rismjöl')];

  setUp(() {
    vm = _MockVm();
    when(() => vm.isAllergenUnsafe(any())).thenReturn(false);
    when(() => vm.isAllergenUnchecked(any())).thenReturn(false);
    when(() => vm.isRecentlyPlaced(any())).thenReturn(false);
    when(() => vm.resolveForNavigation(any())).thenReturn(dish());
  });

  Future<void> pumpRow(WidgetTester tester, WeeklyMenuPlanEntry entry) async {
    await tester.pumpWidget(
      adaptApp(
        Builder(
          builder: (context) =>
              weekMealRowMeta(
                context,
                vm: vm,
                plan: _plan(entry),
                entry: entry,
                roster: const [],
              ) ??
              const SizedBox.shrink(),
        ),
      ),
    );
  }

  testWidgets('the list names the first swap and counts the rest', (
    tester,
  ) async {
    await pumpRow(tester, _entry(both));

    expect(
      find.text('Havregrädde i stället för vispgrädde · +1'),
      findsOneWidget,
    );
  });

  testWidgets('an allergen warning stands alone', (tester) async {
    when(() => vm.isAllergenUnsafe(any())).thenReturn(true);
    await pumpRow(tester, _entry(both));

    expect(find.textContaining('i stället för'), findsNothing);
  });

  testWidgets('the legend says one line for one mark', (tester) async {
    await tester.pumpWidget(
      adaptApp(
        const CalendarLegend(
          showNew: false,
          showAllergen: false,
          showPresence: false,
          showDishSwap: true,
        ),
      ),
    );
    expect(find.text('bytt i rätten'), findsOneWidget);

    await tester.pumpWidget(
      adaptApp(
        const CalendarLegend(
          showNew: false,
          showAllergen: false,
          showPresence: false,
          showDishSwap: true,
          showSwapped: true,
        ),
      ),
    );
    expect(find.text('bytt rätt eller bytt i rätten'), findsOneWidget);
    expect(find.text('bytt rätt'), findsNothing);
  });

  testWidgets('the shared picture of a swapped week holds no swap', (
    tester,
  ) async {
    tester.view.physicalSize = kWeekShareImageSize;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final data = WeekShareImageData.fromPlan(
      _plan(_entry(both)),
      _monday,
      entryTitle: (e) => e.recipeTitle,
      boxTitle: (_, _) => null,
    );

    await tester.pumpWidget(adaptApp(WeekShareImage(data)));

    expect(find.text('Lasagne'), findsOneWidget);
    expect(find.textContaining('havregrädde'), findsNothing);
    expect(find.textContaining('i stället för'), findsNothing);
  });
}
