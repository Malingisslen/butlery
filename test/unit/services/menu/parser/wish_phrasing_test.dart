import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/menu/parser/menu_constraint_parser.dart';
import 'package:butlery/services/menu/parser/wish_phrasing.dart';
import 'package:butlery/services/menu/parser/wish_vocabulary.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Lexicon lexicon;
  setUpAll(() async => lexicon = await const CodeLexiconProvider().load());

  ParsedMenuRequest parse(String s) => MenuConstraintParser.parse(s, lexicon);
  int? time(ParsedMenuRequest r) => r.slotRequests
      .expand((s) => s.subRequests)
      .map((c) => c.maxTimeMinutes)
      .whereType<int>()
      .fold<int?>(null, (a, b) => a == null || b < a ? b : a);

  group('time phrases all become "max N min"', () {
    const cases = {
      '5 middagar under 30 minuter': 30,
      '5 middagar max en halvtimme': 30,
      '5 middagar max en timme': 60,
      '5 middagar max två timmar': 120,
      '5 middagar inte mer än 45 min': 45,
      '4 middagar som går på en kvart': 15,
      '4 middagar på 20 minuter': 20,
      '3 middagar tar max 25 min': 25,
    };
    cases.forEach((wish, minutes) {
      test(wish, () => expect(time(parse(wish)), minutes));
    });

    test('a time phrase leaves no stray word behind', () {
      expect(parse('middagar på 20 minuter').trace.notUnderstood, isEmpty);
    });
  });

  group('framing words around an allergy', () {
    test('who is allergic does not hide the allergen', () {
      for (final wish in [
        'jag är allergisk mot soja',
        'min dotter är nötallergiker',
        'vi tål inte gluten',
        'vi äter inte fläsk',
      ]) {
        final r = parse(wish);
        expect(r.globalAllergenAvoid, isNotEmpty, reason: wish);
        expect(r.trace.notUnderstood, isEmpty, reason: wish);
      }
    });

    test('"mer" is only dropped when it carries no meaning of its own', () {
      expect(rewriteWishPhrasing('inte mer än 45 min', lexicon), 'max 45 min');
      expect(rewriteWishPhrasing('mer vegetariskt', lexicon), 'vegetariskt');
    });

    test('a negation is never rewritten away', () {
      final out = rewriteWishPhrasing('inga nötter och inte mer fisk', lexicon);
      expect(out, contains('inga nötter'));
      expect(out, contains('inte'));
      expect(out, contains('fisk'));
    });

    test('"inte mer än 45 min" is a time, "inte mer nötter" an allergy', () {
      expect(rewriteWishPhrasing('inte mer nötter', lexicon), 'inte nötter');
      final r = parse('5 middagar, inte mer än 45 min, inte mer nötter');
      expect(time(r), 45);
      expect(r.globalAllergenAvoid, {'nötter'});
      expect(r.trace.notUnderstood, isEmpty);
    });

    // Every allergen word of the lexicon, inside every framing the rules
    // strip, comes out with the word and its negation where they were.
    test('framing rules keep every allergen word and its negation', () {
      const framings = [
        ('utan', 'utan {w}'),
        ('inte', 'inte mer {w}'),
        ('inte', 'inte mycket {w}'),
        ('tål inte', 'vi tål inte {w}'),
        ('tål inte', 'jag tål inte något {w}'),
        ('inte', 'vi äter inte {w}'),
        ('inga', 'inga {w} tack'),
        ('ingen', 'ingen {w} den här veckan'),
        ('utan', 'under 30 minuter utan {w}'),
        ('utan', 'som går att frysa, utan {w}'),
        ('utan', 'inte för starkt, utan {w}'),
      ];
      final words = {
        ...lexicon.of(LexiconCategory.allergenNounStems).keys,
        ...lexicon.of(LexiconCategory.allergenFreeStems).keys,
      };
      for (final w in words) {
        for (final (negation, framing) in framings) {
          final wish = framing.replaceAll('{w}', w);
          final out = rewriteWishPhrasing(wish, lexicon);
          expect(
            RegExp('(?<![a-zåäö])$negation $w(?![a-zåäö])').hasMatch(out),
            isTrue,
            reason: '"$wish" became "$out"',
          );
        }
      }
    });

    test('"-fri mat" keeps the -fri word', () {
      for (final w in lexicon.of(LexiconCategory.allergenFreeStems).keys) {
        expect(rewriteWishPhrasing('$w mat', lexicon), w);
      }
    });
  });

  group('count in front of the meal word', () {
    test('"vegetariskt 4 middagar" is four dinners', () {
      final r = parse('vegetariskt 4 middagar');
      expect(r.slotRequests.single.totalCount, 4);
      expect(r.slotRequests.single.subRequests.single.dietaryFree, {
        'vegetarisk',
      });
    });

    test('"kyckling två gånger" is two dinners with chicken', () {
      final r = parse('kyckling två gånger');
      expect(r.slotRequests.single.totalCount, 2);
      expect(r.slotRequests.single.subRequests.single.requiredTags, {
        'kyckling',
      });
    });

    test('a negation in front keeps "X två gånger" as written', () {
      expect(
        rewriteWishPhrasing('ingen fisk två gånger', lexicon),
        'ingen fisk två gånger',
      );
      for (final wish in [
        'ingen fisk två gånger',
        'inte fisk två gånger',
        'vi vill inte ha fisk två gånger',
      ]) {
        final r = parse(wish);
        expect(r.globalAllergenAvoid, contains('fisk'), reason: wish);
        for (final sub in r.slotRequests.expand((s) => s.subRequests)) {
          expect(sub.requiredTags, isNot(contains('fisk')), reason: wish);
        }
      }
    });

    test('a subdivision keeps its own counts', () {
      final r = parse('4 middagar, varav 2 vegetariska');
      expect(r.slotRequests.single.totalCount, 4);
    });
  });

  group('adjective forms by rule', () {
    test('neuter and plural come from the base', () {
      expect(adjectiveForms('enkel'), {'enkla', 'enkelt'});
      expect(adjectiveForms('billig'), {'billiga', 'billigt'});
      expect(adjectiveForms('lättlagad'), {'lättlagade', 'lättlagat'});
      expect(adjectiveForms('mild'), {'milda', 'milt'});
    });

    test('a form reads like its base', () {
      for (final w in ['enkelt', 'enkla', 'billigt', 'milt', 'asiatiska']) {
        expect(parse('3 middagar $w').trace.notUnderstood, isEmpty, reason: w);
      }
    });
  });
}
