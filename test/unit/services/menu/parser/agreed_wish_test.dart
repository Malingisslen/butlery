// What a yes to "Menade du utan nötter?" adds to the wish: a last line of its
// own that every reader of the text takes off and keeps to (BUT-2750).
import 'package:butlery/models/menu/menu_wish.dart';
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/services/menu/parser/agreed_wish.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/menu/parser/menu_constraint_parser.dart';
import 'package:butlery/services/menu/week_wishes.dart';
import 'package:butlery/widgets/menu/allergy_doubt_dialog.dart';
import 'package:flutter_test/flutter_test.dart';

final _lexicon = CodeLexiconProvider.lexicon;

ParsedMenuRequest _parse(String wish) =>
    MenuConstraintParser.parse(wish, _lexicon);

void main() {
  const typed = 'nötter allergi och tacos på tisdag';
  final answered = const AgreedWish(typed).and(allergen: 'nötter').text;

  test('every allergen and diet the app may suggest can stand in the line', () {
    final keys = {
      ..._lexicon.of(LexiconCategory.allergenNounStems).values,
      ..._lexicon.of(LexiconCategory.allergenFreeStems).values,
    };
    var wish = const AgreedWish(typed);
    for (final key in keys) {
      wish = wish.and(allergen: key);
    }
    expect(AgreedWish.of(wish.text, _lexicon).typed, typed);
    expect(_parse(wish.text).globalAllergenAvoid, keys);
  });

  test('the line survives the saved wish and the week it was made for', () {
    final saved = MenuWishes.add(const [], '$answered  ', id: 'a')!.single;
    final stored = MenuWish.fromFirestore(saved.toFirestore())!;
    expect(stored.text, answered);
    final read = _parse(stored.text);
    expect(read.globalAllergenAvoid, {'nötter'});
    expect(read.dayPins.single.weekdayIndex, DateTime.tuesday);
    expect(read.trace.allergyDoubts, isEmpty);
    expect(read.rawPrompt, answered);
  });

  test('a dish swapped into the week later is held to it', () async {
    final week = await WeekWishes.read([answered], () async => null);
    expect(week.requests.single.globalAllergenAvoid, {'nötter'});
  });

  test('a wish cut in the line asks again', () {
    for (var end = typed.length; end < answered.length; end++) {
      final read = _parse(answered.substring(0, end));
      expect(
        read.globalAllergenAvoid.contains('nötter') ||
            read.trace.allergyDoubts.any(
              (d) => d.suggestedAllergen == 'nötter',
            ),
        isTrue,
        reason: answered.substring(0, end),
      );
    }
  });

  test(
    'a line with anything but allergens and diets is read as part of the wish',
    () {
      for (final line in [
        'Tillägg: utan nötter, svamp',
        'Tillägg: utan nötter och tacos på tisdag',
        'Tillägg: ',
        'Tillägg: tacos, utan nötter',
      ]) {
        final wish = AgreedWish.of('5 middagar\n$line', _lexicon);
        expect(wish.typed, '5 middagar\n$line');
        expect(wish.allergens, isEmpty);
        expect(wish.diets, isEmpty);
      }
      expect(
        _parse('5 middagar\nTillägg: utan nötter, svamp').globalAllergenAvoid,
        {'nötter'},
      );
    },
  );

  test('a line changed by hand is read as it now stands', () {
    expect(
      _parse('$typed\ntillägg: utan nötter och ägg.\n').globalAllergenAvoid,
      {'nötter', 'ägg'},
    );
    expect(
      _parse('$answered, och pasta på fredag').globalAllergenAvoid,
      contains('nötter'),
    );
  });

  test('a question about another food is still asked', () {
    final read = _parse(
      const AgreedWish(
        'nötter allergi, räkfritt',
      ).and(allergen: 'nötter').text,
    );
    expect(read.trace.allergyDoubts.map((d) => d.phrase), ['räkfritt']);
  });

  test('a diet a "utan" stood before is asked of the week, and every other '
      'demand stays', () {
    for (final (wish, avoid) in const [
      ('utan vegna, nötfritt', {'nötter'}),
      ('utan vegna, nötter', {'nötter'}),
      ('utan nötter, vegna och ägg', {'nötter', 'ägg'}),
      ('inte vegetarsikt, tacos på tisdag', <String>{}),
    ]) {
      final before = _parse(wish);
      final doubt = before.trace.allergyDoubts.single;
      final answered = rewriteWishForAllergen(wish, doubt);
      expect(answered, '$wish\nTillägg: ${doubt.suggestedDiet}');
      final read = _parse(answered);
      expect(read.globalDietaryRequire, hasLength(1), reason: wish);
      expect(read.globalAllergenAvoid, avoid, reason: wish);
      expect(read.dayPins.length, before.dayPins.length, reason: wish);
      expect(read.trace.allergyDoubts, isEmpty, reason: wish);
    }
  });

  test('a diet with no "utan" before it is put right where it stands', () {
    const wish = '3 vegna middagar och 2 med kött, nöttfri';
    var text = wish;
    for (final doubt in _parse(wish).trace.allergyDoubts) {
      text = rewriteWishForAllergen(text, doubt);
    }
    expect(
      text,
      '3 veganskt middagar och 2 med kött, nöttfri\nTillägg: utan nötter',
    );
    expect(_parse(text).globalDietaryRequire, isEmpty);
  });

  test('every diet word the app may suggest can stand in the line', () {
    final stems = _lexicon.of(LexiconCategory.dietaryStems);
    final suggested = {
      for (final key in stems.values) ...[
        key,
        if (key.endsWith('sk')) '${key}t',
      ],
      'pescetariskt',
      for (final word in stems.keys)
        if (word.endsWith('ska') || word.endsWith('skt')) word,
    };
    for (final diet in suggested) {
      final text = const AgreedWish(typed).and(diet: diet).text;
      expect(AgreedWish.of(text, _lexicon).diets, {diet});
    }
  });
}
