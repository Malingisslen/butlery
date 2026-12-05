import 'dart:io';

import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../fixtures/menu_wish_eval.dart';
import '../../../../fixtures/menu_wish_facit.dart';
import '../../../../fixtures/menu_wish_safety_facit.dart';

void main() {
  late WishReport report;

  setUpAll(() async {
    final lexicon = await const CodeLexiconProvider().load();
    report = scoreFacit(lexicon);
    final detailsFile = Platform.environment['WISH_FACIT_REPORT'];
    if (detailsFile != null) {
      File(detailsFile).writeAsStringSync(
        '${report.summary()}\n\n${report.details()}\n',
      );
    }
    // ignore: avoid_print
    print(report.summary());
  });

  test('the facit holds at least 150 sentences', () {
    expect(wishFacit.length, greaterThanOrEqualTo(150));
  });

  test('no allergy wish is misread', () {
    final bad = report.results
        .where((r) => r.verdict == WishVerdict.allergyWrong)
        .map((r) => '${r.wish.text}: ${r.notes.join(' | ')}')
        .toList();
    expect(bad, isEmpty);
  });

  test('no negated food is served in the safety wishes', () async {
    final lexicon = await const CodeLexiconProvider().load();
    final bad = scoreSafetyFacit(lexicon)
        .where((r) => r.verdict == WishVerdict.allergyWrong)
        .map((r) => '${r.wish.text}: ${r.notes.join(' | ')}')
        .toList();
    expect(wishSafetyFacit.length, greaterThanOrEqualTo(12));
    expect(bad, isEmpty);
  });

  test('the share of wishes read in full holds its floor', () {
    expect(report.fullShare, greaterThanOrEqualTo(0.85));
    expect(report.answeredShare, greaterThanOrEqualTo(0.95));
  });
}
