import 'package:butlery/services/menu/parser/sentence_ends.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const marked = {
    // typed: (as the parser has rewritten it, with the ends put back)
    'För 8. Soy free': ('för 8 soy free', 'för 8. soy free'),
    'För 8!\nTacos': ('för 8 tacos', 'för 8. tacos'),
    'För 8.tacos': ('för 8 tacos', 'för 8. tacos'),
    'För ca. 8. Tacos': ('för ca 8 tacos', 'för ca 8. tacos'),
    'För 8 pers. på lördag': ('för 8 pers på lördag', 'för 8 pers på lördag'),
    'T.ex. tacos': ('t ex tacos', 't ex tacos'),
    'För 3.5 kg': ('för 3 5 kg', 'för 3·5 kg'),
    'Till 18.30 tacos': ('till 18 30 tacos', 'till 18·30 tacos'),
    'Vi är 10.2 middagar': ('vi är 10 2 middagar', 'vi är 10. 2 middagar'),
    'Vi är 10.20 min': ('vi är 10 20 min', 'vi är 10. 20 min'),
    'För\n8 personer\ntacos': (
      'för 8 personer tacos',
      'för 8 personer. tacos',
    ),
    'Tacos.': ('tacos', 'tacos'),
    '3 vuxna\noch 2\nbarn': ('3 vuxna och 2 barn', '3 vuxna och 2 barn'),
    // A word was taken away or put in beside the end.
    'För 8. Alltså tacos': ('för 8 tacos', 'för 8. tacos'),
    'För 8 alltså. Tacos': ('för 8 tacos', 'för 8. tacos'),
    'Kan du ta 8. Fisk nej tack. 8': (
      'ta 8 utan fisk 8',
      'ta 8. utan fisk. 8',
    ),
  };
  marked.forEach((typed, texts) {
    final (read, withEnds) = texts;
    test(typed.replaceAll('\n', r'\n'), () {
      expect(withSentenceEnds(read, typed), withEnds);
    });
  });
}
