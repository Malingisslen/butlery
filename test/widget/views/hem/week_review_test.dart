import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/services/menu/week_review/week_review_service.dart';
import 'package:butlery/viewmodels/hem/hem_week_review_controller.dart';
import 'package:butlery/views/hem/hem_week_review.dart';
import 'package:butlery/views/hem/week_review_band.dart';
import 'package:butlery/views/hem/week_review_card.dart';
import 'package:butlery/views/hem/week_review_sheet.dart';
import 'package:butlery/widgets/common/input/butlery_checkbox.dart';

import '../../../infrastructure/helpers/widget_test_app.dart';
import 'week_review_test_data.dart';

class _MockService extends Mock implements WeekReviewService {}

Widget _card({
  bool busy = false,
  bool failed = false,
  bool refused = false,
  VoidCallback? onConfirm,
  VoidCallback? onChange,
  VoidCallback? onHide,
}) => createLocalizedTestApp(
  wrapInScrollView: true,
  child: WeekReviewCardView(
    card: weekReviewTestCard(refusedBefore: refused),
    busy: busy,
    failed: failed,
    onConfirm: onConfirm ?? () {},
    onChange: onChange ?? () {},
    onHide: onHide ?? () {},
  ),
);

void main() {
  group('WeekReviewCardView', () {
    testWidgets(
      'counts every dinner of the week, the one already cooked included, with both buttons',
      (tester) async {
        await tester.pumpWidget(_card());
        expect(find.text('Hur gick veckan?'), findsOneWidget);
        expect(
          find.text('Vi räknar med att ni lagade alla 3 middagar.'),
          findsOneWidget,
        );
        expect(find.text('Stämmer'), findsOneWidget);
        expect(find.text('Ändra'), findsOneWidget);
      },
    );

    testWidgets('Stämmer and Ändra call their own action', (tester) async {
      var confirmed = 0;
      var changed = 0;
      await tester.pumpWidget(
        _card(onConfirm: () => confirmed++, onChange: () => changed++),
      );
      await tester.tap(find.text('Stämmer'));
      await tester.tap(find.text('Ändra'));
      expect(confirmed, 1);
      expect(changed, 1);
    });

    testWidgets('the cross only hides: no answer is given', (tester) async {
      var confirmed = 0;
      var hidden = 0;
      await tester.pumpWidget(
        _card(onConfirm: () => confirmed++, onHide: () => hidden++),
      );
      final handle = tester.ensureSemantics();
      await tester.tap(
        find.bySemanticsLabel(
          'Dölj kortet. Varorna dras av på torsdag ändå.',
        ),
      );
      handle.dispose();
      expect(hidden, 1);
      expect(confirmed, 0);
    });

    testWidgets('a busy card\'s cross neither hides nor leaves the page', (
      tester,
    ) async {
      var hidden = 0;
      await tester.pumpWidget(
        createLocalizedTestApp(
          child: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => Scaffold(
                    body: WeekReviewCardView(
                      card: weekReviewTestCard(),
                      busy: true,
                      failed: false,
                      onConfirm: () {},
                      onChange: () {},
                      onHide: () => hidden++,
                    ),
                  ),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Hur gick veckan?'), findsOneWidget);
      final handle = tester.ensureSemantics();
      await tester.tap(
        find.bySemanticsLabel(
          'Dölj kortet. Varorna dras av på torsdag ändå.',
        ),
      );
      handle.dispose();
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      expect(hidden, 0);
      expect(find.text('Hur gick veckan?'), findsOneWidget);
      expect(find.text('open'), findsNothing);
    });

    testWidgets('a refused earlier answer shows its line', (tester) async {
      await tester.pumpWidget(_card(refused: true));
      expect(
        find.textContaining('Det gick inte att spara förra gången'),
        findsOneWidget,
      );
    });

    testWidgets('a failed save shows its line', (tester) async {
      await tester.pumpWidget(_card(failed: true));
      expect(
        find.text('Det gick inte att spara. Försök igen.'),
        findsOneWidget,
      );
    });
  });

  group('WeekReviewSheet', () {
    testWidgets('lists the dinners ticked, the cooked one locked', (
      tester,
    ) async {
      await tester.pumpWidget(
        createLocalizedTestApp(
          child: WeekReviewSheet(card: weekReviewTestCard(), onSave: (_) {}),
        ),
      );
      expect(find.text('Köttbullar'), findsOneWidget);
      expect(find.text('Lagad tisdag'), findsOneWidget);
      expect(find.text('Måndag'), findsOneWidget);
      final boxes = tester
          .widgetList<ButleryCheckboxTile>(find.byType(ButleryCheckboxTile))
          .toList();
      expect(boxes.map((b) => b.value), [true, true, true]);
      expect(boxes[1].onChanged, isNull);
    });

    testWidgets('unticking one sends the rest', (tester) async {
      Set<String>? saved;
      await tester.pumpWidget(
        createLocalizedTestApp(
          child: WeekReviewSheet(
            card: weekReviewTestCard(),
            onSave: (answer) => saved = answer.cooked,
          ),
        ),
      );
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('week-review-a')),
          matching: find.byType(ButleryCheckbox),
        ),
      );
      await tester.pump();
      await tester.tap(find.text('Spara'));
      expect(saved, {'b', 'c'});
    });

    testWidgets('Ta med nästa vecka shows under an unticked dinner only, and '
        'is not chosen from the start (BUT-2541)', (tester) async {
      WeekReviewAnswer? saved;
      await tester.pumpWidget(
        createLocalizedTestApp(
          child: WeekReviewSheet(
            card: weekReviewTestCard(),
            canTakeNextWeek: (_) => true,
            onSave: (answer) => saved = answer,
          ),
        ),
      );
      const next = ValueKey('week-review-next-week-a');
      expect(find.byKey(next), findsNothing);
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('week-review-a')),
          matching: find.byType(ButleryCheckbox),
        ),
      );
      await tester.pump();
      expect(tester.widget<ButleryCheckboxTile>(find.byKey(next)).value, false);

      await tester.tap(find.text('Ta med nästa vecka'));
      await tester.pump();
      await tester.tap(find.text('Spara'));
      expect(saved?.nextWeek, {'a'});
      expect(saved?.cooked, {'b', 'c'});
    });
  });

  group('WeekReviewBandView', () {
    Widget band({
      bool canUndo = true,
      bool retryLater = false,
      bool groceriesTaken = true,
    }) => createLocalizedTestApp(
      child: WeekReviewBandView(
        canUndo: canUndo,
        groceriesTaken: groceriesTaken,
        retryLater: retryLater,
        failed: false,
        busy: false,
        onUndo: () {},
        onClose: () {},
      ),
    );

    testWidgets('Ångra only when it can undo', (tester) async {
      await tester.pumpWidget(band());
      expect(find.text('Förra veckans varor drogs av'), findsOneWidget);
      expect(find.text('Ångra'), findsOneWidget);

      await tester.pumpWidget(band(canUndo: false));
      expect(find.text('Förra veckans varor drogs av'), findsOneWidget);
      expect(find.text('Ångra'), findsNothing);
    });

    testWidgets('with nothing taken neither the band nor its Ångra speaks of '
        'groceries (BUT-2723)', (tester) async {
      final service = _MockService();
      when(() => service.lateRefusals).thenAnswer((_) => const Stream.empty());
      when(
        () => service.check(
          sundayDinnerCooked: any(named: 'sundayDinnerCooked'),
        ),
      ).thenAnswer(
        (_) async => const WeekReviewBand(
          weekKey: '2026-W51',
          canUndo: true,
          groceriesTaken: false,
        ),
      );
      when(service.undo).thenAnswer((_) async {});
      final controller = HemWeekReviewController(
        service: service,
        sundayDinnerCooked: () => false,
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        createLocalizedTestApp(child: HemWeekReview(controller: controller)),
      );
      await tester.pump();

      expect(find.text('Förra veckans middagar är avstämda'), findsOneWidget);
      expect(find.text('Förra veckans varor drogs av'), findsNothing);

      await tester.tap(find.text('Ångra'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      verify(service.undo).called(1);
      expect(find.text('Avstämningen är ångrad'), findsOneWidget);
      expect(find.text('Avdraget är ångrat'), findsNothing);
      await tester.pumpAndSettle(const Duration(seconds: 10));
    });

    testWidgets('at large text Ångra lies under the words', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(band());

      final words = tester.getRect(find.text('Förra veckans varor drogs av'));
      expect(
        tester.getRect(find.text('Ångra')).top,
        greaterThanOrEqualTo(words.bottom),
      );
    });

    testWidgets('asks to try again when Ångra came too early', (tester) async {
      await tester.pumpWidget(band(retryLater: true));
      expect(find.text('Försök igen om en stund.'), findsOneWidget);
      expect(find.text('Ångra'), findsOneWidget);
    });
  });
}
