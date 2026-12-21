/// V-18 over V-19: on the week menu, a snackbar lifted above the footer row
/// is not covered by the feedback "!", at its resting height and when the
/// person has dragged it low.
library;

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/services/auth_service.dart';
import 'package:butlery/services/pantry/pantry_service.dart';
import 'package:butlery/views/veckomeny_view.dart';
import 'package:butlery/widgets/common/feedback_fab.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/factories/mock_factory.dart';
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
    TestServiceLocator.registerMock<PantryService>(_Pantry());
    TestServiceLocator.registerMock<AuthService>(
      MockFactory.createAuthService(isAuthenticated: true),
    );
  });

  tearDown(() => h.tearDown());

  Future<void> pumpWithFab(WidgetTester tester) => h.pump(
    tester,
    home: const FeedbackAwareScaffoldMessenger(
      child: Stack(children: [VeckomenyView(), FeedbackFAB()]),
    ),
  );

  Rect snackBarSurface(WidgetTester tester) => tester.getRect(
    find
        .descendant(
          of: find.byType(SnackBar),
          matching: find.byType(Material),
        )
        .first,
  );

  Future<void> showLongSnackBar(WidgetTester tester) async {
    UndoSnackBar.capture(tester.element(find.byType(VeckomenyView))).show(
      'Måltiden Långkokt gryta med rotfrukter och örter togs bort från '
      'veckan och ligger kvar bland dina sparade recept om du ångrar dig.',
      onUndo: () {},
    );
    await tester.pump();
    for (var i = 0; i < 15; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  void expectClear(WidgetTester tester) {
    final bar = snackBarSurface(tester);
    expect(bar.height, greaterThan(64), reason: 'premise: the text wraps');
    final fab = tester.getRect(find.byType(FeedbackFAB).last);
    expect(
      tester
          .getRect(
            find.descendant(
              of: find.byType(FeedbackFAB),
              matching: find.byType(InkWell),
            ),
          )
          .bottom,
      lessThanOrEqualTo(bar.top + 0.5),
      reason: 'the "!" at $fab must sit above the snackbar $bar',
    );
  }

  testWidgets('a long snackbar over the footer is not covered by the "!" at '
      'its resting height', (tester) async {
    await withClock(Clock.fixed(flowMonday), () async {
      await pumpWithFab(tester);
      tester.view.physicalSize = const Size(320, 900);
      await tester.pumpAndSettle();
      expect(find.text('!'), findsOneWidget, reason: 'premise: the "!" shows');

      await showLongSnackBar(tester);

      expectClear(tester);
    });
  });

  testWidgets('and not when the "!" has been dragged low', (tester) async {
    await withClock(Clock.fixed(flowMonday), () async {
      await pumpWithFab(tester);
      tester.view.physicalSize = const Size(320, 900);
      await tester.pumpAndSettle();
      await tester.drag(find.text('!'), const Offset(0, 400));
      await tester.pumpAndSettle();

      await showLongSnackBar(tester);

      expectClear(tester);
    });
  });
}
