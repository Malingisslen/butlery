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
      'räkallergi': null,
      'utan ål': null,
      'tål inte ål': null,
      'utan': null,
      'utan nöter': 'nötter',
    };
    cases.forEach((wish, suggestion) {
      test('"$wish"', () {
        final doubts = parse(wish).trace.allergyDoubts;
        expect(doubts, hasLength(1));
        expect(doubts.single.suggestedAllergen, suggestion);
      });
    });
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

  test('a wish that only changes the week is not empty of intent', () {
    for (final wish in ['utan lök', 'inget fläsk', 'vi blir 8 på lördag']) {
      final r = parse(wish);
      expect(r.isEmpty, isTrue, reason: wish);
      expect(r.onlyChangesTheWeek, isTrue, reason: wish);
    }
    expect(parse('mormor kommer på söndag').onlyChangesTheWeek, isFalse);
  });
}
