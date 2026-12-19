/// BUT-2561 del 4: the quiet "Lägg ihop" row at the top of the pantry.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';

import 'package:butlery/viewmodels/pantry/pantry_viewmodel.dart';
import 'package:butlery/views/pantry/household_pantry_merge_row.dart';

import '../../../infrastructure/helpers/base_widget_test.dart';
import '../../../infrastructure/helpers/widget_test_app.dart';

class _MockPantryViewModel extends Mock implements PantryViewModel {}

void main() {
  setUpAll(() async {
    await BaseWidgetTest.setupWidget();
  });

  tearDown(() async {
    await BaseWidgetTest.teardownWidget();
  });

  late _MockPantryViewModel vm;

  setUp(() {
    vm = _MockPantryViewModel();
    when(() => vm.ownItemsToMerge).thenReturn(3);
    when(() => vm.ownBoxesToMerge).thenReturn(0);
  });

  Future<void> pump(WidgetTester tester) async {
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: ChangeNotifierProvider<PantryViewModel>.value(
          value: vm,
          child: const HouseholdPantryMergeRow(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> confirm(WidgetTester tester) async {
    await tester.tap(find.widgetWithText(TextButton, 'Lägg ihop'));
    await tester.pumpAndSettle();
    expect(find.text('Lägga ihop skafferiet?'), findsOneWidget);
    expect(
      find.text(
        'Dina skafferivaror läggs ihop med hushållets, och det går inte att '
        'ångra.',
      ),
      findsOneWidget,
    );
    await tester.tap(
      find.descendant(
        of: find.byType(Dialog),
        matching: find.text('Lägg ihop'),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('shows the count in plural', (tester) async {
    await pump(tester);
    expect(
      find.text(
        'Du har 3 egna varor som inte är ihoplagda med hushållets skafferi.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('shows the singular for one row', (tester) async {
    when(() => vm.ownItemsToMerge).thenReturn(1);
    await pump(tester);
    expect(
      find.text(
        'Du har 1 egen vara som inte är ihoplagd med hushållets skafferi.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('says both sorts when items and boxes wait', (tester) async {
    when(() => vm.ownItemsToMerge).thenReturn(4);
    when(() => vm.ownBoxesToMerge).thenReturn(2);
    await pump(tester);
    expect(
      find.text(
        'Du har 4 egna varor och 2 matlådor som inte är ihoplagda med '
        'hushållets.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('says boxes only when only boxes wait', (tester) async {
    when(() => vm.ownItemsToMerge).thenReturn(0);
    when(() => vm.ownBoxesToMerge).thenReturn(2);
    await pump(tester);
    expect(
      find.text(
        'Du har 2 egna matlådor som inte är ihoplagda med hushållets.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('with boxes the confirmation and the result name them', (
    tester,
  ) async {
    when(() => vm.ownBoxesToMerge).thenReturn(2);
    when(
      () => vm.mergeOwnPantry(),
    ).thenAnswer((_) async => PantryMergeOutcome.merged);
    await pump(tester);
    await tester.tap(find.widgetWithText(TextButton, 'Lägg ihop'));
    await tester.pumpAndSettle();
    expect(find.text('Lägga ihop?'), findsOneWidget);
    expect(
      find.text(
        'Dina skafferivaror och matlådor läggs ihop med hushållets, och det '
        'går inte att ångra.',
      ),
      findsOneWidget,
    );
    await tester.tap(
      find.descendant(
        of: find.byType(Dialog),
        matching: find.text('Lägg ihop'),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('Skafferiet och matlådorna är ihoplagda med hushållets.'),
      findsOneWidget,
    );
  });

  testWidgets('a full household fridge says so, with no retry', (tester) async {
    when(() => vm.ownBoxesToMerge).thenReturn(2);
    when(
      () => vm.mergeOwnPantry(),
    ).thenAnswer((_) async => PantryMergeOutcome.boxesTooLarge);
    await pump(tester);
    await tester.tap(find.widgetWithText(TextButton, 'Lägg ihop'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(Dialog),
        matching: find.text('Lägg ihop'),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Hushållets kyl och frys är full. Ta bort några matlådor och försök '
        'igen.',
      ),
      findsOneWidget,
    );
    expect(find.text('Försök igen'), findsNothing);
  });

  testWidgets('draws nothing when no own rows wait', (tester) async {
    when(() => vm.ownItemsToMerge).thenReturn(0);
    when(() => vm.ownBoxesToMerge).thenReturn(0);
    await pump(tester);
    expect(find.textContaining('egna varor'), findsNothing);
    expect(find.text('Lägg ihop'), findsNothing);
  });

  testWidgets('cancelling the dialog merges nothing', (tester) async {
    await pump(tester);
    await tester.tap(find.widgetWithText(TextButton, 'Lägg ihop'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Avbryt'));
    await tester.pumpAndSettle();
    verifyNever(() => vm.mergeOwnPantry());
  });

  testWidgets('confirming merges and says so', (tester) async {
    when(
      () => vm.mergeOwnPantry(),
    ).thenAnswer((_) async => PantryMergeOutcome.merged);
    await pump(tester);
    await confirm(tester);
    verify(() => vm.mergeOwnPantry()).called(1);
    expect(find.text('Skafferiet är ihoplagt med hushållets.'), findsOneWidget);
  });

  testWidgets('a full household pantry says so, with no retry', (tester) async {
    when(
      () => vm.mergeOwnPantry(),
    ).thenAnswer((_) async => PantryMergeOutcome.tooLarge);
    await pump(tester);
    await confirm(tester);
    expect(
      find.textContaining('Hushållets skafferi är fullt.'),
      findsOneWidget,
    );
    expect(find.text('Försök igen'), findsNothing);
  });

  testWidgets('a switched-off merge says so', (tester) async {
    when(
      () => vm.mergeOwnPantry(),
    ).thenAnswer((_) async => PantryMergeOutcome.disabled);
    await pump(tester);
    await confirm(tester);
    expect(
      find.textContaining('Det går inte att lägga ihop skafferiet just nu.'),
      findsOneWidget,
    );
  });

  testWidgets('another failure offers Försök igen', (tester) async {
    when(
      () => vm.mergeOwnPantry(),
    ).thenAnswer((_) async => PantryMergeOutcome.failed);
    await pump(tester);
    await confirm(tester);
    expect(find.textContaining('kunde inte läggas ihop'), findsOneWidget);
    expect(find.text('Försök igen'), findsOneWidget);
  });
}
