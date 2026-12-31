/// BUT-2561 del 5c-ii: the "Mitt hem" row on Mitt hushåll and its sheet.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';

import 'package:butlery/models/household.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/viewmodels/family/home_household_viewmodel.dart';
import 'package:butlery/views/family/home_household_section.dart';

import '../../infrastructure/helpers/widget_test_app.dart';
import '../../test_support/base_unit_test.dart';
import '../../test_support/home_household_fixtures.dart';

final _shared = homeTestHousehold('a', 'Hemma hos oss', sharedWeek: true);
final _solo = homeTestHousehold('b', 'Pappas hus');
final _solo2 = homeTestHousehold('c', 'Mormors hus');

Future<HomeTestRig> _pump(
  WidgetTester tester, {
  List<Household>? households,
  String? homeId,
}) async {
  final rig = HomeTestRig(households: households, homeId: homeId);
  final vm = rig.viewModel();
  addTearDown(vm.dispose);
  await vm.load();
  await tester.pumpWidget(
    createLocalizedTestApp(
      child: ChangeNotifierProvider<HomeHouseholdViewModel>.value(
        value: vm,
        child: const SingleChildScrollView(child: HomeHouseholdSection()),
      ),
    ),
  );
  return rig;
}

Future<void> _openAndPick(WidgetTester tester, String id) async {
  await tester.tap(find.text('Mitt hem').last);
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(ValueKey('home-household-$id')));
  await tester.pump();
}

