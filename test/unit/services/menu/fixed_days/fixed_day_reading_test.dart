import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/menu/fixed_days/fixed_day_reading.dart';
import 'package:butlery/services/menu/fixed_days/fixed_day_text.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Lexicon lex;
  setUpAll(() async => lex = await const CodeLexiconProvider().load());

  FixedDayReading read(String t, [MealSlot m = MealSlot.middag]) =>
      FixedDayReader.read(t, m, lex);

  group('FixedDayText', () {
    test('folds decomposed letters and rejects what the rules reject', () {
      expect(
        FixedDayText.normalize('  fisk   a${String.fromCharCode(0x30A)} '),
        'fisk å',
      );
      expect(FixedDayText.isValid('fisk, snabbt'), isTrue);
      expect(FixedDayText.isValid('x' * 80), isTrue);
      expect(FixedDayText.isValid('x' * 81), isFalse);
      expect(FixedDayText.isValid('www.x.se'), isFalse);
      expect(
        FixedDayText.isValid('fisk${String.fromCharCode(0x202E)}'),
        isFalse,
      );
      expect(FixedDayText.isValid('a${String.fromCharCode(0x30A)}'), isFalse);
      expect(FixedDayText.isValid(''), isFalse);
    });
  });

  group('FixedDayReader.read', () {
    test('the six v1 dishes read as before', () {
      expect(read('fisk').constraint.requiredTags, {'fisk'});
      expect(read('tacos').constraint.requiredTags, {'taco'});
      expect(read('vegetariskt').constraint.dietaryFree, {'vegetarisk'});
      expect(read('pasta').constraint.requiredTags, {'pasta-dish'});
      expect(read('soppa').constraint.requiredTags, {'soppa'});
      expect(read('kyckling').constraint.requiredTags, {'kyckling'});
      expect(read('snabbt').constraint.maxTimeMinutes, 30);
    });

    test('two phrases merge into ONE constraint', () {
      final r = read('något snabbt och vegetariskt');
      expect(r.isOk, isTrue);
      expect(r.constraint.count, 1);
      expect(r.constraint.dietaryFree, {'vegetarisk'});
      expect(r.constraint.maxTimeMinutes, 30);
      final c = read('Vegetariskt, snabbt').constraint;
      expect(c.dietaryFree, r.constraint.dietaryFree);
      expect(c.maxTimeMinutes, r.constraint.maxTimeMinutes);
    });

    test('a day, a count or another meal is refused', () {
      expect(read('fisk på måndag').outcome, FixedDayOutcome.dayInText);
      expect(read('3 middagar').outcome, FixedDayOutcome.countInText);
      expect(read('lunch med fisk').outcome, FixedDayOutcome.mealConflict);
      expect(read('hmm qwx').outcome, FixedDayOutcome.nothingUnderstood);
    });

    test('an övrigt cell takes the meal the text names', () {
      expect(read('frukost med gröt', MealSlot.ovrigt).mealType, 'frukost');
      expect(read('soppa', MealSlot.ovrigt).mealType, 'ovrigt');
      expect(
        read('lunch', MealSlot.ovrigt).outcome,
        FixedDayOutcome.mealConflict,
      );
    });

    test('an allergy is a demand on that cell only', () {
      for (final w in ['glutenfritt', 'utan nötter', 'laktosfritt']) {
        final r = read(w);
        expect(r.isOk, isTrue, reason: w);
        expect(r.constraint.allergenFree, isNotEmpty, reason: w);
      }
      expect(read('glutenfritt').constraint.allergenFree, {'gluten'});
    });

    test('an unread allergy-like word is refused, not dropped', () {
      for (final w in ['räkfritt', 'xyzfritt', 'soppa, räkfritt']) {
        final r = read(w);
        expect(r.outcome, FixedDayOutcome.allergenUnclear, reason: w);
        expect(r.unclearWord, isNotNull, reason: w);
      }
    });

    // BUT-2750: the text is read in parts, and a no reaches past an "och".
    test('a food in a list with an allergy word is refused, not dropped', () {
      for (final (text, food) in [
        ('ägg och nötfritt', 'ägg'),
        ('ägg- och nötallergi', 'ägg'),
        ('ägg, nötfritt', 'ägg'),
        ('räkor och glutenfritt', 'räkor'),
        ('nötfritt och ägg', 'ägg'),
      ]) {
        final r = read(text);
        expect(r.outcome, FixedDayOutcome.allergenUnclear, reason: text);
        expect(r.unclearWord, food, reason: text);
      }
    });

    test('a no holds for every food after it', () {
      final r = read('pasta utan nötter och ägg');
      expect(r.isOk, isTrue);
      expect(r.constraint.allergenFree, {'nötter', 'ägg'});
      expect(r.constraint.requiredTags, {'pasta-dish'});
    });

    test('a dish that a no in the same list refuses is asked about', () {
      final r = read('utan lök och fisk');
      expect(r.outcome, FixedDayOutcome.allergenUnclear);
      expect(r.unclearWord, 'fisk');
    });

    test('a food a no reaches past an "och" is left out', () {
      final r = read('pasta utan lök och koriander');
      expect(r.constraint.excludedTags, containsAll(['lök', 'koriander']));
      expect(r.constraint.requiredTags, {'pasta-dish'});
    });

    test('a dish with a demand is still one dish', () {
      for (final (text, tag, free) in [
        ('fisk, glutenfritt', 'fisk', 'gluten'),
        ('fisk och glutenfritt', 'fisk', 'gluten'),
        ('soppa, utan nötter', 'soppa', 'nötter'),
        ('pasta med ägg och nötfritt', 'pasta-dish', 'nötter'),
      ]) {
        final r = read(text);
        expect(r.isOk, isTrue, reason: text);
        expect(r.constraint.requiredTags, {tag}, reason: text);
        expect(r.constraint.allergenFree, {free}, reason: text);
      }
    });

    test('a key outside the tracked allergens is refused', () {
      final r = FixedDayReader.read(
        'soppa',
        MealSlot.middag,
        lex,
        need: {'finnsinte'},
      );
      expect(r.outcome, FixedDayOutcome.allergenUnclear);
    });

    test('need from a group cell lands on that cell only', () {
      final r = FixedDayReader.read(
        'soppa, anpassad kost',
        MealSlot.middag,
        lex,
        need: {'gluten'},
      );
      expect(r.isOk, isTrue);
      expect(r.constraint.allergenFree, {'gluten'});
      expect(r.constraint.requiredTags, {'soppa'});
      expect(r.notUnderstood, isEmpty);
      expect(read('soppa').constraint.allergenFree, isEmpty);
    });
  });

  group('labels', () {
    test('a label reads back to the same constraint', () {
      final stems = {
        for (final c in [
          LexiconCategory.formatStems,
          LexiconCategory.themeStems,
          LexiconCategory.dietaryStems,
          LexiconCategory.cuisineStems,
        ])
          ...lex.of(c).keys,
      };
      final inputs = <String>[
        'fisk',
        'tacos',
        'vegetariskt',
        'pasta',
        'soppa',
        'kyckling',
        'snabbt',
        'pasta, snabbt',
        'fisk, snabbt',
        for (final k in stems) k,
        for (final k in stems) '$k, snabbt',
        for (final k in stems) '$k, billigt',
      ];
      final bad = <String>[];
      var checked = 0;
      for (final x in inputs) {
        final first = read(x);
        if (!first.isOk) continue;
        checked++;
        final again = read(FixedDayReader.label(first, lex));
        if (!setEquals(
              again.constraint.requiredTags,
              first.constraint.requiredTags,
            ) ||
            !setEquals(
              again.constraint.dietaryFree,
              first.constraint.dietaryFree,
            ) ||
            !setEquals(
              again.constraint.requiredCuisines,
              first.constraint.requiredCuisines,
            ) ||
            again.constraint.maxTimeMinutes !=
                first.constraint.maxTimeMinutes ||
            again.constraint.cheap != first.constraint.cheap) {
          bad.add('$x -> ${FixedDayReader.label(first, lex)}');
        }
      }
      expect(bad, isEmpty);
      expect(checked, greaterThan(40));
    });

    test('a cheap day keeps its word, for a person and for a group', () {
      for (final (text, label) in [
        ('billigt', 'Billigt'),
        ('billig pasta', 'Pasta, billigt'),
        ('snabbt och billigt', 'Snabbt, billigt'),
      ]) {
        final first = read(text);
        expect(first.constraint.cheap, isTrue, reason: text);
        expect(FixedDayReader.label(first, lex), label);
        expect(FixedDayReader.groupLabel(first, lex), label);
        expect(read(label).constraint.cheap, isTrue, reason: label);
      }
    });

    test('an allergen label reads back for every trackable allergen', () {
      for (final a in AllergenPreferenceOptions.allergens.keys) {
        final first = read('utan $a');
        if (!first.isOk) continue;
        final again = read(FixedDayReader.label(first, lex));
        expect(
          again.constraint.allergenFree,
          first.constraint.allergenFree,
          reason: a,
        );
      }
    });

    test('a group label never carries the allergen', () {
      var groupChecked = 0;
      for (final a in AllergenPreferenceOptions.allergens.keys) {
        final first = read('soppa, utan $a');
        if (first.constraint.allergenFree.isEmpty) continue;
        groupChecked++;
        final label = FixedDayReader.groupLabel(first, lex).toLowerCase();
        expect(label, contains('anpassad kost'), reason: a);
        expect(label, isNot(contains(a)), reason: a);
        expect(label, isNot(contains('utan')), reason: a);
      }
      expect(groupChecked, greaterThan(10));
    });
  });
}
