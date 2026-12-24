import 'package:butlery/services/ingredients/name_slip.dart';
import 'package:butlery/services/ingredients/words_near_food.dart';
import 'package:flutter_test/flutter_test.dart';

const _known = {
  'mjölk', 'mjöl', 'smör', 'kyckling', 'potatis', 'gurka', 'tomat', //
  'broccoli', 'brocoli', 'coppa', 'äpple', 'soppa', 'röd lök', 'lök',
  'krossade tomater', 'grön sallad', 'havremjölk', 'fruktoyghurt',
  'jäst', 'ost',
};

void main() {
  final slips = NameSlip(known: _known);

  for (final (typed, name, why) in const [
    ('kycklign', 'kyckling', 'two letters swapped'),
    ('mjökl', 'mjölk', 'swapped, though "mjöl" is as near'),
    ('potstis', 'potatis', 'the key beside'),
    ('ptatis', 'potatis', 'a missed letter'),
    ('tomaat', 'tomat', 'a letter twice'),
    ('grukqa', null, 'two slips'),
    ('röd löj', 'röd lök', 'a name of two words'),
    ('toalettpaper', 'toalettpapper', 'household goods'),
    ('Kycklign ', 'kyckling', 'capitals and spaces'),
  ]) {
    test('"$typed": $why', () => expect(slips.correct(typed), name));
  }

  for (final (typed, why) in const [
    ('mjöll', '"mjöl" and "mjölk" are as near'),
    ('äpplen', 'an inflected form'),
    ('soppa', 'a food of its own, not "coppa"'),
    ('disk', 'a Swedish word'),
    ('ots', 'too short to tell'),
    ('smöt', 'a name of four letters lies near too much'),
    ('grönsallad', 'only a space apart'),
    ('fruktyoghurt', 'nearest a name the registry misspells'),
    ('Oatly', 'no food by that name'),
    ('', 'nothing typed'),
  ]) {
    test('"$typed" is left: $why', () => expect(slips.correct(typed), isNull));
  }

  test('a misspelled registry name is not corrected to', () {
    expect(slips.correct('brocoli'), 'broccoli');
  });

  test('every word kept out of the way is left even beside a food', () {
    // "soppa" and its like are held by the list, whatever the registry says.
    final besides = NameSlip(known: const {'coppa', 'kanel', 'fisk'});
    expect(
      wordsNearFood.where((word) => besides.correct(word) != null),
      isEmpty,
    );
  });

  test('what the person has written before is no slip', () {
    final own = NameSlip(known: _known, own: const ['Kycklign', 'eko mjökl']);
    expect(own.correct('kycklign'), isNull);
    expect(own.correctItem('Eko mjökl'), isNull);
  });

  group('correctItem', () {
    test('puts a capital first and keeps the rest of the text', () {
      expect(slips.correctItem('mjökl'), 'Mjölk');
      expect(slips.correctItem('ekologisk kycklign'), 'Ekologisk kyckling');
    });

    test('changes the slipped word, not the same letters in a longer one', () {
      final own = NameSlip(known: _known, own: const ['kycklignfond']);
      expect(
        own.correctItem('kycklignfond och kycklign'),
        'Kycklignfond och kyckling',
      );
    });

    test('leaves names that say what a food is free of or made of', () {
      for (final name in const [
        'laktosfri mjölk',
        'havremjölk',
        'sojamjölk',
        'smör- och rapsolja',
        'glutenfritt mjöl',
      ]) {
        expect(slips.correctItem(name), isNull, reason: name);
      }
      expect(slips.correctItem('laktosfri mjökl'), 'Laktosfri mjölk');
    });
  });

  group('wordIn', () {
    test('finds the slip in a recipe row, as it was written', () {
      expect(slips.wordIn('2 dl Mjökl, ljummen'), (
        at: 5,
        typed: 'Mjökl',
        name: 'mjölk',
      ));
    });

    test('answers for one slip only', () {
      expect(slips.wordIn('mjökl och kycklign'), isNull);
      expect(slips.wordIn('2 dl mjölk'), isNull);
    });
  });
}
