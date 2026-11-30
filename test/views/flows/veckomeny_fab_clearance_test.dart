/// BUT-2275 finding 2: on the generated list, the "Till inköpslista" button
/// covered "Jag placerar själv", the second placement button. Since Malin
/// 2026-11-26 the placement choice has only its two buttons and "Till
/// inköpslista" stands alone in the footer of a saved week, so the footer's
/// buttons must stay reachable and never overlap.
library;

import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/services/pantry/pantry_service.dart';

import '../../infrastructure/di/test_service_locator.dart';
import 'veckomeny_flow_harness.dart';

class _Pantry extends Mock implements PantryService {
  @override
  Stream<List<PantryItem>> watchAll(String userId) =>
      Stream.value(const <PantryItem>[]);
}

void main() {
  late VeckomenyFlowHarness h;

  setUp(() async {
    h = VeckomenyFlowHarness();
    await h.setUp();
    h.menu.next = {
      'Middag': [flowDinner(1), flowDinner(2)],
    };
    TestServiceLocator.registerMock<PantryService>(_Pantry());
  });

  tearDown(() => h.tearDown());

  Finder buttonWith(String label) => find.ancestor(
    of: find.text(label),
    matching: find.byWidgetPredicate(
      (w) => w is ElevatedButton || w is OutlinedButton || w is FilledButton,
    ),
  );

  testWidgets('the two placement buttons of a suggestion stopped offline '
      'sit clear of each other, with no shopping button beside them', (
    tester,
  ) async {
    await withClock(Clock.fixed(flowMonday), () async {
      await h.pump(tester);
      await tester.tap(find.text('Lista'));
      await tester.pumpAndSettle();
      h.menu.hold = Completer<void>();
      await h.generate(tester, 'två middagar');
      await tester.pump(const Duration(milliseconds: 400));
      h.connectivity.set(online: false);
      h.menu.hold!.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();

      expect(find.text('Till inköpslista'), findsNothing);
      final rects = <Rect>[];
      for (final label in [
        'Placera automatiskt i kalendern',
        'Jag placerar själv',
      ]) {
        final button = buttonWith(label);
        expect(button, findsOneWidget, reason: 'premise: $label is shown');
        expect(find.text(label).hitTestable(), findsOneWidget);
        rects.add(tester.getRect(button));
      }
      expect(rects[0].overlaps(rects[1]), isFalse);
    });
  });

  testWidgets('"Till inköpslista" under a saved week is reachable', (
    tester,
  ) async {
    await withClock(Clock.fixed(flowMonday), () async {
      await h.pump(tester);
      await h.generate(tester, 'två middagar');
      await tester.pumpAndSettle();

      expect(buttonWith('Till inköpslista'), findsOneWidget);
      expect(find.text('Till inköpslista').hitTestable(), findsOneWidget);
      expect(find.text('Jag placerar själv'), findsNothing);
    });
  });
}
