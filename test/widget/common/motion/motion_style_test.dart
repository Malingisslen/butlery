// Sheet, dialog and press feedback open and close on the motion tokens, and
// stand still under reduced motion.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/core/utils/reduced_motion.dart';
import 'package:butlery/theme/app_motion.dart';
import 'package:butlery/widgets/common/buttons/animated_pressable.dart';
import 'package:butlery/widgets/common/dialogs/butlery_dialog.dart';
import 'package:butlery/widgets/common/hoverable_card.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';

Widget _app(bool reduced, Widget home) => MaterialApp(
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
    child: child!,
  ),
  home: Scaffold(body: home),
);

void main() {
  for (final reduced in [false, true]) {
    group('reduced motion $reduced', () {
      testWidgets('motionStyle', (tester) async {
        late AnimationStyle style;
        await tester.pumpWidget(
          _app(
            reduced,
            Builder(
              builder: (context) {
                style = motionStyle(context);
                return const SizedBox();
              },
            ),
          ),
        );
        if (reduced) {
          expect(style, AnimationStyle.noAnimation);
        } else {
          expect(style.duration, AppMotion.standard);
          expect(style.reverseDuration, AppMotion.micro);
          expect(style.curve, AppMotion.curve);
          expect(style.reverseCurve, AppMotion.exitCurve);
        }
      });

      testWidgets('sheet opens ${reduced ? "at once" : "over 240 ms"}', (
        tester,
      ) async {
        ModalRoute<dynamic>? route;
        await tester.pumpWidget(
          _app(
            reduced,
            Builder(
              builder: (context) => TextButton(
                onPressed: () => showButlerySheet<void>(
                  context: context,
                  builder: (sheetContext) {
                    route = ModalRoute.of(sheetContext);
                    return const SizedBox(height: 100, child: Text('s'));
                  },
                ),
                child: const Text('open'),
              ),
            ),
          ),
        );
        await tester.tap(find.text('open'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 10));
        expect(find.text('s'), findsOneWidget);
        expect(
          route!.transitionDuration,
          reduced ? Duration.zero : AppMotion.standard,
        );
        await tester.pumpAndSettle();
      });

      testWidgets('dialog opens ${reduced ? "at once" : "over 240 ms"}', (
        tester,
      ) async {
        ModalRoute<dynamic>? route;
        await tester.pumpWidget(
          _app(
            reduced,
            Builder(
              builder: (context) => TextButton(
                onPressed: () => showButleryDialog<void>(
                  context: context,
                  builder: (dialogContext) {
                    route = ModalRoute.of(dialogContext);
                    return const AlertDialog(content: Text('d'));
                  },
                ),
                child: const Text('open'),
              ),
            ),
          ),
        );
        await tester.tap(find.text('open'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 10));
        expect(find.text('d'), findsOneWidget);
        expect(
          route!.transitionDuration,
          reduced ? Duration.zero : AppMotion.standard,
        );
        await tester.pumpAndSettle();
      });

      testWidgets('dialog closes on the exit curve, at once under reduced', (
        tester,
      ) async {
        await tester.pumpWidget(
          _app(
            reduced,
            Builder(
              builder: (context) => TextButton(
                onPressed: () => showButleryDialog<void>(
                  context: context,
                  builder: (_) => const AlertDialog(content: Text('d')),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        );
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        Navigator.of(tester.element(find.text('d'))).pop();
        await tester.pump();
        // Half of the dialog route's reverse time (the route keeps its
        // opening time when it closes, since showDialog has no reverse time).
        await tester.pump(AppMotion.standard ~/ 2);
        if (reduced) {
          expect(find.text('d'), findsNothing);
        } else {
          final opacity = tester
              .widget<FadeTransition>(
                find
                    .ancestor(
                      of: find.text('d'),
                      matching: find.byType(FadeTransition),
                    )
                    .first,
              )
              .opacity
              .value;
          expect(opacity, closeTo(AppMotion.exitCurve.transform(0.5), 0.02));
          expect(
            opacity,
            isNot(closeTo(Curves.easeOut.transform(0.5), 0.02)),
          );
        }
        await tester.pumpAndSettle();
      });

      testWidgets('a pressed card shrinks to 0.98 only with motion', (
        tester,
      ) async {
        await tester.pumpWidget(
          _app(
            reduced,
            const HoverableCard(
              restDecoration: BoxDecoration(),
              hoverDecoration: BoxDecoration(),
              child: SizedBox(width: 100, height: 100),
            ),
          ),
        );
        final gesture = await tester.startGesture(
          tester.getCenter(find.byType(AnimatedPressable)),
        );
        await tester.pump();
        await tester.pump(AppMotion.fast);
        final scale = tester
            .widget<Transform>(
              find.descendant(
                of: find.byType(AnimatedPressable),
                matching: find.byType(Transform),
              ),
            )
            .transform
            .entry(0, 0);
        expect(scale, closeTo(reduced ? 1.0 : 0.98, 0.001));
        await gesture.up();
        await tester.pumpAndSettle();
      });
    });
  }
}
