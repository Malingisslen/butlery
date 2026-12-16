import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:butlery/widgets/import/import_progress_widget.dart';

import '../../infrastructure/helpers/widget_test_app.dart';

void main() {
  Future<void> pump(WidgetTester tester, int step) => tester.pumpWidget(
    createLocalizedTestApp(
      child: ImportProgressWidget(
        currentStep: step,
        message: 'Analyserar …',
        isLoading: true,
        elapsed: const Duration(seconds: 3),
      ),
    ),
  );

  testWidgets(
    'the analysing phase says what it looks for and the fetch is done',
    (
      tester,
    ) async {
      await pump(tester, 2);

      expect(tester.takeException(), isNull);
      expect(find.text('Hämtar …'), findsOneWidget);
      expect(find.text('Sidan är hämtad'), findsOneWidget);
      expect(find.text('Analyserar … (3s)'), findsOneWidget);
      expect(
        find.text('Vi letar efter ingredienser, steg och portioner'),
        findsOneWidget,
      );
      expect(find.text('Skapar …'), findsOneWidget);
    },
  );

  testWidgets('Avbryt shows only when a cancel action is given', (
    tester,
  ) async {
    var cancelled = 0;
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: ImportProgressWidget(
          currentStep: 1,
          message: 'Hämtar …',
          isLoading: true,
          onCancel: () => cancelled++,
        ),
      ),
    );

    await tester.tap(find.byKey(const ValueKey('import-progress-cancel')));
    expect(cancelled, 1);
    expect(find.text('Avbryt'), findsOneWidget);

    await pump(tester, 1);
    expect(find.byKey(const ValueKey('import-progress-cancel')), findsNothing);
  });

  testWidgets('reduced motion: the phase is still said in text and nothing '
      'runs', (tester) async {
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: const ImportProgressWidget(
              currentStep: 2,
              message: 'Analyserar …',
              isLoading: true,
              elapsed: Duration(seconds: 3),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Sidan är hämtad'), findsOneWidget);
    expect(find.text('Analyserar … (3s)'), findsOneWidget);
    expect(find.text('Skapar …'), findsOneWidget);
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('the fetching phase shows no hints yet', (tester) async {
    await pump(tester, 1);

    expect(find.text('Hämtar … (3s)'), findsOneWidget);
    expect(find.text('Sidan är hämtad'), findsNothing);
    expect(find.textContaining('Vi letar efter'), findsNothing);
  });
}
