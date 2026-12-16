// The shared buttons and chips shrink to 0.98 while pressed, stay at rest size
// under reduced motion, and still deliver their tap.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/theme/app_motion.dart';
import 'package:butlery/widgets/common/buttons/animated_pressable.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/common/buttons/hero_button.dart';
import 'package:butlery/widgets/common/butlery_tap_target.dart';
import 'package:butlery/widgets/common/chips/butlery_action_chip.dart';
import 'package:butlery/widgets/common/chips/butlery_filter_chip.dart';
import 'package:butlery/widgets/common/chips/butlery_removable_chip.dart';
import 'package:butlery/widgets/common/tappable_wrapper.dart';

class _Case {
  const _Case(this.name, this.build, {this.tapFinder});

  final String name;
  final Widget Function(VoidCallback? onTap) build;

  /// Where the tap lands when it is not the label text.
  final Finder Function()? tapFinder;
}

final _cases = <_Case>[
  _Case(
    'ButleryTextButton',
    (t) => ButleryTextButton(label: 'Spara', onPressed: t),
  ),
  _Case('HeroButton', (t) => HeroButton(label: 'Spara', onPressed: t)),
  _Case('FormButton', (t) => FormButton(label: 'Spara', onPressed: t)),
  _Case(
    'ButleryTapTarget',
    (t) => ButleryTapTarget(
      semanticLabel: 'Välj',
      onTap: t ?? () {},
      child: const SizedBox(width: 48, height: 48, child: Text('Spara')),
    ),
  ),
  _Case(
    'TappableWrapper',
    (t) => TappableWrapper(
      semanticLabel: 'Välj',
      onTap: t,
      child: const Text('Spara'),
    ),
  ),
  _Case(
    'ButleryFilterChip',
    (t) => ButleryFilterChip(
      label: 'Spara',
      selected: false,
      onSelected: t == null ? null : (_) => t(),
    ),
  ),
  _Case(
    'ButleryRemovableChip',
    (t) => ButleryRemovableChip(
      label: 'Spara',
      onRemove: t,
      removeLabel: 'Ta bort Anna',
    ),
    tapFinder: () => find.byTooltip('Ta bort Anna'),
  ),
  _Case(
    'ButleryActionChip',
    (t) => ButleryActionChip(label: 'Spara', onPressed: t),
  ),
  _Case(
    'ButleryChoiceChip',
    (t) => ButleryChoiceChip(
      label: 'Spara',
      selected: false,
      onSelected: t == null ? null : (_) => t(),
    ),
  ),
];

Widget _app(bool reduced, Widget child) => MaterialApp(
  builder: (context, c) => MediaQuery(
    data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
    child: c!,
  ),
  home: Scaffold(body: Center(child: child)),
);

double _scale(WidgetTester tester) {
  final transform = find.descendant(
    of: find.byType(AnimatedPressable),
    matching: find.byType(Transform),
  );
  return tester.widget<Transform>(transform.first).transform.entry(0, 0);
}

void main() {
  for (final c in _cases) {
    group(c.name, () {
      testWidgets('shrinks to 0.98 while held and returns on release', (
        tester,
      ) async {
        await tester.pumpWidget(_app(false, c.build(() {})));
        expect(_scale(tester), 1.0);

        final gesture = await tester.startGesture(
          tester.getCenter(find.text('Spara')),
        );
        await tester.pump();
        await tester.pump(AppMotion.fast);
        expect(_scale(tester), closeTo(0.98, 0.0001));

        await gesture.up();
        await tester.pump();
        await tester.pump(AppMotion.fast);
        expect(_scale(tester), closeTo(1.0, 0.0001));
      });

      testWidgets('keeps its size under reduced motion', (tester) async {
        await tester.pumpWidget(_app(true, c.build(() {})));
        final gesture = await tester.startGesture(
          tester.getCenter(find.text('Spara')),
        );
        await tester.pump(AppMotion.fast);
        expect(_scale(tester), 1.0);
        await gesture.up();
        await tester.pump();
      });

      testWidgets('does not change the layout size while pressed', (
        tester,
      ) async {
        await tester.pumpWidget(_app(false, c.build(() {})));
        final before = tester.getSize(find.byType(AnimatedPressable));
        final gesture = await tester.startGesture(
          tester.getCenter(find.text('Spara')),
        );
        await tester.pump(AppMotion.fast);
        expect(tester.getSize(find.byType(AnimatedPressable)), before);
        await gesture.up();
        await tester.pump();
      });

      testWidgets('still delivers the tap', (tester) async {
        var taps = 0;
        await tester.pumpWidget(_app(false, c.build(() => taps++)));
        final target = c.tapFinder?.call() ?? find.text('Spara');
        await tester.tap(target);
        await tester.pump(AppMotion.fast);
        expect(taps, 1);
      });
    });
  }

  for (final c in _cases.where((c) => c.name != 'ButleryTapTarget')) {
    testWidgets('${c.name} disabled does not shrink', (tester) async {
      await tester.pumpWidget(_app(false, c.build(null)));
      final gesture = await tester.startGesture(
        tester.getCenter(find.text('Spara')),
      );
      await tester.pump(AppMotion.fast);
      expect(_scale(tester), 1.0);
      await gesture.up();
      await tester.pump();
    });
  }
}
