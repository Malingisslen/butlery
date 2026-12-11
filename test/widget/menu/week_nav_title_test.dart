/// The week row names the weeks around today and keeps the number beyond.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/widgets/menu/calendar/week_nav_title.dart';

void main() {
  // Wednesday of ISO week 16, 2026; its Monday is the 13th.
  final now = DateTime(2026, 4, 15, 12);
  final monday = DateTime(2026, 4, 13);

  Future<String> titleFor(WidgetTester tester, DateTime weekStart) async {
    late String title;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('sv'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Builder(
          builder: (context) {
            title = weekNavTitle(context, weekStart, now);
            return const SizedBox();
          },
        ),
      ),
    );
    return title;
  }

  testWidgets('names this, next and last week', (tester) async {
    expect(await titleFor(tester, monday), 'Denna vecka');
    expect(
      await titleFor(tester, monday.add(const Duration(days: 7))),
      'Nästa vecka',
    );
    expect(
      await titleFor(tester, monday.subtract(const Duration(days: 7))),
      'Förra veckan',
    );
  });

  testWidgets('falls back to the number two weeks away', (tester) async {
    expect(
      await titleFor(tester, monday.add(const Duration(days: 14))),
      'Vecka 18',
    );
    expect(
      await titleFor(tester, monday.subtract(const Duration(days: 14))),
      'Vecka 14',
    );
  });

  test('only the week holding today is the current one', () {
    expect(isCurrentWeek(monday, now), isTrue);
    expect(
      isCurrentWeek(monday.add(const Duration(days: 7)), now),
      isFalse,
    );
  });
}
