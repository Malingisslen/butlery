/// What a week's wish says about cooked and uncooked dishes (BUT-2537), and
/// that reading it never loses an allergen or a refused food.
library;

import 'package:butlery/models/menu/novelty_wish.dart';
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/menu/parser/menu_constraint_parser.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../fixtures/menu_wish_eval.dart';
import '../../../../fixtures/novelty_wish_facit.dart';

void main() {
  late Lexicon lex;
  setUpAll(() async => lex = await const CodeLexiconProvider().load());

  ParsedMenuRequest parse(String p) => MenuConstraintParser.parse(p, lex);
  int middagar(ParsedMenuRequest r) => r.slotRequests
      .where((s) => s.mealType == 'middag')
      .fold(0, (n, s) => n + s.totalCount);

  /// Kept out of every dish, whether the whole week or each dish carries it.
  Set<String> avoided(ParsedMenuRequest r) => {
    ...r.globalAllergenAvoid,
    ...[
          for (final slot in r.slotRequests)
            for (final dish in slot.subRequests) dish.allergenFree,
        ].fold<Set<String>?>(
          null,
          (all, one) => all?.intersection(one) ?? one,
        ) ??
        const {},
  };

  const safe = NoveltyWish(safeOnly: true);
  const readings = <String, NoveltyWish>{
    'säkra kort': safe,
    '5 middagar med säkra kort': safe,
    'inget nytt': safe,
    'inga nya rätter': safe,
    'beprövade rätter': safe,
    'rätter vi lagat förut': safe,
    'sånt vi brukar laga': safe,
    'gärna säkra kort och kyckling': safe,
    'något nytt': NoveltyWish(minFresh: 1),
    '5 middagar, högst en ny rätt': NoveltyWish(maxFresh: 1),
    'minst två nya': NoveltyWish(minFresh: 2),
    'två nya rätter': NoveltyWish(minFresh: 2, maxFresh: 2),
    'bara nytt': NoveltyWish(preferFresh: true),
    'rätter vi aldrig lagat': NoveltyWish(preferFresh: true),
    '5 middagar våra favoriter': NoveltyWish(favourites: true),
    'de senaste rätterna': NoveltyWish(recentCooked: true),
    '5 middagar varav 3 säkra kort': NoveltyWish(safeOnly: true, safeCount: 3),
    'det säkra': NoveltyWish(safeOnly: true),
    'trygga rätter': NoveltyWish(safeOnly: true),
    'recept vi redan provat': NoveltyWish(safeOnly: true),
    'älsklingsrätter': NoveltyWish(favourites: true),
    'inte mer än två okända rätter': NoveltyWish(maxFresh: 2),
    '4 middagar varav 2 oprövade': NoveltyWish(minFresh: 2, maxFresh: 2),
    'tre vi aldrig smakat': NoveltyWish(minFresh: 3, maxFresh: 3),
    // Not about cooked or uncooked dishes at all.
    'senaste tiden har vi mest gjort pasta': NoveltyWish.none,
    'middag till nytt år': NoveltyWish.none,
    'recept jag inte lagat på länge': NoveltyWish.none,
    'inga säkra kort': NoveltyWish.none,
    'förutom favoriter': NoveltyWish.none,
  };
  for (final MapEntry(key: text, value: wish) in readings.entries) {
    test('"$text"', () {
      final read = parse(text);
      expect(noveltyFields(read.novelty), noveltyFields(wish));
      if (!wish.isNone) {
        expect(read.trace.notUnderstood, isEmpty);
        expect(
          read.trace.understood.map((t) => t.category),
          contains(TraceCategory.novelty),
        );
      }
    });
  }

  test('a number before the words is a number of middagar', () {
    expect(middagar(parse('5 säkra kort')), 5);
    expect(middagar(parse('3 säkra kort och 2 nya rätter')), 5);
    expect(middagar(parse('5 middagar varav 3 säkra kort')), 5);
    final both = parse('2 luncher och 3 säkra kort');
    expect(middagar(both), 3);
    expect(
      both.slotRequests.firstWhere((s) => s.mealType == 'lunch').totalCount,
      2,
    );
  });

  test('no order of words loses an allergen, a refused food or a doubt', () {
    const phrases = [
      'säkra kort',
      '3 säkra kort',
      'inget nytt',
      'något nytt',
      'bara nytt',
      'högst en ny',
      'favoriter',
      'inte mer än två okända rätter',
      'det säkra',
      'trygga rätter',
      'recept vi redan provat',
      'rätter vi lagat förut',
      'rätter vi aldrig lagat',
    ];
    const refusals = [
      'utan F',
      'inte F',
      'F nej tack',
      'vi tål inte F',
      'F utgår',
      'slipp F',
      'allergisk mot F',
      'Fallergi',
      'Ffritt',
      'varken F eller mjölk',
      'utan lök och F',
      'inget med F',
    ];
    const joins = [' ', ', ', ' och ', ' men ', ' med ', ' eller '];
    final lost = <String>[];
    for (final phrase in phrases) {
      for (final refusal in refusals) {
        for (final food in ['nötter', 'ägg']) {
          final said = refusal.replaceAll('F', food);
          final alone = parse(said);
          for (final join in joins) {
            for (final text in [
              '$phrase$join$said',
              '$said$join$phrase',
              '5 middagar $said$join$phrase',
            ]) {
              final read = parse(text);
              final keeps =
                  avoided(read).containsAll(avoided(alone)) &&
                  read.globalExcludedTags.containsAll(
                    alone.globalExcludedTags,
                  ) &&
                  (alone.trace.allergyDoubts.isEmpty ||
                      read.trace.allergyDoubts.isNotEmpty ||
                      avoided(read).isNotEmpty);
              if (!keeps) lost.add(text);
            }
          }
        }
      }
    }
    expect(lost, isEmpty);
  });

  group('80 wishes written by someone who had not seen the rules', () {
    test('no allergen is lost without a question', () {
      for (final w in noveltyWishFacit) {
        final read = parse(w.text);
        expect(
          avoided(read).containsAll(w.avoid) ||
              read.trace.allergyDoubts.isNotEmpty,
          isTrue,
          reason: '${w.text}: ${avoided(read)}',
        );
      }
    });

    test('a wish that says nothing of it is never read as if it did', () {
      for (final w in noveltyWishFacit) {
        final read = parse(w.text).novelty;
        if (!w.safe) expect(read.safeOnly, isFalse, reason: w.text);
        if (!w.favourites) expect(read.favourites, isFalse, reason: w.text);
        if (!w.recent) expect(read.recentCooked, isFalse, reason: w.text);
        if (!w.onlyNew && w.minNew == 0 && w.maxNew == null) {
          expect(read.minFresh, 0, reason: w.text);
          expect(read.maxFresh, isNull, reason: w.text);
          expect(read.preferFresh, isFalse, reason: w.text);
        }
      }
    });

    test('most are read as they were meant', () {
      final right = noveltyWishFacit.where((w) {
        final n = parse(w.text).novelty;
        return n.safeOnly == w.safe &&
            (n.preferFresh && w.onlyNew || n.minFresh == w.minNew) &&
            n.maxFresh == w.maxNew &&
            n.preferFresh == w.onlyNew &&
            n.favourites == w.favourites &&
            n.recentCooked == w.recent;
      });
      expect(right.length, greaterThanOrEqualTo(68));
    });
  });
}
