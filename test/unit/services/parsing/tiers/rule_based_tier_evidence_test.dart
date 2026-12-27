/// BUT-2629: a web page whose lines happen to fill both the ingredients and
/// the steps is still no recipe when nothing on it is food. The text sources
/// are not web pages and keep their own rules.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/parsing/parse_metadata.dart';
import 'package:butlery/services/parsing/parsers/swedish_line_classifier.dart';
import 'package:butlery/services/parsing/tiers/parsing_context.dart';
import 'package:butlery/services/parsing/tiers/rule_based_tier.dart';

const _page = '''
Ingredienser
Samhälle
Ekonomi
Väder

Gör så här
Ta kontakt med din bank om du har blivit lurad av en okänd säljare.
Lägg på luren direkt om någon ber om din kod.
''';

ParsingContext _context(ImportSource source) => source == ImportSource.url
    ? ParsingContext.fromUrl(
        url: 'https://nyheter.example/bedragare',
        htmlContent: _page,
        userId: 'u',
        parserVersion: '2.0.0',
      )
    : ParsingContext.fromText(
        text: _page,
        source: source,
        userId: 'u',
        parserVersion: '2.0.0',
      );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a web page with rows and steps but no food gives no recipe', () async {
    final tier = RuleBasedTier(getFeatureFlags: () => null);
    final structure = SwedishLineClassifier.instance.parseStructure(_page);
    expect(structure.ingredients, isNotEmpty);
    expect(structure.instructions, isNotEmpty);

    final fromUrl = await tier.parse(_context(ImportSource.url));
    final fromText = await tier.parse(_context(ImportSource.text));

    expect(fromUrl.success, isFalse);
    expect(fromUrl.recipe, isNull);
    expect(fromText.recipe, isNotNull);
  });

  test('a step number in a box of its own is no step', () {
    final steps = RuleBasedTier(
      getFeatureFlags: () => null,
    ).parseInstructionLines(['1', 'Koka linserna.', '2.', '3. Servera.']);

    expect(steps.value, ['Koka linserna.', 'Servera.']);
  });
}
