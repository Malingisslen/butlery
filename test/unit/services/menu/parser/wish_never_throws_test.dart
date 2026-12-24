// BUT-2554: a number too large to be a count made the reader throw, and in
// some shapes it was silently read as another number. No shape may do either.
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/menu/parser/menu_constraint_parser.dart';
import 'package:butlery/services/menu/parser/week_edit_reader.dart';
import 'package:flutter_test/flutter_test.dart';

const _huge = '99999999999999999999';

/// Every place a wish or a week edit can hold a number; N is replaced.
const _shapes = [
  'N',
  'N middagar',
  'N vegetariska middagar',
  'N-3 middagar',
  '3-N middagar',
  'N till 3 middagar',
  '3 till N middagar',
  '3 middagar, N luncher',
  '3 middagar varav N vegetariska',
  '3 middagar, gärna N vegetariska',
  '3 middagar, minst N vegetariska',
  'gärna N middagar',
  'minst N middagar',
  'N nötfria middagar',
  'N dagar',
  'N dagar vegetariskt',
  'vegetariskt N dagar',
  'kyckling N gånger',
  'N gånger kyckling',
  'baka bröd N dagar',
  'max N min',
  'under N minuter',
  'middag på N minuter',
  '5 middagar max N min',
  'under N kronor',
  'N kr',
  'middag för N kronor',
  'vi är N på fredag',
  'vi blir N personer på lördag',
  'N portioner',
  'middag för N personer',
  'pasta på fredag N min',
  'ingen middag på N',
  'utan N nötter',
  'matlåda N dagar',
  'fisk N gånger i veckan',
  'ta bort N',
  'ta bort N middagar',
  'ta bort tisdag N',
  'byt tisdag till N',
  'byt tisdag till N min',
  'byt tisdag till N kycklingar',
  'byt tisdag till något under N minuter',
  'vi blir N på tisdag',
  'byt tisdag till N, vi tål inte nötter',
  'byt tisdag till pasta, vi tål inte N',
  'byt tisdag till pasta. N. Inga nötter',
  'byt tisdag, N och vi tål inte nötter',
];

const _numbers = [
  _huge,
  '-$_huge',
  '$_huge,5',
  '$_huge.$_huge',
  '10000',
  '9223372036854775808',
  '0',
  '00000000000000000000003',
  '٣',
  '²',
  '½',
  '1e999',
  '',
];

void main() {
  late Lexicon lexicon;

  setUpAll(() async {
    lexicon = await const CodeLexiconProvider().load();
  });

  ParsedMenuRequest parse(String wish) =>
      MenuConstraintParser.parse(wish, lexicon);

  test('no shape of wish or week edit throws', () {
    final threw = <String>[];
    void run(String text) {
      for (final (name, read) in [
        ('wish', () => parse(text)),
        ('week edit', () => WeekEditReader.read(text, lexicon)),
      ]) {
        try {
          read();
        } catch (e) {
          threw.add('$name "$text": $e');
        }
      }
    }

    for (final shape in _shapes) {
      for (final number in _numbers) {
        run(shape.replaceAll('N', number));
        run('${shape.replaceAll('N', number)}, nötfritt');
        run('utan gluten och ${shape.replaceAll('N', number)}');
      }
    }
    for (final odd in const [
      '',
      '   ',
      ',',
      ',,, och , eller',
      'gärna',
      'helst, gärna, minst',
      'varav',
      'varav varav gärna minst',
      '3 middagar varav',
      '3 middagar, gärna',
      '3 middagar varav gärna',
      'gärna och helst',
      '- - -',
      r'([{*+?\',
      '🍝🍝 middagar',
      'ta bort',
      'byt',
      'byt tisdag till',
      'byt tisdag till gärna',
      'byt tisdag till, vi tål inte',
      'byt tisdag till pasta, utan',
      'byt tisdag, , inga',
      'byt tisdag till pasta (((inga nötter',
      'byt tisdag till och och för nötallergiker',
    ]) {
      run(odd);
    }
    run('3 middagar, ${'gärna ' * 200}pasta');
    run('pasta och ' * 300);
    run('byt tisdag till pasta${', vi tål inte' * 200} nötter');
    expect(threw, isEmpty);
  });

  test('a number too large to be a count is reported, never misread', () {
    for (final (wish, dishes) in const [
      ('$_huge middagar', 0),
      ('$_huge-3 middagar', 0),
      ('3-$_huge middagar', 0),
      ('$_huge vegetariska middagar', 0),
      ('3 middagar, $_huge luncher', 3),
      ('3 middagar varav $_huge vegetariska', 3),
      ('vegetariskt $_huge dagar', 1),
      ('baka bröd $_huge dagar', 0),
      ('max $_huge min', 0),
      ('5 middagar max $_huge min', 5),
    ]) {
      final parsed = parse(wish);
      expect(
        parsed.slotRequests.fold(0, (sum, slot) => sum + slot.totalCount),
        dishes,
        reason: wish,
      );
      expect(
        parsed.trace.notUnderstood.join(' '),
        contains(_huge),
        reason: '"$wish" must be shown as not understood',
      );
    }
  });

  test('an allergy beside an unreadable number is still kept or asked', () {
    for (final wish in const [
      '$_huge nötfria middagar',
      '$_huge middagar, nötfritt',
      '$_huge middagar utan nötter',
      '3 middagar varav $_huge nötfria',
    ]) {
      final parsed = parse(wish);
      final kept =
          parsed.globalAllergenAvoid.contains('nötter') ||
          (parsed.slotRequests.isNotEmpty &&
              parsed.slotRequests
                  .expand((slot) => slot.subRequests)
                  .every((dish) => dish.allergenFree.contains('nötter')));
      final asked = parsed.trace.allergyDoubts.any(
        (d) => d.suggestedAllergen == 'nötter',
      );
      expect(kept || asked, isTrue, reason: wish);
    }
  });
}
