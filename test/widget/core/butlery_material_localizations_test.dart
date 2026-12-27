// The screen reader's words for a section that folds (sv): Flutter's own say
// "Komprimerades" for a closed one.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/core/localization/butlery_material_localizations.dart';

Widget _app(Locale locale) => MaterialApp(
  locale: locale,
  localizationsDelegates: const [
    ButleryMaterialLocalizationsSv.delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
  ],
  supportedLocales: const [Locale('sv'), Locale('en')],
  home: const Scaffold(
    body: ExpansionTile(title: Text('Ingredienser'), children: [Text('mjöl')]),
  ),
);

void main() {
  Future<String> hint(WidgetTester tester) async {
    await tester.pumpAndSettle();
    return tester.getSemantics(find.text('Ingredienser')).hint;
  }

  testWidgets('a closed section is "Ihopfälld", an open one "Utfälld"', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(_app(const Locale('sv')));
    expect(await hint(tester), contains('Ihopfälld'));
    expect(await hint(tester), isNot(contains('Komprim')));

    await tester.tap(find.text('Ingredienser'));
    expect(await hint(tester), contains('Utfälld'));
    expect(await hint(tester), isNot(contains('Utök')));
    handle.dispose();
  });

  testWidgets('English keeps Flutter\'s own words', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(_app(const Locale('en')));
    expect(await hint(tester), contains('Collapsed'));
    handle.dispose();
  });

  test('dates and numbers are written as Flutter writes them', () async {
    const sv = Locale('sv');
    final ours = await ButleryMaterialLocalizationsSv.delegate.load(sv);
    final flutters = await GlobalMaterialLocalizations.delegate.load(sv);
    final day = DateTime(2026, 3, 5);
    List<String> written(MaterialLocalizations l) => [
      l.formatYear(day),
      l.formatCompactDate(day),
      l.formatShortDate(day),
      l.formatMediumDate(day),
      l.formatFullDate(day),
      l.formatMonthYear(day),
      l.formatShortMonthDay(day),
      l.formatDecimal(1234567),
      l.formatMinute(const TimeOfDay(hour: 8, minute: 5)),
    ];
    expect(written(ours), written(flutters));
  });

  // The delegate only works ahead of the global one.
  test('the app lists it before the global delegate', () {
    for (final path in ['lib/app/butlery_app.dart', 'lib/admin_main.dart']) {
      final source = File(path).readAsStringSync();
      final ours = source.indexOf('ButleryMaterialLocalizationsSv.delegate');
      expect(ours, isNonNegative, reason: path);
      expect(
        ours,
        lessThan(source.indexOf('GlobalMaterialLocalizations.delegate,')),
        reason: path,
      );
    }
  });
}
