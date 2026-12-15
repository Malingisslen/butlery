/// The empty place of a week an account cannot edit keeps its words whole at
/// large text: it wraps between words and never inside one.
library;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/widgets/menu/calendar/calendar_household_cells.dart';
import 'package:butlery/widgets/menu/calendar/calendar_slot_cells.dart';

void main() {
  testWidgets('"Inga rätter ännu" at 200 % text in a narrow cell breaks only '
      'between words', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('sv'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        theme: AppTheme.lightTheme,
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: const Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 88,
                child: CalendarCellWidth(
                  width: 88,
                  child: CalendarReadOnlyEmptyCell(),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    final paragraph = tester.renderObject<RenderParagraph>(
      find.text('Inga rätter ännu'),
    );
    final lines = paragraph
        .getBoxesForSelection(
          const TextSelection(baseOffset: 0, extentOffset: 16),
        )
        .map((box) => box.top.round())
        .toSet();
    // One line per word at most, so no word has been split across two.
    expect(lines.length, lessThanOrEqualTo(3));
    for (final word in ['Inga', 'rätter', 'ännu']) {
      final start = 'Inga rätter ännu'.indexOf(word);
      final tops = paragraph
          .getBoxesForSelection(
            TextSelection(baseOffset: start, extentOffset: start + word.length),
          )
          .map((box) => box.top.round())
          .toSet();
      expect(tops.length, 1, reason: '"$word" must sit on one line');
    }
  });
}
