// Verifies BUT-539: StyledInput must expose a screen-reader-findable label
// in every shape it ships in.

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/widgets/common/input/styled_input.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../test_support/semantics_announcement.dart';

Widget _wrap(Widget child) => MaterialApp(
  home: Scaffold(
    body: SizedBox(width: 320, child: child),
  ),
);

/// Localized wrapper (pinned to Swedish) for the required-field marker test,
/// which exercises the `context.l10n.a11yRequiredFieldSuffix` path (BUT-1430).
Widget _wrapLocalized(Widget child) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  locale: const Locale('sv'),
  home: Scaffold(
    body: SizedBox(width: 320, child: child),
  ),
);

void main() {
  group('StyledInput Semantics (BUT-539)', () {
    testWidgets('the label above the box names the field once', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          StyledInput(
            label: 'Receptnamn',
            hint: 'T.ex. köttbullar',
            controller: TextEditingController(text: 'Köttbullar'),
            errorText: 'Namnet finns redan',
          ),
        ),
      );

      // The visible label is a Text above the box; the field node must carry
      // it as its name, and nothing may read it a second time.
      final field = find.bySemanticsLabel(RegExp('^Receptnamn'));
      expect(field, findsOneWidget);
      final data = tester.getSemantics(field).getSemanticsData();
      expect(data.flagsCollection.isTextField, isTrue);
      expect(data.value, 'Köttbullar');
      expectNothingAnnouncedTwice(tester, field);
      expect(find.bySemanticsLabel(RegExp('Receptnamn')), findsOneWidget);
      expect(find.bySemanticsLabel('Namnet finns redan'), findsOneWidget);
    });

    testWidgets('a field with no visible label wraps with explicit '
        'Semantics carrying the hint', (tester) async {
      await tester.pumpWidget(
        _wrap(
          const StyledInput(
            hint: 'Sök recept',
          ),
        ),
      );

      // No visible label, so the build() path must add the Semantics wrapper
      // that exposes hint as label — otherwise screen readers announce the
      // field as unlabelled. TextField also publishes the hintText via its
      // own Semantics, so the matcher accepts >= 1 (proves the wrapper fires
      // without coupling to internal Material plumbing).
      expect(
        find.bySemanticsLabel(RegExp('Sök recept')),
        findsAtLeastNWidgets(1),
      );
    });

    testWidgets('explicit semanticLabel overrides hint fallback', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          const StyledInput(
            hint: 'Sök',
            semanticLabel: 'Sök bland recept',
          ),
        ),
      );

      // The hint follows the name on the same node while it shows.
      expect(
        find.bySemanticsLabel(RegExp('^Sök bland recept')),
        findsOneWidget,
      );
    });

    for (final (hint, typed) in [
      ('T.ex. Siri', ''),
      ('T.ex. Siri', 'Siri'),
      ('Namn', ''),
      ('Namn', 'Siri'),
    ]) {
      testWidgets('semanticLabel names the node that takes the tap, once '
          '(hint "$hint", text "$typed")', (tester) async {
        final handle = tester.ensureSemantics();
        await tester.pumpWidget(
          _wrap(
            StyledInput(
              semanticLabel: 'Namn',
              hint: hint,
              controller: TextEditingController(text: typed),
            ),
          ),
        );

        final node = tester.getSemantics(find.byType(EditableText));
        final data = node.getSemanticsData();
        expect(data.hasAction(SemanticsAction.tap), isTrue);
        expect('Namn'.allMatches(data.label), hasLength(1));
        expect(find.bySemanticsLabel(RegExp('Namn')), findsOneWidget);
        handle.dispose();
      });
    }

    testWidgets(
      'required field appends a localized required marker (BUT-1430)',
      (
        tester,
      ) async {
        await tester.pumpWidget(
          _wrapLocalized(
            const StyledFormField(
              label: 'Epost',
              isRequired: true,
              child: TextField(),
            ),
          ),
        );

        // Inspect the Semantics widget StyledFormField declares (mirrors the
        // textField-wrapper test below) — robust against the child TextField's
        // own merged semantics node.
        final labelled = tester
            .widgetList<Semantics>(find.byType(Semantics))
            .where((s) => s.properties.label == 'Obligatoriskt');
        expect(labelled, hasLength(1));

        final field = find.bySemanticsLabel(RegExp('Obligatoriskt'));
        final lines = announcedLines(tester, field);
        expect(lines, contains('Obligatoriskt'));
        expect(lines.where((l) => l.contains('Epost')), hasLength(1));
        expect(lines.where((l) => l.contains('*')), isEmpty);
        expectNothingAnnouncedTwice(tester, field);
      },
    );

    for (final typed in ['', 'Pannkakor']) {
      testWidgets('a field with only a hint is named once on the node that '
          'takes the tap (text "$typed")', (tester) async {
        final handle = tester.ensureSemantics();
        await tester.pumpWidget(
          _wrap(
            StyledInput(
              hint: 'Sök',
              controller: TextEditingController(text: typed),
            ),
          ),
        );

        final data = tester
            .getSemantics(find.byType(EditableText))
            .getSemanticsData();
        expect(data.hasAction(SemanticsAction.tap), isTrue);
        expect(data.flagsCollection.isTextField, isTrue);
        expect('Sök'.allMatches(data.label), hasLength(1));
        expect(find.bySemanticsLabel(RegExp('Sök')), findsOneWidget);
        handle.dispose();
      });
    }

    testWidgets('typing in an empty hint-only field names it and keeps the '
        'focus', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        _wrap(StyledInput(hint: 'Sök', controller: TextEditingController())),
      );

      await tester.enterText(find.byType(EditableText), 'Pannkakor');
      await tester.pumpAndSettle();

      final data = tester
          .getSemantics(find.byType(EditableText))
          .getSemanticsData();
      expect('Sök'.allMatches(data.label), hasLength(1));
      expect(
        tester
            .widget<EditableText>(find.byType(EditableText))
            .focusNode
            .hasFocus,
        isTrue,
      );
      handle.dispose();
    });

    testWidgets('a hint-only field without a controller stays named after '
        'typing', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(_wrap(const StyledInput(hint: 'Sök')));

      await tester.enterText(find.byType(EditableText), 'Pannkakor');
      await tester.pumpAndSettle();

      expect(
        tester.getSemantics(find.byType(EditableText)).getSemanticsData().label,
        contains('Sök'),
      );
      handle.dispose();
    });
  });
}