void main() {
  setUp(() async {
    await BaseUnitTest.setupUnit();
  });

  test('a disabled week does not promise a shared plan or a copy', () async {
    final rig = HomeTestRig(households: [_shared, _solo]);
    var enabled = false;
    final vm = HomeHouseholdViewModel(
      households: rig.service,
      profileReader: rig.reader,
      profileEditor: rig.editor,
      weekEnabled: () => enabled,
    );
    addTearDown(vm.dispose);
    await vm.load();
    expect(vm.hasSharedWeek(_shared), isFalse);
    enabled = true;
    expect(vm.hasSharedWeek(_shared), isTrue);
    expect(vm.hasSharedWeek(_solo), isFalse);
  });

  group('the row', () {
    testWidgets('is hidden with one household', (tester) async {
      await _pump(tester, households: [_shared]);
      expect(find.text('Mitt hem'), findsNothing);
    });

    testWidgets('is hidden when the read failed', (tester) async {
      await _pump(tester);
      expect(find.text('Mitt hem'), findsNothing);
    });

    testWidgets('shows the current home with two households', (tester) async {
      await _pump(tester, households: [_shared, _solo]);
      expect(find.text('Mitt hem'), findsWidgets);
      expect(find.text('Hemma hos oss'), findsOneWidget);
    });

    testWidgets('shows the stored home, not the ranked one', (tester) async {
      await _pump(tester, households: [_shared, _solo], homeId: 'b');
      expect(find.text('Pappas hus'), findsOneWidget);
    });
  });

  group('the sheet', () {
    testWidgets('names both households with their week', (tester) async {
      await _pump(tester, households: [_shared, _solo]);
      await tester.tap(find.text('Mitt hem').last);
      await tester.pumpAndSettle();
      expect(find.text('Vilket hushåll är ditt hem?'), findsOneWidget);
      expect(
        find.text('Veckomenyn, inköpslistan och skafferiet följer ditt hem.'),
        findsOneWidget,
      );
      Finder inRow(String id, String text) => find.descendant(
        of: find.byKey(ValueKey('home-household-$id')),
        matching: find.text(text),
      );
      expect(inRow('a', 'Hemma hos oss'), findsOneWidget);
      expect(inRow('a', 'Delad vecka'), findsOneWidget);
      expect(inRow('a', 'Ingen delad vecka'), findsNothing);
      expect(inRow('b', 'Pappas hus'), findsOneWidget);
      expect(inRow('b', 'Ingen delad vecka'), findsOneWidget);
      expect(inRow('b', 'Delad vecka'), findsNothing);
    });

    testWidgets('no copy sentence from not shared to not shared', (
      tester,
    ) async {
      await _pump(tester, households: [_solo, _solo2], homeId: 'b');
      await _openAndPick(tester, 'c');
      expect(
        find.byKey(const ValueKey('home-household-copy-note')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('home-household-confirm')),
        findsOneWidget,
      );
    });

    testWidgets('a second Välj while saving does not save again and the '
        'button is disabled', (tester) async {
      final rig = await _pump(tester, households: [_shared, _solo]);
      final gate = Completer<({bool changed, int weeksCopied})>();
      when(
        () => rig.editor.setHomeHousehold(any()),
      ).thenAnswer((_) => gate.future);
      await _openAndPick(tester, 'b');
      final confirm = find.byKey(const ValueKey('home-household-confirm'));
      await tester.tap(confirm);
      await tester.pump();
      await tester.tap(confirm, warnIfMissed: false);
      await tester.pump();
      verify(() => rig.editor.setHomeHousehold('b')).called(1);
      final button = find.descendant(
        of: confirm,
        matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
      );
      final target = button.evaluate().isNotEmpty
          ? tester.widget<ButtonStyleButton>(button)
          : tester.widget<ButtonStyleButton>(confirm);
      expect(target.onPressed, isNull);
      gate.complete((changed: true, weeksCopied: 0));
      await tester.pumpAndSettle();
    });

    testWidgets('Ångra that fails says so', (tester) async {
      final rig = await _pump(tester, households: [_shared, _solo]);
      await _openAndPick(tester, 'b');
      await tester.tap(find.byKey(const ValueKey('home-household-confirm')));
      await tester.pumpAndSettle();
      when(
        () => rig.editor.setHomeHousehold(null),
      ).thenThrow(const HomeHouseholdChangeFailedException());
      await tester.tap(find.text('Ångra'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Det gick inte att byta hem. Försök igen.'),
        findsOneWidget,
      );
    });

    testWidgets('Välj does nothing while the choice is the current home', (
      tester,
    ) async {
      final rig = await _pump(tester, households: [_shared, _solo]);
      await tester.tap(find.text('Mitt hem').last);
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('home-household-confirm')),
        warnIfMissed: false,
      );
      await tester.pumpAndSettle();
      verifyNever(() => rig.editor.setHomeHousehold(any()));
      expect(find.text('Vilket hushåll är ditt hem?'), findsOneWidget);
    });

    testWidgets('the copy sentence shows only from shared to not shared', (
      tester,
    ) async {
      await _pump(tester, households: [_shared, _solo]);
      await tester.tap(find.text('Mitt hem').last);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('home-household-copy-note')),
        findsNothing,
      );
      await tester.tap(find.byKey(const ValueKey('home-household-b')));
      await tester.pump();
      expect(
        find.text(
          'Du får en kopia av veckans och kommande veckors rätter som din egen vecka.',
        ),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('home-household-a')));
      await tester.pump();
      expect(
        find.byKey(const ValueKey('home-household-copy-note')),
        findsNothing,
      );
    });

    testWidgets('no copy sentence from not shared to shared', (tester) async {
      await _pump(tester, households: [_shared, _solo], homeId: 'b');
      await _openAndPick(tester, 'a');
      expect(
        find.byKey(const ValueKey('home-household-copy-note')),
        findsNothing,
      );
    });

    testWidgets('Välj calls the service with the selected id, then the '
        'snackbar names the home', (tester) async {
      final rig = await _pump(tester, households: [_shared, _solo]);
      await _openAndPick(tester, 'b');
      await tester.tap(find.byKey(const ValueKey('home-household-confirm')));
      await tester.pumpAndSettle();
      verify(() => rig.editor.setHomeHousehold('b')).called(1);
      expect(find.text('Vilket hushåll är ditt hem?'), findsNothing);
      expect(find.text('Mitt hem är nu Pappas hus'), findsOneWidget);
      expect(find.text('Ångra'), findsOneWidget);
    });

    testWidgets('Ångra calls with the previous stored value, null included', (
      tester,
    ) async {
      final rig = await _pump(tester, households: [_shared, _solo]);
      await _openAndPick(tester, 'b');
      await tester.tap(find.byKey(const ValueKey('home-household-confirm')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ångra'));
      await tester.pumpAndSettle();
      verifyInOrder([
        () => rig.editor.setHomeHousehold('b'),
        () => rig.editor.setHomeHousehold(null),
      ]);
    });

    testWidgets('Ångra puts back a stored id', (tester) async {
      final rig = await _pump(
        tester,
        households: [_shared, _solo],
        homeId: 'a',
      );
      await _openAndPick(tester, 'b');
      await tester.tap(find.byKey(const ValueKey('home-household-confirm')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ångra'));
      await tester.pumpAndSettle();
      verify(() => rig.editor.setHomeHousehold('a')).called(1);
    });

    testWidgets('a refusal reads the list again and says so', (tester) async {
      final rig = await _pump(tester, households: [_shared, _solo]);
      when(
        () => rig.editor.setHomeHousehold(any()),
      ).thenThrow(const HomeHouseholdRefusedException());
      await _openAndPick(tester, 'b');
      await tester.tap(find.byKey(const ValueKey('home-household-confirm')));
      await tester.pumpAndSettle();
      expect(find.text('Hushållet finns inte längre.'), findsOneWidget);
      // Once when the view opened, once after the refusal.
      verify(() => rig.service.householdsForCurrentUser()).called(2);
    });

    testWidgets('offline shows the error line and keeps the sheet', (
      tester,
    ) async {
      final rig = await _pump(tester, households: [_shared, _solo]);
      when(
        () => rig.editor.setHomeHousehold(any()),
      ).thenThrow(const HomeHouseholdOfflineException());
      await _openAndPick(tester, 'b');
      await tester.tap(find.byKey(const ValueKey('home-household-confirm')));
      await tester.pumpAndSettle();
      expect(
        find.text('Det gick inte att byta hem. Försök igen.'),
        findsOneWidget,
      );
      expect(find.text('Vilket hushåll är ditt hem?'), findsOneWidget);
    });

    testWidgets('a failed change shows the same error line', (tester) async {
      final rig = await _pump(tester, households: [_shared, _solo]);
      when(
        () => rig.editor.setHomeHousehold(any()),
      ).thenThrow(const HomeHouseholdChangeFailedException());
      await _openAndPick(tester, 'b');
      await tester.tap(find.byKey(const ValueKey('home-household-confirm')));
      await tester.pumpAndSettle();
      expect(
        find.text('Det gick inte att byta hem. Försök igen.'),
        findsOneWidget,
      );
    });
  });
}
