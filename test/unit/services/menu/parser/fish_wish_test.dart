// Each gate of the fish path on its own: the parser runs them together, so
// there one gate can hide another's absence.
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/parser/fish_wish.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/menu/parser/menu_constraint_parser.dart';
import 'package:flutter_test/flutter_test.dart';

const symbolNos = [
  'fisk 🚫',
  'fisk ❌',
  'fisk ✗',
  'fisk ✘',
  'fisk ✖',
  'fisk 🙅',
  'fisk 👎',
  'fisk 🤮',
  'fisk 😭',
  'fisk 🤢',
  'fisk ✋',
  'fisk 🛑',
  '⛔ fisk',
  'fisk på tisdag, fisk 😡',
  '-fisk',
  '- fisk på tisdag',
  '!fisk',
  'fisk -',
];

void main() {
  late Lexicon lex;
  setUpAll(() async => lex = await const CodeLexiconProvider().load());

  // A first reading that left the fish unread and kept nothing out.
  ParsedMenuRequest unreadFish(
    String prompt, {
    List<String> unread = const ['fisk'],
    Set<String> avoid = const {},
    Set<String> excluded = const {},
    List<AllergyDoubt> doubts = const [],
    Set<String> dishFree = const {},
  }) => ParsedMenuRequest(
    slotRequests: [
      SlotRequest(
        mealType: 'middag',
        subRequests: [RecipeConstraint(count: 1, allergenFree: dishFree)],
      ),
    ],
    globalAllergenAvoid: avoid,
    globalDietaryRequire: const {},
    globalExcludedTags: excluded,
    dayPins: const [],
    trace: ExtractionTrace(
      notUnderstood: unread,
      allergyDoubts: doubts,
    ),
    rawPrompt: prompt,
  );

  test('a plain wish with fish unread may be read with fish', () {
    expect(mayWishForFish('fisk', unreadFish('fisk'), lex), isTrue);
    expect(readsFishSafely(unreadFish('fisk', unread: [])), isTrue);
  });

  test('a second reading that left any word unread is refused', () {
    expect(readsFishSafely(unreadFish('fisk')), isFalse);
    expect(
      readsFishSafely(unreadFish('fisk', unread: ['anafylaxi mot fisk'])),
      isFalse,
    );
  });

  test('a wish of plain words only may be read with fish', () {
    for (final wish in [
      '3 middagar med fisk',
      'Fisk på Tisdag',
      'kyckling och fisk',
      'fisk och vegetariskt',
      'tre luncher med fisk.',
      'fiskrätter, italienskt',
      'snabb fisk till middag',
    ]) {
      expect(mayWishForFish(wish, unreadFish(wish), lex), isTrue, reason: wish);
    }
  });

  test('a wish that says how strongly or how many still reads the fish', () {
    ParsedMenuRequest parse(String wish) =>
        MenuConstraintParser.parse(wish, lex);
    for (final wish in [
      '4 middagar, gärna snabba, fisk på fredag',
      '4 middagar, helst vegetariska, fisk på fredag',
      '4 middagar, varav 2 snabba, fisk på fredag',
      '4 middagar, gärna billigt, fisk på fredag',
      '4 middagar, gärna säkra kort, fisk på fredag',
      '5 middagar, max 30 min, fisk på fredag',
      '5 middagar, max 30 minuter, fisk på fredag',
      '4 middagar, garna snabba, fisk på fredag',
      'Storsparvecka, fisk på fredag',
    ]) {
      final r = parse(wish);
      final pin = r.dayPins.single;
      expect(pin.weekdayIndex, 5, reason: wish);
      expect(pin.constraint.requiredTags, {'fisk'}, reason: wish);
      expect(r.trace.notUnderstood, isEmpty, reason: wish);
      expect(r.trace.allergyDoubts, isEmpty, reason: wish);
    }
    for (final (wish, count, isSoft) in [
      ('5 middagar, varav 2 med fisk', 2, false),
      ('5 middagar, minst 2 med fisk', 2, false),
      ('5 middagar, minst två med fisk', 2, false),
      ('4 middagar, gärna fisk', 4, true),
    ]) {
      final fish = parse(wish).slotRequests.single.subRequests.firstWhere(
        (c) => c.requiredTags.contains('fisk'),
      );
      expect(fish.count, count, reason: wish);
      expect(fish.isSoft, isSoft, reason: wish);
    }
  });

  test('"varav" lifts only the question, not what is kept out', () {
    const wish = '5 middagar, varav 2 med fisk';
    expect(
      mayWishForFish(
        wish,
        unreadFish(wish, doubts: [const AllergyDoubt(phrase: 'fisk')]),
        lex,
      ),
      isTrue,
    );
    for (final kept in [
      unreadFish(wish, avoid: {'fisk'}),
      unreadFish(wish, excluded: {'lök'}),
      unreadFish(wish, dishFree: {'nötter'}),
    ]) {
      expect(mayWishForFish(wish, kept, lex), isFalse);
    }
  });

  test('those words beside a no do not read fish as a dish', () {
    for (final wish in [
      'minst fisk på fredag',
      'max fisk på fredag',
      'helst inte fisk på fredag',
      'gärna pasta, nä fisk',
      '4 middagar, gärna snabba, fisk nej',
      '4 middagar, varav 2 snabba, utesluta fisk',
      'helst pasta än fisk',
    ]) {
      final r = MenuConstraintParser.parse(wish, lex);
      final tags = [
        for (final s in r.slotRequests)
          for (final c in s.subRequests) ...c.requiredTags,
        for (final p in r.dayPins) ...p.constraint.requiredTags,
      ];
      expect(tags, isNot(contains('fisk')), reason: wish);
    }
  });

  test('any other word, sign or a second fish refuses the fish', () {
    for (final wish in [
      // A word outside the closed set, also one a fuzzy match would read.
      'fisk i ugn',
      'fisk på tisdag, fisk dödar',
      'fisk på tisdag, fisk skadar',
      'fisk och nötter',
      // A no the parser drops without a trace.
      'fisk nej',
      'nej, fisk',
      'nä fisk',
      'no fisk',
      'fisk x',
      '0 fisk',
      'fisk 0 gånger',
      'fisk på tisdag nej',
      // A sign or a symbol, even inside a word the lexicon knows.
      'fisk och lakto-ovo',
      ...symbolNos,
      // A second fish.
      'fisk på tisdag och fisk på fredag',
    ]) {
      expect(
        mayWishForFish(wish, unreadFish(wish), lex),
        isFalse,
        reason: wish,
      );
    }
  });

  test('a lexicon that reads an allergen as a dish adds no plain word', () {
    final overlay = lex.mergedWith(
      const Lexicon({
        LexiconCategory.formatStems: {'nötter': 'nötter', 'nötfri': 'nötfri'},
      }),
    );
    for (final wish in ['fisk och nötter', 'fisk och nötfri']) {
      expect(
        mayWishForFish(wish, unreadFish(wish), overlay),
        isFalse,
        reason: wish,
      );
    }
  });

  test('a plain wish the fish reading leaves partly unread stays unread', () {
    for (final wish in [
      'fisk sex',
      'fisk tisdag onsdag',
      'fisk på tisdag middag lunch',
    ]) {
      final r = MenuConstraintParser.parse(wish, lex);
      // Premise: the plain-word check lets the wish through to the fish
      // reading, so only that reading's unread word can refuse it.
      expect(mayWishForFish(wish, r, lex), isTrue, reason: wish);
      expect(
        readsFishSafely(MenuConstraintParser.parse(wish, withFishAsDish(lex))),
        isFalse,
        reason: wish,
      );
      final tags = [
        for (final s in r.slotRequests)
          for (final c in s.subRequests) ...c.requiredTags,
        for (final p in r.dayPins) ...p.constraint.requiredTags,
      ];
      expect(tags, isNot(contains('fisk')), reason: wish);
      expect(r.trace.notUnderstood.join(' '), contains('fisk'), reason: wish);
    }
  });

  test('a wish for ten fish dinners reads in full', () {
    final r = MenuConstraintParser.parse('10 middagar med fisk', lex);
    expect(r.trace.notUnderstood, isEmpty);
    expect(r.slotRequests.single.totalCount, 10);
    expect(r.slotRequests.single.subRequests.single.requiredTags, {'fisk'});
  });

  test(
    'a short wish with "snabbt" or "något" reads fish and the time limit',
    () {
      for (final wish in [
        'något snabbt med fisk',
        'fisk, snabbt',
        'snabbt med fisk',
      ]) {
        final subs = MenuConstraintParser.parse(
          wish,
          lex,
        ).slotRequests.expand((s) => s.subRequests).toList();
        expect(
          subs.any((c) => c.requiredTags.contains('fisk')),
          isTrue,
          reason: wish,
        );
        expect(subs.any((c) => c.maxTimeMinutes == 30), isTrue, reason: wish);
      }
    },
  );

  test('"snabbt" beside a no or a negation does not read fish as a dish', () {
    for (final wish in [
      'snabbt utan fisk',
      'inget snabbt med fisk',
    ]) {
      final r = MenuConstraintParser.parse(wish, lex);
      final required = [
        ...r.dayPins.map((p) => p.constraint.requiredTags),
        ...r.slotRequests
            .expand((s) => s.subRequests)
            .map((c) => c.requiredTags),
      ];
      expect(required.any((t) => t.contains('fisk')), isFalse, reason: wish);
    }
  });

  test('no refusal the review found asks for fish', () {
    for (final wish in [
      'fisk på tisdag, anafylaxi mot fisk',
      'fisk på tisdag, blir sjuk av fisk',
      'fisk på tisdag, fisk gör mig sjuk',
      'fisk på tisdag, kräks av fisk',
      'fisk på tisdag, utesluta fisk',
      'ta bort fisk, fisk på tisdag',
      'fisk på tisdag, undanta fisk',
      'fisk på tisdag, strunta i fisk',
      'fisk på tisdag, fisk går bort',
      'fisk på tisdag, fisk: nej',
      'fisk på tisdag, fisken är farlig',
      'fisk på tisdag, anafylaxi mot nötter',
      'fisk på tisdag, utesluta nötter',
      'ta bort nötter, fisk på tisdag',
      'fisk på tisdag, fisk dödar',
      'fisk på tisdag, fisk skadar',
      ...symbolNos,
    ]) {
      final r = MenuConstraintParser.parse(wish, lex);
      final tags = [
        for (final s in r.slotRequests)
          for (final c in s.subRequests) ...c.requiredTags,
        for (final p in r.dayPins) ...p.constraint.requiredTags,
      ];
      expect(tags, isNot(contains('fisk')), reason: wish);
    }
  });

  test('no fish word left unread: nothing to read again', () {
    expect(
      mayWishForFish('fisk', unreadFish('fisk', unread: []), lex),
      isFalse,
    );
    expect(
      mayWishForFish('fisk', unreadFish('fisk', unread: ['pasta']), lex),
      isFalse,
    );
  });

  test('a no or an allergy word in the wish as typed', () {
    for (final wish in ['inte fisk', 'fisk, inte så stark', 'fisk utan lök']) {
      expect(
        mayWishForFish(wish, unreadFish(wish), lex),
        isFalse,
        reason: wish,
      );
    }
    expect(
      mayWishForFish('nötallergi och fisk', unreadFish('nötallergi'), lex),
      isFalse,
    );
  });

  test('a no the rewrite makes ("fisk nej tack" -> "utan fisk")', () {
    expect(mayWishForFish('fisk nej tack', unreadFish('x'), lex), isFalse);
  });

  test('anything either reading kept out or asked about', () {
    for (final unread in [
      ['fisk'],
      <String>[],
    ]) {
      for (final r in [
        unreadFish('fisk', unread: unread, avoid: {'fisk'}),
        unreadFish('fisk', unread: unread, excluded: {'lök'}),
        unreadFish(
          'fisk',
          unread: unread,
          doubts: [const AllergyDoubt(phrase: 'ål')],
        ),
        unreadFish('fisk', unread: unread, dishFree: {'nötter'}),
      ]) {
        if (unread.isEmpty) {
          expect(readsFishSafely(r), isFalse);
        } else {
          expect(mayWishForFish('fisk', r, lex), isFalse);
        }
      }
    }
  });
}
