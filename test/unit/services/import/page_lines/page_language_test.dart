/// Which pages the page-line question is asked about (BUT-2609): Swedish and
/// English ones. Every other language is read as before.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:html/parser.dart' as html_parser;

import 'package:butlery/services/import/page_lines/page_language.dart';

const _swedish =
    'Det här är en kaka som vi bakar när det regnar och alla är hemma. Blanda '
    'smör och socker och rör ner äggen ett i taget. Häll smeten i en form som '
    'du har smort och låt kakan stå i ugnen tills den är gyllene. Ta ut den '
    'från ugnen och låt den svalna innan du skär upp den. Kakan går bra att '
    'frysa och den är minst lika god dagen efter. Servera den med grädde till '
    'kaffet, och spara några bitar till frukosten om det blir någon kvar.';

const _english =
    'This is the cake we bake when it rains and everybody is at home. Beat the '
    'butter and sugar and stir in the eggs one at a time. Pour the batter into '
    'a tin that you have greased and bake until the top is golden. Take it out '
    'from the oven and let it cool before you cut it. The cake freezes well '
    'and is just as good the day after. Serve it with cream, and save a slice '
    'for your breakfast if there is any left over once the guests have gone.';

const _norwegian =
    'Dette er kaken vi baker når det regner og alle er hjemme. Bland smør og '
    'sukker og rør inn eggene ett om gangen. Hell røren i en form som du har '
    'smurt og la kaken stå i ovnen til den er gyllen. Ta den ut av ovnen og la '
    'den avkjøle seg før du skjærer den opp. Kaken kan fint fryses og den er '
    'minst like god dagen etter. Server den med fløte til kaffen, og spar noen '
    'biter til frokosten hvis det blir noe igjen av den når gjestene har gått.';

const _german =
    'Das ist der Kuchen, den wir backen, wenn es regnet und alle zu Hause '
    'sind. Butter und Zucker verrühren und die Eier einzeln dazugeben. Den '
    'Teig in eine gefettete Form geben und backen, bis er goldbraun ist. Den '
    'Kuchen aus dem Ofen nehmen und abkühlen lassen, bevor man ihn schneidet. '
    'Er lässt sich gut einfrieren und schmeckt am nächsten Tag genauso gut. '
    'Mit Sahne zum Kaffee servieren und ein paar Stücke für das Frühstück '
    'aufheben, falls nach dem Besuch der Gäste noch etwas übrig ist.';

const _dutch =
    'Dit is de taart die we bakken als het regent en iedereen thuis is. Klop '
    'de boter en de suiker en roer de eieren er een voor een door. Giet het '
    'beslag in een vorm die je hebt ingevet en bak tot de bovenkant goudbruin '
    'is. Haal de taart uit de oven en laat hem afkoelen voordat je hem '
    'aansnijdt. De taart kan goed in de vriezer en is de dag erna net zo '
    'lekker. Serveer met room bij de koffie, en bewaar een paar stukken voor '
    'het ontbijt als er nog iets over is van gisteren.';

bool _read(String text, {String? lang}) => PageLanguage.isSwedishOrEnglish(
  html_parser.parse('<html${lang == null ? '' : ' lang="$lang"'}></html>'),
  [text],
);

void main() {
  test('Swedish and English pages, whatever the theme says', () {
    for (final text in [_swedish, _english]) {
      for (final lang in [null, 'sv-SE', 'en', 'de']) {
        expect(_read(text, lang: lang), isTrue, reason: '$lang');
      }
    }
  });

  test('no other language, whatever the theme says', () {
    for (final text in [_norwegian, _german, _dutch]) {
      for (final lang in [null, 'nb', 'en-US']) {
        expect(_read(text, lang: lang), isFalse, reason: '$lang $text');
      }
    }
  });

  test('too little text: what the page says of itself, else yes', () {
    const rows = '2 ägg 3 dl mjölk 1 krm salt';

    expect(_read(rows), isTrue);
    expect(_read(rows, lang: 'sv'), isTrue);
    expect(_read(rows, lang: 'fi'), isFalse);
  });
}
