// BUT-1338: Behavioural gate for FaqView.
//
// FaqView has NO ViewModel and NO ServiceLocator dependency. After BUT-1338 its
// Q&A copy is sourced from l10n (app_sv.arb / app_en.arb) instead of hardcoded
// strings. This test proves the 5 FAQ questions render from the Swedish locale,
// so a regression that drops a tile or mis-wires an l10n key is caught.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/views/faq_view.dart';
import 'package:butlery/widgets/common/butlery_search_box.dart';

import '../../infrastructure/helpers/widget_test_app.dart';

void main() {
  group('FaqView (BUT-1338)', () {
    testWidgets('renders all 5 FAQ questions from Swedish l10n', (
      tester,
    ) async {
      final sv = AppLocalizationsSv();

      await tester.pumpWidget(
        createLocalizedTestApp(
          wrapInScaffold: false,
          child: const FaqView(),
        ),
      );
      await tester.pumpAndSettle();

      for (final question in [
        sv.faqQ1,
        sv.faqQ2,
        sv.faqQ3,
        sv.faqQ4,
        sv.faqQ5,
      ]) {
        expect(
          find.text(question),
          findsOneWidget,
          reason: 'Each FAQ question tile must render its Swedish l10n text.',
        );
      }
    });

    testWidgets('a question is a plain row on the paper, not a filled band', (
      tester,
    ) async {
      final sv = AppLocalizationsSv();
      await tester.pumpWidget(
        createLocalizedTestApp(wrapInScaffold: false, child: const FaqView()),
      );
      await tester.pumpAndSettle();

      final tile = find.widgetWithText(ListTile, sv.faqQ2);
      final ink = tester.widget<Ink>(
        find.descendant(of: tile, matching: find.byType(Ink)),
      );
      expect((ink.decoration! as ShapeDecoration).color, Colors.transparent);
    });

    group('search (Mer del 2)', () {
      final sv = AppLocalizationsSv();

      Future<void> pump(WidgetTester tester) async {
        await tester.pumpWidget(
          createLocalizedTestApp(
            wrapInScaffold: false,
            child: const FaqView(),
          ),
        );
        await tester.pumpAndSettle();
      }

      testWidgets('a word narrows the list to the questions that hold it, in '
          'the question or the answer', (tester) async {
        await pump(tester);

        await tester.enterText(find.byType(ButlerySearchBox), 'skärmbild');
        await tester.pumpAndSettle();

        expect(sv.faqA5.contains('skärmbild'), isTrue);
        expect(find.text(sv.faqQ5), findsOneWidget);
        expect(find.text(sv.faqQ1), findsNothing);
        expect(find.text(sv.faqA5), findsOneWidget);
      });

      testWidgets('no match says so, and clearing restores every question', (
        tester,
      ) async {
        await pump(tester);

        await tester.enterText(find.byType(ButlerySearchBox), 'qzxv');
        await tester.pumpAndSettle();
        expect(find.text(sv.faqSearchNoResults), findsOneWidget);
        expect(find.text(sv.faqQ1), findsNothing);

        await tester.enterText(find.byType(ButlerySearchBox), '');
        await tester.pumpAndSettle();
        expect(find.text(sv.faqSearchNoResults), findsNothing);
        for (final q in [sv.faqQ1, sv.faqQ2, sv.faqQ3, sv.faqQ4, sv.faqQ5]) {
          expect(find.text(q), findsOneWidget);
        }
      });
    });
  });
}
