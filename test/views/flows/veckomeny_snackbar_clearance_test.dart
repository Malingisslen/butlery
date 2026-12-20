/// V-19: a snackbar over the week menu floats a fixed gap above the footer
/// row and never covers its buttons, however long its text runs.
library;

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/services/pantry/pantry_service.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/views/veckomeny_view/veckomeny_footer_row.dart';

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
    TestServiceLocator.registerMock<PantryService>(_Pantry());
  });

  tearDown(() => h.tearDown());

  testWidgets('a long snackbar at 320 dp sits exactly one gap above the '
      'footer row and does not overlap it', (tester) async {
    await withClock(Clock.fixed(flowMonday), () async {
      await h.pump(tester);
      tester.view.physicalSize = const Size(320, 900);
      await tester.pumpAndSettle();

      final footer = find.byType(VeckomenyFooterRow);
      expect(footer, findsOneWidget, reason: 'premise: the footer is shown');
      expect(
        find.byKey(const ValueKey('test-veckomeny-generate')),
        findsOneWidget,
        reason: 'premise: the main button is in the footer',
      );

      final context = tester.element(footer);
      UndoSnackBar.capture(context).show(
        'Måltiden Långkokt gryta med rotfrukter och örter togs bort från '
        'veckan och ligger kvar bland dina sparade recept om du ångrar dig.',
        onUndo: () {},
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.byType(SnackBar), findsOneWidget);
      // The SnackBar widget's own box includes its margin; the drawn surface
      // is the Material inside it.
      final bar = find
          .descendant(
            of: find.byType(SnackBar),
            matching: find.byType(Material),
          )
          .first;
      final barRect = tester.getRect(bar);
      final footerRect = tester.getRect(footer);

      expect(
        barRect.height,
        greaterThan(64),
        reason: 'premise: the text wraps onto several lines',
      );
      expect(barRect.overlaps(footerRect), isFalse);
      expect(barRect.left, moreOrLessEquals(AppDimensions.space16));
      expect(
        footerRect.top - barRect.bottom,
        moreOrLessEquals(AppDimensions.space8),
      );
    });
  });
}
