// BUT-2794 Part 2: Swedish base foods + in-memory free-text fallback,
// explicit time vs "snabba" collision, and two-day wishes.
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/parser/food_search_terms.dart';
import 'package:butlery/services/menu/parser/menu_constraint_parser.dart';
import 'package:butlery/services/menu_service.dart';
import 'package:butlery/services/search/denied_food.dart';
import 'package:butlery/services/search/plain_wish.dart';
import 'package:butlery/services/search/wish_text.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../infrastructure/factories/recipe_factory.dart';

Recipe _recipe({
  required String id,
  required String title,
  List<String> ingredients = const [],
  List<String> tags = const [],
  int? timeMinutes,
}) {
  final base = RecipeFactory.build(
    id: id,
    title: title,
    mealType: 'Middag',
    ingredients: ingredients,
    timeMinutes: timeMinutes,
  );
  return Recipe(
    core: base.core.copyWith(
      tagResult: TagResult(
        tags: tags.toSet(),
        allergenStatus: const {},
        dietaryStatus: const {},
        coverage: 1.0,
        generatedAt: DateTime(2026, 12, 1),
      ),
    ),
    type: base.type,
  );
}

void main() {
  final lex = CodeLexiconProvider.lexicon;

  group('Swedish base foods & free-text fallback (BUT-2794)', () {
    test('tagged base foods map to real recipe tags with no unread words', () {
      const expected = {
        'lax': 'lax',
        'torsk': 'torsk',
        'räkor': 'räkor',
        'skaldjur': 'skaldjur',
        'nötkött': 'nötkött',
        'fläsk': 'fläskkött',
        'lamm': 'lamm',
        'tofu': 'tofu',
        'fläskkött': 'fläskkött',
        'nudlar': 'noodle-dish',
        'ris': 'rice-dish',
        'potatis': 'potato-dish',
        'curry': 'curry',
        'omelett': 'omelett',
        'våfflor': 'våffla',
      };
      expected.forEach((word, tag) {
        final r = MenuConstraintParser.parse('något med $word', lex);
        expect(r.trace.notUnderstood, isEmpty, reason: word);
        expect(r.trace.allergyDoubts, isEmpty, reason: word);
        final tags = r.slotRequests
            .expand((s) => s.subRequests)
            .expand((c) => c.requiredTags)
            .toSet();
        expect(tags, contains(tag), reason: word);
      });
    });

    test('tagless food words map to in-memory searchTerms', () {
      for (final (word, expectedStem) in [
        ('köttfärs', 'köttfärs'),
        ('korv', 'korv'),
        ('halloumi', 'halloumi'),
        ('kikärtor', 'kikärt'),
        ('avokado', 'avokado'),
        ('blomkål', 'blomkål'),
        ('sötpotatis', 'sötpotatis'),
        ('sparris', 'sparris'),
        ('zucchini', 'zucchini'),
        ('aubergine', 'aubergine'),
      ]) {
        final r = MenuConstraintParser.parse('något med $word', lex);
        expect(r.trace.notUnderstood, isEmpty, reason: word);
        expect(r.trace.allergyDoubts, isEmpty, reason: word);
        final terms = r.slotRequests
            .expand((s) => s.subRequests)
            .expand((c) => c.searchTerms)
            .toSet();
        expect(terms, contains(expectedStem), reason: word);
      }
    });

    test('recipeMatchesSearchTerm matches title and ingredients only', () {
      final halloumi = _recipe(
        id: '1',
        title: 'Ugnsrostade grönsaker',
        ingredients: ['200 g halloumi', '1 paprika'],
      );
      final kottfars = _recipe(
        id: '2',
        title: 'Krämig köttfärssås',
        ingredients: ['400 g blandfärs', '1 burk krossade tomater'],
      );
      final pasta = _recipe(
        id: '3',
        title: 'Tomatpasta',
        ingredients: ['400 g pasta', '1 burk krossade tomater'],
      );

      expect(recipeMatchesSearchTerm(halloumi, 'halloumi'), isTrue);
      expect(recipeMatchesSearchTerm(pasta, 'halloumi'), isFalse);
      expect(recipeMatchesSearchTerm(kottfars, 'köttfärs'), isTrue);
      expect(recipeMatchesSearchTerm(pasta, 'köttfärs'), isFalse);
    });

    test('MenuService picks matching recipe for searchTerms', () async {
      final service = MenuService(
        lexiconProvider: const CodeLexiconProvider(),
      );
      final recipes = [
        _recipe(
          id: 'pasta',
          title: 'Tomatpasta',
          ingredients: ['400 g pasta'],
        ),
        _recipe(
          id: 'halloumi',
          title: 'Stekt halloumi med sallad',
          ingredients: ['200 g halloumi'],
        ),
        _recipe(
          id: 'korv',
          title: 'Korv Stroganoff',
          ingredients: ['400 g falukorv'],
        ),
      ];

      final halloumiMenu = await service.generateMenuFromPrompt(
        'en middag med halloumi',
        recipes,
      );
      expect(
        halloumiMenu['middag']?.map((r) => r.id).toList(),
        ['halloumi'],
      );

      final korvMenu = await service.generateMenuFromPrompt(
        'något med korv',
        recipes,
      );
      expect(korvMenu['middag']?.map((r) => r.id).toList(), ['korv']);
    });

    test(
      'nonsense words stay in notUnderstood and never become searchTerms',
      () {
        final r = MenuConstraintParser.parse('något med xyzflorb', lex);
        expect(r.trace.notUnderstood, isNotEmpty);
        final terms = r.slotRequests
            .expand((s) => s.subRequests)
            .expand((c) => c.searchTerms)
            .toSet();
        expect(terms, isEmpty);
      },
    );
  });

  group('Speed word vs explicit time limit (BUT-2794)', () {
    test('"5 snabba middagar under 45 min" uses 45 min without snabblagat', () {
      final r = MenuConstraintParser.parse(
        '5 snabba middagar under 45 min',
        lex,
      );
      expect(r.trace.notUnderstood, isEmpty);
      final sub = r.slotRequests.single.subRequests.single;
      expect(sub.count, 5);
      expect(sub.maxTimeMinutes, 45);
      expect(sub.requiredTags, isNot(contains('snabblagat')));
    });

    test(
      '"5 snabba middagar max 30 minuter" uses 30 min without snabblagat',
      () {
        final r = MenuConstraintParser.parse(
          '5 snabba middagar max 30 minuter',
          lex,
        );
        expect(r.trace.notUnderstood, isEmpty);
        final sub = r.slotRequests.single.subRequests.single;
        expect(sub.count, 5);
        expect(sub.maxTimeMinutes, 30);
        expect(sub.requiredTags, isNot(contains('snabblagat')));
      },
    );

    test('standalone "snabba middagar" keeps max 30 min behavior', () {
      final r = MenuConstraintParser.parse('snabba middagar', lex);
      expect(r.trace.notUnderstood, isEmpty);
      expect(r.weekMaxTimeMinutes, 30);
    });

    test('"snabba middagar under 45 min" (no count) keeps 45 min', () {
      final r = MenuConstraintParser.parse('snabba middagar under 45 min', lex);
      expect(r.trace.notUnderstood, isEmpty);
      expect(r.weekMaxTimeMinutes, 45);
      expect(
        r.trace.understood.any((e) => e.label == 'snabba (max 30 min)'),
        isFalse,
      );
    });

    test('day-first pin and week-wide diet respect searchTerms & meat', () {
      final mon = MenuConstraintParser.parse('måndag halloumi', lex);
      expect(mon.dayPins.single.weekdayIndex, 1);
      expect(mon.dayPins.single.constraint.searchTerms, {'halloumi'});
      expect(mon.trace.notUnderstood, isEmpty);

      final veg = MenuConstraintParser.parse('halloumi vegetariskt', lex);
      expect(veg.trace.notUnderstood, isEmpty);
      expect(
        veg.slotRequests
            .expand((s) => s.subRequests)
            .expand((c) => c.searchTerms),
        contains('halloumi'),
      );

      final pork = MenuConstraintParser.parse(
        'fläskkött och vegetariskt',
        lex,
      );
      expect(pork.globalDietaryRequire, isEmpty);
      expect(pork.trace.notUnderstood, isEmpty);
    });

    test(
      'MenuService returns 35-min recipe for "snabba middagar under 45 min"',
      () async {
        final service = MenuService(
          lexiconProvider: const CodeLexiconProvider(),
        );
        final recipes = [
          _recipe(
            id: 'min35',
            title: 'Pasta 35',
            timeMinutes: 35,
            tags: const ['under-45-min'],
          ),
          _recipe(
            id: 'min60',
            title: 'Långkok 60',
            timeMinutes: 60,
            tags: const ['under-60-min'],
          ),
        ];
        final menu = await service.generateMenuFromPrompt(
          '1 snabb middag under 45 min',
          recipes,
        );
        expect(menu['middag']?.map((r) => r.id).toList(), ['min35']);
      },
    );
  });

  group('Two-day wishes (BUT-2794)', () {
    test('"en soppa på måndag och något med lax på torsdag"', () {
      final r = MenuConstraintParser.parse(
        'en soppa på måndag och något med lax på torsdag',
        lex,
      );
      expect(r.trace.notUnderstood, isEmpty);
      expect(r.trace.allergyDoubts, isEmpty);
      final byDay = {for (final p in r.dayPins) p.weekdayIndex: p};
      expect(byDay[1]?.constraint.requiredTags, {'soppa'});
      expect(byDay[4]?.constraint.requiredTags, {'lax'});
    });

    test('"soppa på måndag och fisk på torsdag"', () {
      final r = MenuConstraintParser.parse(
        'soppa på måndag och fisk på torsdag',
        lex,
      );
      expect(r.trace.notUnderstood, isEmpty);
      expect(r.trace.allergyDoubts, isEmpty);
      final byDay = {for (final p in r.dayPins) p.weekdayIndex: p};
      expect(byDay[1]?.constraint.requiredTags, {'soppa'});
      expect(byDay[4]?.constraint.requiredTags, {'fisk'});
    });

    test('"en soppa på måndag och något med halloumi på torsdag"', () {
      final r = MenuConstraintParser.parse(
        'en soppa på måndag och något med halloumi på torsdag',
        lex,
      );
      expect(r.trace.notUnderstood, isEmpty);
      expect(r.trace.allergyDoubts, isEmpty);
      final byDay = {for (final p in r.dayPins) p.weekdayIndex: p};
      expect(byDay[1]?.constraint.requiredTags, {'soppa'});
      expect(byDay[4]?.constraint.searchTerms, {'halloumi'});
    });

    test('negated allergen before lax still blocks pinning lax', () {
      final r = MenuConstraintParser.parse(
        'allergisk mot fisk, lax på fredag',
        lex,
      );
      expect(r.globalAllergenAvoid, contains('fisk'));
      expect(
        r.dayPins.where((p) => p.constraint.requiredTags.contains('lax')),
        isEmpty,
      );
    });

    test('no foodSearchTerms entry is a risk food or named allergen', () {
      final nouns = DeniedFood.allergenNouns(lex);
      final bad = <String>[
        for (final key in foodSearchTerms.keys)
          if (PlainWish.isRiskFood(WishText.fold(key), nouns) ||
              DeniedFood.allergenNamed(WishText.fold(key), nouns) != null)
            key,
      ];
      expect(bad, isEmpty);
      expect(
        MenuConstraintParser.parse('paella utgår', lex).trace.allergyDoubts,
        isNotEmpty,
      );
      expect(
        MenuConstraintParser.parse(
          'pesto, nötallergi',
          lex,
        ).trace.allergyDoubts,
        isNotEmpty,
      );
      expect(
        MenuConstraintParser.parse(
          'köttbullar och vegetariskt',
          lex,
        ).globalDietaryRequire,
        isEmpty,
      );
    });
  });
}
