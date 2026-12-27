/// The lines of a web page as the AI is given them (BUT-2609): the numbers in
/// its answer point at these, so what counts as a line may not drift.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:html/parser.dart' as html;

import 'package:butlery/services/parsing/page_lines.dart';

List<String> _lines(String body) => pageTextLines(
  html.parse('<html><head><title>T</title></head>$body</html>'),
);

void main() {
  test('one line per box and per line break, words in a row kept together', () {
    expect(
      _lines(
        '<body><h1>Plättar</h1><ul><li><b>3</b> <i>ägg</i></li>'
        '<li>6&nbsp;dl\n  mjölk</li></ul><p>Vispa.<br>Stek.</p></body>',
      ),
      ['Plättar', '3 ägg', '6 dl mjölk', 'Vispa.', 'Stek.'],
    );
  });

  test('the cells of a table row are one line with a space between', () {
    expect(
      _lines('<body><table><tr><td>3 dl</td><td>mjöl</td></tr></table></body>'),
      ['3 dl mjöl'],
    );
  });

  test('scripts, styles and hidden boxes are no text, an invisible mark in a '
      'word is no letter', () {
    expect(
      _lines(
        '<body><script>var a = 1;</script><style>p{}</style>'
        '<noscript>Slå på skript</noscript><!-- en kommentar -->'
        '<div style="display: none">Kakor</div><p>vispgräd&shy;de</p></body>',
      ),
      ['vispgrädde'],
    );
  });

  test('an empty page has no lines', () {
    expect(_lines('<body></body>'), isEmpty);
  });
}
