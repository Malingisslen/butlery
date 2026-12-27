/// When "byt tisdag till X" and what follows are two things: one about the
/// dish, one about the week (BUT-2674). The facit has the sentences; here are
/// the bars that keep a split from leaving anything in.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/week_edit_request.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/menu/parser/week_edit_apart.dart';
import 'package:butlery/services/menu/parser/week_edit_reader.dart';

void main() {
  late Lexicon lexicon;

  setUpAll(() async {
    lexicon = await const CodeLexiconProvider().load();
  });

  // [alone] stands in for what the rest was read as, so that a reading that
  // leaves something out can be tried.
  WeekEditRequest? apart(
    String text, {
    WeekEditRequest? alone,
    String? asOne,
  }) => WeekEditApart.read(
    text,
    asOne: asOne ?? text,
    day: DayOfWeek.tue,
    slot: MealSlot.middag,
    lexicon: lexicon,
    readAlone: (part) => alone ?? WeekEditReader.read(part, lexicon),
  );

  String? suggested(WeekEditRequest? read) =>
      (read! as AllergyQuestion).doubt.suggestedAllergen;

  test('the dish is free of what the week is to be without', () {
    final swap = apart('pasta, vi tål inte nötter')! as SwapRequest;

    expect(swap.dishText, 'pasta');
    expect(swap.want.requiredTags, {'pasta-dish'});
    expect(swap.want.allergenFree, {'nötter'});
    expect(swap.week!.allergens, {'nötter'});
  });

  test('an untracked food someone else cannot eat is left out of the dish and '
      'remembered for the week', () {
    final swap = apart('pasta, sonen är allergisk mot lax')! as SwapRequest;

    expect(swap.want.excludedTags, contains('lax'));
    expect(swap.week!.remembered, {'lax'});
  });

  group('asks when the split would keep out less', () {
    test('a food in the rest that its reading left out', () {
      final read = apart(
        'pasta, vi tål inte nötter och ägg',
        alone: const AvoidRequest({'nötter'}),
      );
      expect(read, isA<AllergyQuestion>());
    });

    test('an allergen the whole sentence keeps out today', () {
      final read = apart(
        'pasta, vi tål inte nötter',
        asOne: 'pasta utan nötter och utan ägg',
      );
      expect(suggested(read), 'nötter');
    });

    test('a rest that is about one day', () {
      final read = apart(
        'pasta, vi tål inte nötter',
        alone: const AvoidRequest({'nötter'}, day: DayOfWeek.fri),
      );
      expect(read, isA<AllergyQuestion>());
    });

    test('a rest that is itself a question is that question', () {
      expect(suggested(apart('pasta, vi tål inte nöter')), 'nötter');
    });
  });

  group('no place to part the sentence', () {
    for (final text in ['pasta, nötter', 'pasta och nötterna också']) {
      test('"$text" asks', () => expect(suggested(apart(text)), 'nötter'));
    }

    test('two allergens ask without naming one', () {
      expect(suggested(apart('pasta, nötter och ägg')), isNull);
    });

    test('a food that may be an allergy asks', () {
      expect(apart('pasta, inte så mycket tahini'), isA<AllergyQuestion>());
    });

    for (final text in ['pasta, inte så stark', 'pasta', 'nötfri pasta']) {
      test('"$text" is read as the dish it is', () {
        expect(apart(text), isNull);
      });
    }
  });

  // BUT-2750. The first food may be refused too, so the swap never looks for
  // it unasked, however the "-fri" word is spelled.
  group('a food in the same list as a "-fri" word is asked about', () {
    for (final (dish, food) in const [
      ('mandel och selleri-fritt', 'mandel'),
      ('mandel och sellerifritt', 'mandel'),
      ('selleri/nöt-fri', 'selleri'),
      ('selleri/nötfri', 'selleri'),
      ('soja/skaldjur-fritt', 'soja'),
      ('ägg- och nötallergi', 'ägg'),
      ('nuts- and glutenfree', 'nuts'),
      ('shrimp- or gluten-free for 2 weeks', 'shrimp'),
    ]) {
      test(dish, () {
        final read = WeekEditReader.read('byt tisdag till $dish', lexicon);
        expect((read! as AllergyQuestion).doubt.phrase, contains(food));
      });
    }

    for (final dish in [
      'räkor, vi tål inte nötter',
      'pasta med ägg och nötfritt',
      'räkor med ris, nötfritt',
    ]) {
      test('"$dish" names the dish and is no question', () {
        final read = WeekEditReader.read('byt tisdag till $dish', lexicon);
        expect((read! as SwapRequest).want.allergenFree, {'nötter'});
      });
    }
  });

  group('the name of an own recipe is one dish', () {
    for (final (title, free) in const [
      ('Kladdkaka (utan ägg)', 'ägg'),
      ('Pannkakor, glutenfria', 'gluten'),
      ('Pasta – utan nötter', 'nötter'),
    ]) {
      test(title, () {
        SwapRequest read({required bool own}) =>
            WeekEditReader.read(
                  'byt tisdag till $title',
                  lexicon,
                  isOwnTitle: (dish) => own,
                )!
                as SwapRequest;

        expect(read(own: false).week, isNotNull, reason: 'premise');
        expect(read(own: true).week, isNull);
        expect(read(own: true).want.allergenFree, {free});
      });
    }
  });
}
