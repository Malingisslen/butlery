// The shared buttons, chips, list rows and small surfaces shrink to 0.98 while pressed, stay at rest size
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
import 'package:butlery/widgets/common/list/butlery_item_row.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';
import 'package:butlery/widgets/messaging/components/system_message_widget.dart';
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
  _Case(
    'ButleryListRow',
    (t) => ButleryListRow(label: 'Spara', onTap: t ?? () {}),
  ),
  _Case(
    'ButleryListRow.toggle',
    (t) => ButleryListRow.toggle(
      label: 'Spara',
      checked: false,
      onChanged: (_) => t?.call(),
    ),
  ),
  _Case(
    'ButleryListRow.danger',
    (t) => ButleryListRow.danger(label: 'Spara', onTap: t ?? () {}),
  ),
  _Case(
    'ButleryListRow.danger centered',
    (t) => ButleryListRow.danger(
      label: 'Spara',
      onTap: t ?? () {},
      centered: true,
    ),
  ),
  _Case(
    'ButleryItemRow',
    (t) => ButleryItemRow(title: 'Spara', onTap: t ?? () {}),
  ),
  _Case(
    'SystemMessageWidget dismiss',
    (t) => SystemMessageWidget(
      content: 'Spara',
      onDismiss: t ?? () {},
      dismissSemanticsLabel: 'Avfärda',
    ),
  ),
];

// Cases that have no disabled state to build from a null callback.
const _noDisabledState = {
  'ButleryTapTarget',
  'ButleryListRow',
  'ButleryListRow.toggle',
  'ButleryListRow.danger',
  'ButleryListRow.danger centered',
  'ButleryItemRow',
  'SystemMessageWidget dismiss',
};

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

  for (final c in _cases.where((c) => !_noDisabledState.contains(c.name))) {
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

  testWidgets('a disabled ButleryListRow toggle does not shrink', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        false,
        ButleryListRow.toggle(
          label: 'Spara',
          checked: false,
          enabled: false,
          onChanged: (_) {},
        ),
      ),
    );
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('Spara')),
    );
    await tester.pump();
    await tester.pump(AppMotion.fast);
    expect(_scale(tester), 1.0);
    await gesture.up();
    await tester.pump();
  });

  testWidgets('info and note rows have no press feedback', (tester) async {
    await tester.pumpWidget(
      _app(
        false,
        Column(
          mainAxisSize: MainAxisSize.min,
          children: const [
            ButleryListRow.info(label: 'Version', value: '1.0'),
            ButleryListRow.note(label: 'Anteckning'),
          ],
        ),
      ),
    );
    expect(find.byType(AnimatedPressable), findsNothing);
  });

  testWidgets('a notice without onDismiss has no press feedback', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(false, const SystemMessageWidget(content: 'Spara')),
    );
    expect(find.byType(AnimatedPressable), findsNothing);
  });

  testWidgets('a long-press-only ButleryItemRow shrinks while held', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(false, ButleryItemRow(title: 'Spara', onLongPress: () {})),
    );
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('Spara')),
    );
    await tester.pump();
    await tester.pump(AppMotion.fast);
    expect(_scale(tester), closeTo(0.98, 0.0001));
    await gesture.up();
    await tester.pump();
  });

  testWidgets('a disabled ButleryItemRow does not shrink', (tester) async {
    await tester.pumpWidget(
      _app(false, ButleryItemRow(title: 'Spara', onTap: () {}, enabled: false)),
    );
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('Spara')),
    );
    await tester.pump();
    await tester.pump(AppMotion.fast);
    expect(_scale(tester), 1.0);
    await gesture.up();
    await tester.pump();
  });

  testWidgets('a read-only ButleryItemRow has no press feedback', (
    tester,
  ) async {
    await tester.pumpWidget(_app(false, const ButleryItemRow(title: 'Spara')));
    expect(find.byType(AnimatedPressable), findsNothing);
  });

  testWidgets('a row replaced while held does not throw on release', (
    tester,
  ) async {
    final held = ValueNotifier<bool>(true);
    await tester.pumpWidget(
      _app(
        false,
        ValueListenableBuilder<bool>(
          valueListenable: held,
          builder: (_, isRow, __) => isRow
              ? ButleryItemRow(
                  title: 'Spara',
                  onLongPress: () => held.value = false,
                )
              : const Text('Spara'),
        ),
      ),
    );
    await tester.longPress(find.text('Spara'));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('a pressable disabled while held returns to full size', (
    tester,
  ) async {
    final enabled = ValueNotifier<bool>(true);
    await tester.pumpWidget(
      _app(
        false,
        ValueListenableBuilder<bool>(
          valueListenable: enabled,
          builder: (_, on, __) => AnimatedPressable(
            enableHapticFeedback: false,
            enabled: on,
            child: const SizedBox(width: 100, height: 40, child: Text('Rad')),
          ),
        ),
      ),
    );
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('Rad')),
    );
    await tester.pump(const Duration(milliseconds: 150));
    enabled.value = false;
    await tester.pump();
    await gesture.up();
    await tester.pump(const Duration(milliseconds: 300));
    expect(_scale(tester), 1.0);
  });
}
