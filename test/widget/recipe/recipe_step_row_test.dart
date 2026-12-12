// RecipeStepRow draws the state it is given: struck through when done, an ink
// edge and bold text when active, a square tick box that follows isDone, and
// one toggle with the action named once.

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/widgets/common/input/butlery_checkbox.dart';
import 'package:butlery/widgets/common/surfaces/butlery_outlined_box.dart';
import 'package:butlery/widgets/recipe/recipe_step_row.dart';

Future<void> _pump(
  WidgetTester tester, {
  String text = 'Stek köttet.',
  bool isDone = false,
  bool isActive = false,
  bool dark = false,
  VoidCallback? onToggle,
  void Function(Object match)? onTimerTap,
}) {
  return tester.pumpWidget(
    MaterialApp(
      theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
      locale: const Locale('sv', 'SE'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: Scaffold(
        body: RecipeStepRow(
          text: text,
          isDone: isDone,
          isActive: isActive,
          onToggle: onToggle ?? () {},
          onTimerTap: (match) => onTimerTap?.call(match),
        ),
      ),
    ),
  );
}

TextStyle _textStyle(WidgetTester tester) {
  final rich = tester.widget<RichText>(
    find
        .descendant(
          of: find.byType(RecipeStepRow),
          matching: find.byType(RichText),
        )
        .first,
  );
  return rich.text.style!;
}

Color? _edge(WidgetTester tester) {
  final box = tester.widget<Container>(
    find
        .descendant(
          of: find.byType(ButleryOutlinedBox),
          matching: find.byType(Container),
        )
        .first,
  );
  return ((box.decoration! as BoxDecoration).border as Border?)?.top.color;
}

void main() {
  testWidgets('a done step is struck through, an open one is not', (
    tester,
  ) async {
    await _pump(tester, isDone: true);
    expect(_textStyle(tester).decoration, TextDecoration.lineThrough);

    await _pump(tester);
    expect(_textStyle(tester).decoration, isNot(TextDecoration.lineThrough));
  });

  for (final dark in [false, true]) {
    testWidgets('the active step has an ink edge and bold text (dark: $dark)', (
      tester,
    ) async {
      await _pump(tester, isActive: true, dark: dark);
      final ink = Theme.of(
        tester.element(find.byType(RecipeStepRow)),
      ).colorScheme.onSurface;
      expect(_edge(tester), ink);
      expect(_textStyle(tester).fontWeight, FontWeight.w700);

      await _pump(tester, dark: dark);
      expect(_edge(tester), Colors.transparent);
      expect(_textStyle(tester).fontWeight, isNot(FontWeight.w700));
    });
  }

  testWidgets('the tick box follows isDone and a tap toggles', (tester) async {
    var toggled = 0;
    await _pump(tester, isDone: true, onToggle: () => toggled++);
    expect(
      tester
          .widget<ButleryCheckboxMark>(find.byType(ButleryCheckboxMark))
          .checked,
      isTrue,
    );

    await tester.tap(find.text('Stek köttet.'));
    expect(toggled, 1);

    await _pump(tester);
    expect(
      tester
          .widget<ButleryCheckboxMark>(find.byType(ButleryCheckboxMark))
          .checked,
      isFalse,
    );
  });

  testWidgets('one toggle node names the action and follows isDone', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, isDone: true);

    final node = find.bySemanticsLabel(RegExp('^Markera som klart'));
    expect(node, findsOneWidget);
    expect(
      tester.getSemantics(node),
      matchesSemantics(
        label: 'Markera som klart eller oavslutat\nStek köttet.',
        isButton: true,
        hasTapAction: true,
        hasToggledState: true,
        isToggled: true,
        isFocusable: true,
        hasFocusAction: true,
      ),
    );
    handle.dispose();
  });

  testWidgets('a duration in the text opens the timer', (tester) async {
    Object? opened;
    await _pump(
      tester,
      text: 'Koka i 10 minuter.',
      onTimerTap: (m) => opened = m,
    );

    await tester.tap(find.textContaining('10 minuter'));
    await tester.pump();

    expect(opened, isNotNull);
  });
}
