/// BUT-2275 finding 2: on the generated list, the shopping button covered
/// "Jag placerar själv", the second placement button. The footer's buttons and
/// the cart must stay reachable and never overlap.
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

final _cart = find.byKey(const ValueKey('veckomeny-cart'));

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
      'sit clear of each other and of the cart beside them', (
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

      expect(_cart, findsOneWidget, reason: 'premise: the cart is shown');
      expect(_cart.hitTestable(), findsOneWidget);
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
      final cartRect = tester.getRect(_cart);
      expect(cartRect.overlaps(rects[0]), isFalse);
      expect(cartRect.overlaps(rects[1]), isFalse);
    });
  });

  testWidgets('the cart under a saved week is reachable', (
    tester,
  ) async {
    await withClock(Clock.fixed(flowMonday), () async {
      await h.pump(tester);
      await h.generate(tester, 'två middagar');
      await tester.pumpAndSettle();

      expect(_cart, findsOneWidget);
      expect(_cart.hitTestable(), findsOneWidget);
      expect(find.text('Jag placerar själv'), findsNothing);
    });
  });
}
