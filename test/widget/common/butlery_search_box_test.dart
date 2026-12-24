/// Widget tests for ButlerySearchBox. (ButleryHeaderSearchBox was retired in
/// package 7.)
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/widgets/common/butlery_search_box.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';

Widget _wrap(Widget child, {ThemeData? theme}) => MaterialApp(
  theme: theme,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  locale: const Locale('sv'),
  home: Scaffold(body: child),
);

void main() {
  group('ButlerySearchBox — render', () {
    testWidgets('renders a TextField with the localized default hint', (
      tester,
    ) async {
      await tester.pumpWidget(_wrap(const ButlerySearchBox()));
      expect(find.byType(TextField), findsOneWidget);
      final tf = tester.widget<TextField>(find.byType(TextField));
      // Default hint pulled from l10n.searchHint
      expect(tf.decoration!.hintText, isNotNull);
      expect(tf.decoration!.hintText, isNotEmpty);
    });

    testWidgets('explicit hintText overrides l10n default', (tester) async {
      await tester.pumpWidget(
        _wrap(
          const ButlerySearchBox(
            hintText: 'sök bara',
          ),
        ),
      );
      final tf = tester.widget<TextField>(find.byType(TextField));
      expect(tf.decoration!.hintText, 'sök bara');
    });

    testWidgets('the hint of a tokenised box sits level with the icon', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          const ButlerySearchBox(hintText: 'lägg till', tokens: []),
          theme: AppTheme.lightTheme,
        ),
      );
      await tester.pumpAndSettle();

      expect(
        tester.getCenter(find.text('lägg till')).dy,
        moreOrLessEquals(
          tester.getCenter(find.byType(ButleryIcon)).dy,
          epsilon: 2,
        ),
      );
    });

    testWidgets('renders default search prefix icon when none supplied', (
      tester,
    ) async {
      await tester.pumpWidget(_wrap(const ButlerySearchBox()));
      expect(find.byIcon(ButleryIcons.search), findsOneWidget);
    });

    testWidgets('explicit prefixIcon overrides default search icon', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          const ButlerySearchBox(
            prefixIcon: Icon(Icons.menu),
          ),
        ),
      );
      expect(find.byIcon(Icons.menu), findsOneWidget);
      expect(find.byIcon(ButleryIcons.search), findsNothing);
    });

    testWidgets('no clear button visible when text is empty', (tester) async {
      await tester.pumpWidget(_wrap(const ButlerySearchBox()));
      expect(find.byIcon(ButleryIcons.x), findsNothing);
    });

    testWidgets('clear (close) button appears when text is present', (
      tester,
    ) async {
      final controller = TextEditingController(text: 'pasta');
      await tester.pumpWidget(_wrap(ButlerySearchBox(controller: controller)));
      await tester.pump(); // listener registers initial state
      expect(find.byIcon(ButleryIcons.x), findsOneWidget);
    });

    testWidgets('explicit suffixIcon overrides the clear button', (
      tester,
    ) async {
      final controller = TextEditingController(text: 'pasta');
      await tester.pumpWidget(
        _wrap(
          ButlerySearchBox(
            controller: controller,
            suffixIcon: const ButleryIcon(ButleryIcons.filter),
          ),
        ),
      );
      await tester.pump();
      expect(find.byIcon(ButleryIcons.filter), findsOneWidget);
      expect(find.byIcon(ButleryIcons.x), findsNothing);
    });

    testWidgets('enabled=false disables the TextField', (tester) async {
      await tester.pumpWidget(_wrap(const ButlerySearchBox(enabled: false)));
      final tf = tester.widget<TextField>(find.byType(TextField));
      expect(tf.enabled, isFalse);
    });

    testWidgets('autofocus forwards to TextField', (tester) async {
      await tester.pumpWidget(_wrap(const ButlerySearchBox(autofocus: true)));
      final tf = tester.widget<TextField>(find.byType(TextField));
      expect(tf.autofocus, isTrue);
    });

    testWidgets('textInputAction defaults to TextInputAction.search', (
      tester,
    ) async {
      await tester.pumpWidget(_wrap(const ButlerySearchBox()));
      final tf = tester.widget<TextField>(find.byType(TextField));
      expect(tf.textInputAction, TextInputAction.search);
    });
  });

  group('ButlerySearchBox — interaction', () {
    testWidgets('typing into the box fires onChanged with the new value', (
      tester,
    ) async {
      final changes = <String>[];
      await tester.pumpWidget(
        _wrap(
          ButlerySearchBox(
            onChanged: changes.add,
          ),
        ),
      );
      await tester.enterText(find.byType(TextField), 'hej');
      expect(changes, ['hej']);
    });

    testWidgets('submitting fires onSubmitted with the final value', (
      tester,
    ) async {
      String? submitted;
      await tester.pumpWidget(
        _wrap(
          ButlerySearchBox(
            onSubmitted: (v) => submitted = v,
          ),
        ),
      );
      await tester.enterText(find.byType(TextField), 'final');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      expect(submitted, 'final');
    });

    testWidgets(
      'tapping the clear button clears text + fires onClear + onChanged(empty)',
      (tester) async {
        final controller = TextEditingController(text: 'pasta');
        var cleared = 0;
        final changes = <String>[];
        await tester.pumpWidget(
          _wrap(
            ButlerySearchBox(
              controller: controller,
              onClear: () => cleared++,
              onChanged: changes.add,
            ),
          ),
        );
        await tester.pump();
        await tester.tap(find.byIcon(ButleryIcons.x));
        await tester.pump();
        expect(controller.text, '');
        expect(cleared, 1);
        expect(changes, ['']);
      },
    );
  });

  group('ButlerySearchBox — trailing', () {
    const trailing = ButleryIcon(ButleryIcons.filter, key: Key('trailing'));

    testWidgets('stands alone in the box while the field is empty', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(const ButlerySearchBox(trailing: trailing)),
      );
      expect(find.byKey(const Key('trailing')), findsOneWidget);
      expect(find.byIcon(ButleryIcons.x), findsNothing);
    });

    testWidgets('stands after the clear button once there is text', (
      tester,
    ) async {
      final controller = TextEditingController(text: 'pasta');
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _wrap(ButlerySearchBox(controller: controller, trailing: trailing)),
      );
      await tester.pump();
      final clearX = tester.getCenter(find.byIcon(ButleryIcons.x)).dx;
      final trailingX = tester.getCenter(find.byKey(const Key('trailing'))).dx;
      expect(trailingX, greaterThan(clearX));
    });

    testWidgets('keeps its State when the clear button comes and goes', (
      tester,
    ) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _wrap(
          ButlerySearchBox(
            controller: controller,
            trailing: const _Counter(key: Key('counter')),
          ),
        ),
      );
      final before = tester.state(find.byKey(const Key('counter')));
      controller.text = 'pasta';
      await tester.pump();
      controller.clear();
      await tester.pump();
      expect(tester.state(find.byKey(const Key('counter'))), same(before));
    });
  });

  group('ButlerySearchBox — controller lifecycle', () {
    testWidgets('internal controller is disposed when external one is null', (
      tester,
    ) async {
      await tester.pumpWidget(_wrap(const ButlerySearchBox()));
      // Pump a blank widget to dispose
      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      expect(tester.takeException(), isNull);
    });

    testWidgets('external controller survives widget disposal', (tester) async {
      final controller = TextEditingController(text: 'survives');
      await tester.pumpWidget(_wrap(ButlerySearchBox(controller: controller)));
      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      // External controller should still be usable
      expect(controller.text, 'survives');
      controller.dispose();
    });
  });

  for (final (mode, theme) in [
    ('light', AppTheme.lightTheme),
    ('dark', AppTheme.darkTheme),
  ]) {
    group('ButlerySearchBox — §07 look ($mode)', () {
      final cs = theme.colorScheme;

      Future<void> pump(WidgetTester tester, Widget box) =>
          tester.pumpWidget(_wrap(box, theme: theme));

      InputDecoration decoration(WidgetTester tester) =>
          tester.widget<TextField>(find.byType(TextField)).decoration!;

      Color prefixColor(WidgetTester tester) => tester
          .widget<ButleryIcon>(
            find.byWidgetPredicate(
              (w) => w is ButleryIcon && w.icon == ButleryIcons.search,
            ),
          )
          .color!;

      // Malin 2026-12-22: filled, no edge while the field can be used.
      testWidgets('surface.raised fill and no edge, the same at focus', (
        tester,
      ) async {
        await pump(tester, const ButlerySearchBox());
        final d = decoration(tester);
        for (final border in [d.enabledBorder, d.focusedBorder]) {
          final b = border! as OutlineInputBorder;
          expect(b.borderSide, BorderSide.none);
          expect(
            b.borderRadius,
            BorderRadius.circular(AppDimensions.radiusControl),
          );
        }
        expect(d.filled, isTrue);
        expect(d.fillColor, cs.surfaceContainerHighest);
      });

      testWidgets('the search glyph darkens at focus', (tester) async {
        final focus = FocusNode();
        addTearDown(focus.dispose);
        await pump(tester, ButlerySearchBox(focusNode: focus));
        expect(prefixColor(tester), cs.onSurfaceVariant);
        focus.requestFocus();
        await tester.pump();
        expect(prefixColor(tester), cs.onSurface);
      });

      testWidgets('the clear glyph is text colour', (tester) async {
        await pump(
          tester,
          ButlerySearchBox(controller: TextEditingController(text: 'svamp')),
        );
        final clear = tester.widget<ButleryIcon>(
          find.byWidgetPredicate(
            (w) => w is ButleryIcon && w.icon == ButleryIcons.x,
          ),
        );
        expect(clear.color, cs.onSurface);
      });
    });
  }

  group('ButlerySearchBox — tokenised (§07)', () {
    testWidgets('chosen terms stand as chips inside the box, before the text, '
        'and the search glyph gives way to them', (tester) async {
      await tester.pumpWidget(
        _wrap(
          ButlerySearchBox(
            hintText: 'pasta …',
            tokens: [
              SearchToken(id: 'svamp', label: 'svamp', onRemove: () {}),
            ],
          ),
        ),
      );
      final box = tester.getRect(find.byType(ButlerySearchBox));
      final chip = tester.getRect(find.text('svamp'));
      final field = tester.getRect(find.byType(TextField));
      expect(box.contains(chip.center), isTrue);
      expect(chip.right, lessThan(field.left));
      expect(find.byIcon(ButleryIcons.search), findsNothing);
    });

    testWidgets('a chip is a 48 dp remove button named for its term', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final removed = <String>[];
      await tester.pumpWidget(
        _wrap(
          ButlerySearchBox(
            tokens: [
              SearchToken(
                id: 'svamp',
                label: 'svamp',
                onRemove: () => removed.add('svamp'),
              ),
            ],
          ),
        ),
      );
      expect(find.bySemanticsLabel('Ta bort svamp'), findsOneWidget);
      final target = find
          .ancestor(
            of: find.text('svamp'),
            matching: find.byWidgetPredicate(
              (w) =>
                  w is ConstrainedBox &&
                  w.constraints.minHeight == AppDimensions.minTouchTarget,
            ),
          )
          .first;
      expect(
        tester.getSize(target).height,
        greaterThanOrEqualTo(AppDimensions.minTouchTarget),
      );
      // The line above the pill still takes the tap.
      final pill = tester.getRect(find.text('svamp'));
      final line = tester.getRect(target);
      expect(line.top, lessThan(pill.top - 8));
      await tester.tapAt(Offset(pill.center.dx, line.top + 2));
      expect(removed, ['svamp']);
      // A screen reader's double-tap removes it too.
      tester.semantics.tap(find.semantics.byLabel('Ta bort svamp'));
      expect(removed, ['svamp', 'svamp']);
      handle.dispose();
    });

    testWidgets('the field keeps focus when the last chip goes', (
      tester,
    ) async {
      final focus = FocusNode();
      addTearDown(focus.dispose);
      Widget box(List<SearchToken> tokens) =>
          _wrap(ButlerySearchBox(focusNode: focus, tokens: tokens));
      await tester.pumpWidget(
        box([SearchToken(id: 'a', label: 'a', onRemove: () {})]),
      );
      focus.requestFocus();
      await tester.pump();
      await tester.pumpWidget(box(const []));
      expect(focus.hasFocus, isTrue);
      expect(find.byIcon(ButleryIcons.search), findsOneWidget);
    });
  });

  group('ButlerySearchBox — nothing to search (§07)', () {
    testWidgets('is disabled and says there is nothing to search yet', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          const ButlerySearchBox.nothingToSearch(),
          theme: AppTheme.lightTheme,
        ),
      );
      final tf = tester.widget<TextField>(find.byType(TextField));
      expect(tf.enabled, isFalse);
      expect(tf.decoration!.hintText, 'Inget att söka i ännu');
      // Readable, as a disabled field's text is, never faded.
      final cs = AppTheme.lightTheme.colorScheme;
      expect(tf.decoration!.hintStyle!.color, isNot(cs.onSurfaceVariant));
      expect(tf.decoration!.hintStyle!.color!.a, 1.0);
    });
  });
}

class _Counter extends StatefulWidget {
  const _Counter({super.key});

  @override
  State<_Counter> createState() => _CounterState();
}

class _CounterState extends State<_Counter> {
  @override
  Widget build(BuildContext context) => const SizedBox.square(dimension: 24);
}
