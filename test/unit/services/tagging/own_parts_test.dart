import 'package:butlery/services/tagging/own_parts.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('a food has the parts it grows with', () {
    for (final (food, part) in [
      ('lax', 'skinn'),
      ('laxbitar', 'skinnet'),
      ('kycklinglår', 'ben'),
      ('salmon', 'bones'),
      ('fläsksida', 'svål'),
      ('torsk', 'fjäll'),
      ('räkor', 'huvud'),
      ('kräftor', 'stjärtar'),
      ('kotletter', 'fettkappa'),
      ('räkor', 'skal'),
      ('ägg', 'skal'),
      ('valnötter', 'skal'),
      ('potatisar', 'skal'),
      ('citron', 'peel'),
      ('mussels', 'shells'),
      ('eggs', 'shells'),
      ('oliver', 'kärnor'),
      ('aprikoser', 'kärnorna'),
      ('avokado', 'kärna'),
      ('äpplen', 'kärnhus'),
      ('cherries', 'pits'),
      ('morötter', 'blast'),
      ('dill', 'blommor'),
      ('tomater', 'kvist'),
      ('kikärtor', 'spad'),
      ('tonfisk', 'spad'),
    ]) {
      test('"$food" has "$part"', () => expect(OwnParts.has(food, part), true));
    }
  });

  group('the same word beside another food is something else', () {
    for (final (food, part) in [
      ('knäckebröd', 'kärnor'),
      ('granola', 'kärnor'),
      ('choklad', 'kärna'),
      ('aprikosbröd', 'kärnor'),
      ('kycklingpaj', 'skinn'),
      ('potatis', 'kärnor'),
      ('kyckling', 'kärnor'),
      ('kyckling', 'svål'),
      ('kyckling', 'fjäll'),
      ('smörgås', 'fett'),
      ('taco', 'shells'),
      ('pasta', 'shells'),
      ('potatis', 'shells'),
      ('kex', 'skal'),
      ('pasta', 'blad'),
      ('lax', 'blad'),
      ('soppa', 'spad'),
      ('frukt', 'juice'),
      ('oliver', 'skinn'),
      ('oliver', 'huvud'),
      ('bröd', 'fett'),
      ('', 'kärnor'),
      ('oliver', 'pesto'),
    ]) {
      test(
        '"$food" has no "$part"',
        () => expect(OwnParts.has(food, part), false),
      );
    }
  });

  test('a part is a whole word', () {
    final words = RegExp(OwnParts.words);
    expect(words.hasMatch('med kärnor'), isTrue);
    expect(words.hasMatch('pumpakärnor'), isFalse);
    expect(words.hasMatch('kärnoricka'), isFalse);
  });
}
