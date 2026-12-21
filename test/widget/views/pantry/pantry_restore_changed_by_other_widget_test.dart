/// BUT-2561 del 4: Återställ on a household pantry row that another member
/// changed last is a refusal that no retry can fix, shown apart from a plain
/// failure, and Ångra meeting the same refusal says so (H-42).
library;

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';

import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/models/pantry/pantry_previous_version.dart';
import 'package:butlery/repositories/interfaces/pantry_repository.dart';
import 'package:butlery/viewmodels/pantry/pantry_viewmodel.dart';
import 'package:butlery/views/pantry/add_pantry_item_sheet.dart';
import 'package:butlery/views/pantry/pantry_previous_version_row.dart';

import '../../../infrastructure/helpers/base_widget_test.dart';
import '../../../infrastructure/helpers/widget_test_app.dart';

class _MockPantryViewModel extends Mock implements PantryViewModel {}

void main() {
  final now = DateTime(2026, 10, 8, 12);

  final current = PantryItem(
    id: 'p1',
    ingredientName: 'Havremjölk',
    quantity: 1,
    unit: 'l',
    location: PantryLocation.fridge,
    addedAt: DateTime(2026, 1, 1),
    previous: PantryPreviousVersion(
      fields: const {'ingredientName': 'Mjölk'},
      at: now.subtract(const Duration(hours: 2)),
    ),
  );

  setUpAll(() async {
    await BaseWidgetTest.setupWidget();
    registerFallbackValue(current);
  });

  tearDown(() async {
    await BaseWidgetTest.teardownWidget();
  });

  late _MockPantryViewModel vm;

  setUp(() {
    vm = _MockPantryViewModel();
    when(() => vm.searchResults).thenReturn(const []);
    when(() => vm.isLoading).thenReturn(false);
    when(() => vm.hasError).thenReturn(false);
    when(() => vm.error).thenReturn(null);
  });

  Future<void> openSheet(WidgetTester tester) async {
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: ChangeNotifierProvider<PantryViewModel>.value(
          value: vm,
          child: Builder(
            builder: (context) => TextButton(
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                builder: (_) => ChangeNotifierProvider<PantryViewModel>.value(
                  value: vm,
                  child: AddPantryItemSheet(existingItem: current),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('a row another member changed says so, with no retry', (
    tester,
  ) async {
    await withClock(Clock.fixed(now), () async {
      when(
        () => vm.restorePrevious(any()),
      ).thenAnswer(
        (_) => Future<PantryItem?>.error(
          const PantryRowChangedByOtherException(),
        ),
      );
      await openSheet(tester);

      await tester.tap(find.byKey(PantryPreviousVersionRow.restoreButtonKey));
      await tester.pumpAndSettle();

      expect(find.byType(AddPantryItemSheet), findsOneWidget);
      expect(
        find.text('Någon har redan ändrat skafferiet.'),
        findsOneWidget,
      );
      expect(find.text('Försök igen'), findsNothing);
      expect(find.text('Kunde inte återställa förra versionen'), findsNothing);
    });
  });

  testWidgets('Ångra meeting a changed row says someone changed the pantry', (
    tester,
  ) async {
    await withClock(Clock.fixed(now), () async {
      var calls = 0;
      when(() => vm.restorePrevious(any())).thenAnswer((inv) {
        calls++;
        if (calls == 1) {
          return Future<PantryItem?>.value(
            (inv.positionalArguments.single as PantryItem).withPreviousRestored(
              now,
            ),
          );
        }
        return Future<PantryItem?>.error(
          const PantryRowChangedByOtherException(),
        );
      });
      await openSheet(tester);

      await tester.tap(find.byKey(PantryPreviousVersionRow.restoreButtonKey));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ångra'));
      await tester.pumpAndSettle();

      expect(calls, 2);
      expect(tester.takeException(), isNull);
      // H-42: the refusal is shown, not swallowed.
      expect(find.text('Någon har redan ändrat skafferiet.'), findsOneWidget);
    });
  });
}
