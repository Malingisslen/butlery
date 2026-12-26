import 'package:butlery/services/import/recipe_title_picker.dart';
import 'package:flutter_test/flutter_test.dart';

// Intent: a photographed page names its recipe by the heading above the first
// ingredient, not by whatever line the camera caught first. Lines are from the
// stored corpus pages.
String? photo(List<String> lines) =>
    RecipeTitlePicker.pick(lines, photoPage: true);

void main() {
  test('the foot of the previous recipe above the title is skipped', () {
    expect(
      photo([
        'att avocadon inte mörknat). Krydda med tsk salt',
        'dl gräddfil eller naturell yoghutt och rör såsen slät.',
        'Kryddgårdssås',
        'Det här är kanske ingen vardagssås eftersom den är så pass fet.',
        'För 4 kan man ta:',
        '2 dl gräddfil',
      ]),
      'Kryddgårdssås',
    );
  });

  test('a title set on two lines reads as one', () {
    expect(
      photo([
        'Lämpliga tillbehör: Stekta ägg, saltgurka',
        'Nordtysk',
        'lapskojs',
        'Till 4 portioner behövs:',
        '1 kg potatis • 750 g fast fiskfilé',
      ]),
      'Nordtysk lapskojs',
    );
  });

  test('the heading under a page header is the title', () {
    expect(
      photo([
        'Potatis på flera sätt',
        'Buljongpotatis',
        'Till 4 portioner behövs:',
        '1 1/2 l vatten • 500 g oxbringa',
      ]),
      'Buljongpotatis',
    );
  });

  test('a part of the recipe does not beat the title above the intro', () {
    expect(
      photo([
        'Veganvänlig rödvinbärspaj',
        'I den här pajen har jag bytt ut smöret mot rapsolja för att blidka en vän.',
        'Smuldeg',
        '3 dl vetemjöl',
        '2 krm salt',
      ]),
      'Veganvänlig rödvinbärspaj',
    );
  });

  test(
    'a page that opens on its ingredients is named by the method heading',
    () {
      expect(
        photo([
          '4 PORTIONER',
          '1 gul lök',
          '1 vitlöksklyfta',
          'Puré och stomp',
          'Pumpapuré med chili',
          'Pumpapurén blir härligt sötsyrlig. Utmärkt till viltkött.',
          'Halvera och kärna ur pumpan.',
        ]),
        'Pumpapuré med chili',
      );
    },
  );

  test('pasted text keeps its first line as the title', () {
    expect(
      RecipeTitlePicker.pick([
        'Kaka',
        'Smör',
        '2 dl mjölk',
        'Gör så här',
      ], photoPage: false),
      isNull,
    );
  });

  test('a page with no heading above its ingredients gives no title', () {
    expect(
      photo(['löken i lite smör,', '2 dl mjölk', 'Blanda och grädda.']),
      isNull,
    );
  });

  test('card labels and social chrome above the facts are never the title', () {
    expect(
      photo([
        'Gillas av anna_k och andra',
        'Recept',
        'Tillagningstid',
        '15-20min',
        '4-5 portioner',
        '2 dl mjölk',
      ]),
      isNull,
    );
  });

  const yieldLine = 'Till 4 portioner behövs:';
  const intro =
      'Den här grytan lagar vi ofta när kvällarna blir mörka och kalla.';

  test('a title in small letters over the list is read whole', () {
    expect(
      photo(['kycklingsoppa', 'med avokado', yieldLine, '1 l vatten']),
      'Kycklingsoppa med avokado',
    );
  });

  test('a heading over running text names a page without amounts', () {
    expect(photo(['Rabarbersoppa', intro]), 'Rabarbersoppa');
  });

  test('a name beats the translation set under it', () {
    expect(
      photo([intro, 'Burgundisk gryta', 'Boeuf bourguignon', intro, yieldLine]),
      'Burgundisk gryta',
    );
  });

  test('the chapter at the top of a page is not taken for the name', () {
    expect(
      photo(['Soppor', 'Gulaschsoppa', intro, yieldLine]),
      'Gulaschsoppa',
    );
  });

  test('a picture reference or a base-recipe label is passed over', () {
    for (final label in ['Bild sidan 57', 'Grundrecept']) {
      expect(
        photo(['Rabarberkräm', label, yieldLine, '5 dl vatten']),
        'Rabarberkräm',
        reason: label,
      );
    }
  });

  test('an origin line belongs to the name under it', () {
    expect(
      photo(['Sachsiska', 'Kesokakor', 'Till 12 kakor behövs:']),
      'Sachsiska Kesokakor',
    );
  });

  test('a sentence piece gives no title', () {
    expect(
      photo(['Klicka smeten i smord och mjölad', yieldLine, '2 dl mjöl']),
      isNull,
    );
  });

  test('sentence pieces are told apart from names', () {
    for (final line in [
      'Klicka smeten i smord och mjölad',
      'En god och festlig tårta att bjuda',
      'för året. Ibland är potati-',
      'Kyckling med',
    ]) {
      expect(RecipeTitlePicker.isSentencePiece(line), isTrue, reason: line);
    }
    for (final line in ['Gulaschsoppa', 'Kyckling med lök', 'En god tårta']) {
      expect(RecipeTitlePicker.isSentencePiece(line), isFalse, reason: line);
    }
  });

  test('an amount with a half marks where the ingredients start', () {
    for (final row in ['vispgrädde ½ dl', 'vispgrädde 1½ dl']) {
      expect(photo(['Smörsås', row, 'salt']), 'Smörsås', reason: row);
    }
  });
}
