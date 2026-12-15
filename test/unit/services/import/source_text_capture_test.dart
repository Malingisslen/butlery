import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/services/import/source_text_capture.dart';

void main() {
  group('captureSourceText', () {
    test('null and blank text give null', () {
      expect(captureSourceText(null), isNull);
      expect(captureSourceText(''), isNull);
      expect(captureSourceText(' \n\t '), isNull);
    });

    // Words, not one long run: a run of 300 or more is dropped before the cut.
    final words = 'abcd ' * ((kMaxSourceTextChars - 5) ~/ 5);

    test('keeps exactly the limit and cuts one past it', () {
      final atLimit = '${words}abcde';
      expect(atLimit.length, kMaxSourceTextChars);
      expect(captureSourceText(atLimit), atLimit);
      final pastLimit = '${words}abcdef';
      expect(captureSourceText(pastLimit), atLimit);
    });

    test('drops an unbroken run of 300 or more, keeps one of 299', () {
      final blob = 'x' * 300;
      expect(
        captureSourceText('Ingredienser $blob 2 dl mjölk'),
        'Ingredienser  2 dl mjölk',
      );
      final link = 'y' * 299;
      expect(captureSourceText('Se $link här'), 'Se $link här');
    });

    test('an e-mail address across the cut leaves no part behind', () {
      // The address starts 5 units before the cut, so a cut before the scrub
      // would keep "anna@" and the scrub would no longer see an address.
      final text =
          '${'a ' * ((kMaxSourceTextChars - 6) ~/ 2)} '
          'anna@matbloggen.se resten';
      expect(text.indexOf('anna@'), kMaxSourceTextChars - 5);
      final kept = captureSourceText(text)!;
      expect(kept, isNot(contains('anna')));
      expect(kept, isNot(contains('@')));
      expect(kept.length, lessThanOrEqualTo(kMaxSourceTextChars));
    });

    test('a cut through a surrogate pair drops the half character', () {
      final text = '${words}abcd🍅 tomat';
      expect(text.codeUnitAt(kMaxSourceTextChars - 1), 0xD83C);
      final kept = captureSourceText(text)!;
      expect(kept.length, kMaxSourceTextChars - 1);
      final last = kept.codeUnitAt(kept.length - 1);
      expect(last >= 0xD800 && last <= 0xDBFF, isFalse);
    });

    test('replaces phone, personnummer and e-mail; keeps cooking times', () {
      final kept = captureSourceText(
        'Ring 070-123 45 67 eller skriv till anna@blogg.se. '
        'Pnr 850101-1234. Koka 3-4 min.',
      )!;
      expect(kept, contains('[PHONE]'));
      expect(kept, contains('[EMAIL]'));
      expect(kept, contains('[PERSONNUMMER]'));
      expect(kept, isNot(contains('070')));
      expect(kept, isNot(contains('850101')));
      expect(kept, contains('3-4 min'));
    });
  });
}
