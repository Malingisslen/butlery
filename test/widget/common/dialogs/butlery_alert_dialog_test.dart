// The shared dialog shells at 200 % text: one margin for words and buttons,
// and a scrollbar only for a body that does not fit.

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/widgets/common/dialogs/base_dialog.dart';
import 'package:butlery/widgets/common/dialogs/butlery_alert_dialog.dart';
import 'package:butlery/widgets/common/dialogs/butlery_dialog.dart';

import '../../../infrastructure/helpers/widget_test_app.dart';

void main() {
  final shells = <String, Future<void> Function(BuildContext, String)>{
    'ConfirmationDialog': (context, words) => ConfirmationDialog.show(
      context,
      title: 'Titel',
      message: words,
      primaryActionText: 'Spara',
    ),
    'ButleryDialog': (context, words) => showButleryDialog<void>(
      context: context,
      builder: (_) => ButleryDialog.confirm(
        title: 'Titel',
        message: words,
        primaryLabel: 'Spara',
      ),
    ),
  };

  Future<void> open(
    WidgetTester tester,
    Future<void> Function(BuildContext, String) shell,
    String words,
    double scale,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => shell(context, words),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  for (final MapEntry(key: name, value: shell) in shells.entries) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('$name keeps one margin at $scale x text', (tester) async {
        await open(tester, shell, 'Kort.', scale);

        final card = tester.getRect(
          find
              .descendant(
                of: find.byType(Dialog),
                matching: find.byType(Material),
              )
              .first,
        );
        final button = tester.getRect(find.byType(FilledButton));
        for (final words in ['Titel', 'Kort.']) {
          expect(
            tester.getRect(find.text(words)).left - card.left,
            button.left - card.left,
            reason: words,
          );
        }
      });
    }

    testWidgets('$name draws a scrollbar only when the body overflows', (
      tester,
    ) async {
      await open(tester, shell, 'Kort.', 2);
      expect(find.byType(RawScrollbar), findsOneWidget);
      expect(find.byType(RawScrollbar), isNot(paints..rrect()));
      expect(find.byType(RawScrollbar), isNot(paints..rect()));

      await tester.pumpWidget(const SizedBox());
      await open(tester, shell, 'Ett långt meddelande. ' * 30, 2);
      expect(tester.takeException(), isNull);
      expect(find.byType(RawScrollbar), paints..rect());
    });
  }

  testWidgets(
    'a scroll view inside the body keeps its scrollbar',
    (tester) async {
      await tester.pumpWidget(
        createLocalizedTestApp(
          child: const ButleryAlertDialog(
            body: SizedBox(
              key: ValueKey('inner'),
              width: 200,
              height: 100,
              child: SingleChildScrollView(child: SizedBox(height: 400)),
            ),
          ),
        ),
      );

      expect(
        find.descendant(
          of: find.byKey(const ValueKey('inner')),
          matching: find.byType(Scrollbar),
        ),
        findsOneWidget,
      );
    },
    variant: TargetPlatformVariant.only(TargetPlatform.macOS),
  );

  testWidgets(
    'a scrolling title names the route as AlertDialog does',
    (tester) async {
      final semantics = tester.ensureSemantics();
      Future<int> namesFor(Widget dialog) async {
        await tester.pumpWidget(createLocalizedTestApp(child: dialog));
        await tester.pumpAndSettle();
        return find.semantics
            .byPredicate((node) => node.flagsCollection.namesRoute)
            .evaluate()
            .length;
      }

      final plain = await namesFor(
        const AlertDialog(title: Text('Titel'), content: Text('Kort.')),
      );
      final shell = await namesFor(
        const ButleryAlertDialog(
          titleScrolls: true,
          title: Text('Titel'),
          body: Text('Kort.'),
        ),
      );

      expect(shell, plain);
      expect(
        shell,
        debugDefaultTargetPlatformOverride == TargetPlatform.iOS ? 0 : 1,
      );
      semantics.dispose();
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.iOS,
      TargetPlatform.macOS,
    }),
  );
}
