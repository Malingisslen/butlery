/// BUT-2546: what a party's guests need is a possible health matter. It stays
/// in the week: not in a shared menu, a saved template or the week as a
/// picture, and no log or event line names it.
///
/// The keys used here are ones no recipe of the test carries, so finding one
/// can only mean the week's needs got out.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/week_template_entry.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/unified/operations/menu_share_writes.dart';
import 'package:butlery/widgets/menu/week_share_image.dart';

import '../../../test_support/party_fixtures.dart';
import '../../../test_support/week_wish_fixtures.dart';

const _needs = {'lupin', 'sulfiter', 'sesam'};

final _party = saturdayParty(needs: _needs);

void _expectNoNeeds(Object? shown) {
  final text = '$shown';
  for (final word in [..._needs, 'partyNeeds', 'parties']) {
    expect(text, isNot(contains(word)));
  }
}

/// A log or analytics call, up to the end of its statement, that names a
/// party's days or needs.
final _call = RegExp(
  r'(AppLogger\.\w+|logEvent|_logEvent|logCustomEvent|debugPrint|print)\s*\('
  r'[^;]*;',
);
final _partyData = RegExp(
  r'\b(parties|partyNeeds|needsOn|storedNeedsOn|needsAt|guestNeeds|PartyNeeds)\b'
  r'|\$\{?needs\b',
);

List<String> _leaks(String source) => [
  for (final m in _call.allMatches(source))
    if (_partyData.hasMatch(m.group(0)!)) m.group(0)!,
];

void main() {
  test('the week does hold the needs the other tests look for', () {
    final stored = '${_party.toFirestore()}';

    for (final need in _needs) {
      expect(stored, contains(need));
    }
  });

  test('a shared menu carries none of it', () {
    final dishes = [
      for (final e in _party.entries) wishRecipe(e.recipeId),
    ];
    final row = menuShareRow(
      sharerId: 'u',
      sharerName: 'Test',
      sharerAvatarUrl: null,
      title: 'Veckan',
      message: null,
      menu: {'middag': dishes},
      recipientIds: const ['f'],
      weekEntries: WeekTemplateEntry.fromPlan(_party),
    );

    expect(row['menuSnapshot'], isNotEmpty);
    _expectNoNeeds(row);
  });

  test('a saved week template carries none of it', () {
    final entries = WeekTemplateEntry.fromPlan(_party);

    expect(entries, isNotEmpty);
    _expectNoNeeds([for (final e in entries) e.toMap()]);
  });

  test('the week as a picture holds dish names only', () {
    final data = WeekShareImageData.fromPlan(
      _party,
      partyMonday,
      entryTitle: (e) => e.recipeTitle,
      boxTitle: (_, _) => null,
    );
    final saturday = data.days[DayOfWeek.sat.index];

    expect(saturday.dinner, 'roast');
    expect(saturday.other, ['soup', 'cake']);
    _expectNoNeeds([
      for (final d in data.days) ...[d.dinner, d.lunch, ...d.other],
    ]);
  });

  test('no log or event call in the app names a party\'s days or needs', () {
    final files = [
      for (final e in Directory('lib').listSync(recursive: true))
        if (e is File && e.path.endsWith('.dart') && !e.path.contains('l10n'))
          e,
    ];
    expect(files, isNotEmpty, reason: 'run from the repository root');

    expect([
      for (final file in files)
        for (final leak in _leaks(file.readAsStringSync()))
          '${file.path}: $leak',
    ], isEmpty);
  });

  test('the matcher catches a need in a log line', () {
    expect(
      _leaks(r"AppLogger.info('needs ${plan.needsOn(day)}');"),
      hasLength(1),
    );
    expect(_leaks(r"_logEvent('x', {'n': plan.parties});"), hasLength(1));
    expect(_leaks(r"AppLogger.info('saved'); final needs = 1;"), isEmpty);
  });
}
