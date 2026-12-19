// Den smarta rutan del 1 (2026-12-04): how the wish parser reads allergy
// words, measured in the real parser and lexicon. Each row pins a finding of
// /mnt/project-files/promptsystem/matning-2026-12-04.tsv or a sibling of it.
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/menu/parser/menu_constraint_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Lexicon lex;
  setUpAll(() async {
    lex = await const CodeLexiconProvider().load();
  });

  ParsedMenuRequest parse(String p) => MenuConstraintParser.parse(p, lex);

  // Every dish of the wish keeps [allergen] out, whether the week-wide
  // filter or each dish's own demand carries it.
  void expectWholeWeekAvoids(ParsedMenuRequest r, String allergen) {
    if (r.globalAllergenAvoid.contains(allergen)) return;
    expect(r.slotRequests, isNotEmpty);
    for (final slot in r.slotRequests) {
      for (final sub in slot.subRequests) {
        expect(sub.allergenFree, contains(allergen), reason: r.rawPrompt);
      }
    }
  }

  int dishes(ParsedMenuRequest r) =>
      r.slotRequests.fold(0, (n, s) => n + s.totalCount);

  group('-fri, -fritt, -fria and -allergi keep the allergen out', () {
    const cases = {
      'nötfritt': 'nötter',
      'nötfria': 'nötter',
      'notfritt': 'nötter',
      'jordnötsfritt': 'jordnötter',
      'trädnötsfria': 'trädnötter',
      'skaldjursfritt': 'skaldjur',
      'sesamfria': 'sesam',
      'glutenfritt': 'gluten',
      'glutenfrit': 'gluten',
      'laktosfrit': 'laktos',
      'nötfrit': 'nötter',
      'mjölkfrit': 'mjölk',
      'jordnötsfrit': 'jordnötter',
      'nötallergi': 'nötter',
      'sesamallergiker': 'sesam',
      'laktosintolerant': 'laktos',
      'allergisk mot nötter': 'nötter',
      'allergi mot ägg': 'ägg',
      'utan nötterna': 'nötter',
      'utan fisken': 'fisk',
    };
    cases.forEach((wish, allergen) {
      test('"$wish" alone', () {
        final r = parse(wish);
        expectWholeWeekAvoids(r, allergen);
        expect(r.trace.notUnderstood, isEmpty);
        expect(r.trace.allergyDoubts, isEmpty);
      });
      test('"5 middagar, $wish" keeps five dishes, all filtered', () {
        final r = parse('5 middagar, $wish');
        expect(dishes(r), 5);
        expectWholeWeekAvoids(r, allergen);
      });
    });
  });

  test('a count-less allergy in a subdivision covers every dish left', () {
    for (final wish in [
      '3 middagar gärna nötfria',
      '3 middagar helst nötfria',
    ]) {
      final r = parse(wish);
      expect(dishes(r), 3, reason: wish);
      expectWholeWeekAvoids(r, 'nötter');
    }
  });

  test('a counted subdivision still picks out its own dishes', () {
    final r = parse('5 middagar varav 2 glutenfria');
    final subs = r.slotRequests.single.subRequests;
    expect(dishes(r), 5);
    expect(
      subs.where((s) => s.allergenFree.contains('gluten')).single.count,
      2,
    );
  });

  test('"5 middagar, max 20 min" limits every dish', () {
    final r = parse('5 middagar, max 20 min');
    expect(dishes(r), 5);
    expect(
      r.slotRequests.single.subRequests.map((s) => s.maxTimeMinutes),
      everyElement(20),
    );
    expect(r.trace.notUnderstood, isEmpty);
  });

  test('a week-wide time limit never loosens a tighter one', () {
    final r = parse('3 middagar på 15 min, max 30 min');
    expect(
      r.slotRequests.single.subRequests.map((s) => s.maxTimeMinutes),
      everyElement(15),
    );
  });

  group('an unread word that may be an allergy is asked about', () {
    const cases = {
      'nöttfri': 'nötter',
      '5 middagar, räkfritt': null,
      // "-frit" is read only in front of a known allergen; any other stem
      // still stops the wish.
      '5 middagar, räkfrit': null,
      'nöttfrit': 'nötter',
      // First after the negation, an unknown allergy-shaped word is asked
      // about, never kept out as written.
      'utan räkfritt': null,
      // An allergen the list did not reach is asked about, not dropped.
      'utan lök, en massa nötter': 'nötter',
      'utan lök, massor av nötter': 'nötter',
      'räkallergi': null,
      'utan ål': null,
      'tål inte ål': null,
      'utan': null,
      'utan nöter': 'nötter',
      // A negated free-word says no twice: asked, nothing kept out.
      'utan nötfritt': 'nötter',
      'inga nötfria': 'nötter',
      'byt tisdag till pasta utan nötfritt': 'nötter',
    };
    cases.forEach((wish, suggestion) {
      test('"$wish"', () {
        final doubts = parse(wish).trace.allergyDoubts;
        expect(doubts, hasLength(1));
        expect(doubts.single.suggestedAllergen, suggestion);
      });
    });
  });

  test('a negated free-word keeps nothing out until it is answered', () {
    final r = parse('utan nötfritt');
    expect(r.globalAllergenAvoid, isEmpty);
    expect(r.trace.allergyDoubts.single.phrase, 'utan nötfritt');
  });

  group('words that are not about food raise no allergy question', () {
    for (final wish in [
      'inte så starkt',
      'recept jag inte lagat på länge',
      'utan att använda ugnen',
      '5 middagar, inte på fredag',
      'inte i helgen',
      'fritt val',
      'fria händer',
      'pommes frit',
      'pommes frit på fredag',
      '5 middagar',
      'mormor kommer på söndag',
    ]) {
      test('"$wish"', () {
        final r = parse(wish);
        expect(r.trace.allergyDoubts, isEmpty);
        expect(r.globalExcludedTags, isNot(contains('lagat')));
        expect(r.globalExcludedTags, isNot(contains('att')));
      });
    }
  });

  group('a list after a negation', () {
    test('never drops an allergen that follows another item', () {
      for (final wish in [
        'ingen fisk och inga nötter',
        'utan fisk, inte nötter',
        'utan fisk, utan nötter',
        'utan fisk, ost och nötter',
      ]) {
        final r = parse(wish);
        expect(r.globalAllergenAvoid, containsAll(['fisk', 'nötter']));
        expect(r.trace.notUnderstood, isEmpty, reason: wish);
      }
      expect(parse('utan fisk, ost och nötter').globalExcludedTags, {'ost'});
    });

    test('ends at the next part of the wish instead of leaving it out', () {
      final time = parse('5 middagar, ingen fisk, max 30 min');
      expect(dishes(time), 5);
      expect(time.globalExcludedTags, isEmpty);
      expect(
        time.slotRequests.single.subRequests.map((c) => c.maxTimeMinutes),
        everyElement(30),
      );

      final split = parse('4 middagar utan gluten, varav 2 vegetariska');
      expect(dishes(split), 4);
      expect(split.globalExcludedTags, isEmpty);
      expect(split.globalAllergenAvoid, {'gluten'});

      final soft = parse('3 middagar utan nötter, varav helst italienska');
      expect(soft.globalExcludedTags, isEmpty);
      expect(soft.globalAllergenAvoid, {'nötter'});
      expect(soft.slotRequests.single.subRequests.any((c) => c.isSoft), isTrue);

      final diet = parse('utan lök, vegetariskt');
      expect(diet.globalExcludedTags, {'lök'});
      expect(
        diet.slotRequests.expand((s) => s.subRequests).single.dietaryFree,
        {'vegetarisk'},
      );
    });

    test('a two-word item keeps the list going', () {
      for (final wish in [
        'utan rökt lax och fisk',
        'utan rökt lax, fisk',
        'utan rökt lax och fisk på fredag',
      ]) {
        final r = parse(wish);
        expect(r.globalAllergenAvoid, {'fisk'}, reason: wish);
        expect(r.globalExcludedTags, containsAll(['rökt', 'lax']));
        expect(r.slotRequests, isEmpty, reason: '$wish asks for no fish');
        expect(r.dayPins, isEmpty, reason: wish);
      }
    });

    test('an unknown allergy-shaped word in a list is still asked about', () {
      for (final wish in [
        'utan lök, räkfritt',
        'utan fisk, räkfritt',
        'utan rökt lax räkfritt',
      ]) {
        final doubts = parse(wish).trace.allergyDoubts;
        expect(doubts.map((d) => d.phrase), contains('räkfritt'), reason: wish);
      }
    });

    test('a two-word item stops at a time or a place', () {
      final r = parse('utan rökt lax till barnen');
      expect(r.globalExcludedTags, {'rökt', 'lax'});
    });

    test('"eller" keeps negating, so both are left out', () {
      final r = parse('inte indiskt eller thai');
      expect(r.globalExcludedTags, containsAll(['indiskt', 'thai']));
      expect(r.slotRequests, isEmpty);
    });

    test('"samt" and "plus" join a list like "och"', () {
      for (final wish in ['utan nötter plus ägg', 'inga nötter samt ägg']) {
        final r = parse(wish);
        expect(r.globalAllergenAvoid, {'nötter', 'ägg'}, reason: wish);
        expect(r.trace.notUnderstood, isEmpty, reason: wish);
      }
    });

    test('"ej" and "aldrig" negate, and "ej" only as a word of its own', () {
      for (final wish in [
        'ej fisk',
        'aldrig fisk',
        'ej ha fisk',
        'kan ej äta fisk',
      ]) {
        final r = parse(wish);
        expect(r.globalAllergenAvoid, {'fisk'}, reason: wish);
        expect(r.slotRequests, isEmpty, reason: wish);
        expect(r.globalExcludedTags, isEmpty, reason: '$wish: verb not food');
      }
      final eider = parse('ejder och nötter');
      expect(eider.globalAllergenAvoid, isEmpty);
      expect(eider.trace.allergyDoubts, isEmpty);
      expect(eider.trace.notUnderstood.join(' '), contains('nötter'));
    });

    test('a negation inside a longer word negates nothing', () {
      final r = parse('ingenting speciellt');
      expect(r.globalExcludedTags, isEmpty);
      expect(r.globalAllergenAvoid, isEmpty);
    });

    test('a dish word after an allergen is still left out, as before', () {
      final r = parse('utan nötter, tacos');
      expect(r.globalAllergenAvoid, {'nötter'});
      expect(r.globalExcludedTags, isNotEmpty);
      expect(r.slotRequests, isEmpty);
    });
  });

  test('"frit" and "fritt" without an allergen in front keep nothing out', () {
    for (final wish in [
      'pommes frit',
      'fritt val',
      '3 middagar, pommes frit',
    ]) {
      final r = parse(wish);
      expect(r.globalAllergenAvoid, isEmpty, reason: wish);
      for (final slot in r.slotRequests) {
        for (final sub in slot.subRequests) {
          expect(sub.allergenFree, isEmpty, reason: wish);
        }
      }
    }
  });

  test('a wish that only changes the week is not empty of intent', () {
    for (final wish in ['utan lök', 'inget fläsk', 'vi blir 8 på lördag']) {
      final r = parse(wish);
      expect(r.isEmpty, isTrue, reason: wish);
      expect(r.onlyChangesTheWeek, isTrue, reason: wish);
    }
    expect(parse('mormor kommer på söndag').onlyChangesTheWeek, isFalse);
  });
}
