import 'package:butlery/models/menu/week_edit_request.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/menu/parser/week_edit_reader.dart';
import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter_test/flutter_test.dart';

import '../../../../fixtures/week_edit_facit.dart';

Set<String>? _named(AvoidRequest? week) =>
    week == null ? null : {...week.allergens, ...week.words};

/// What is wrong with [got] for [c]; empty when it is read as the user means.
List<String> _mismatches(EditCase c, WeekEditRequest? got) {
  final slot = c.lunch ? MealSlot.lunch : MealSlot.middag;
  DayOfWeek? day() => c.day == null ? null : DayOfWeek.values[c.day! - 1];
  final notes = <String>[];
  void same(String what, Object? want, Object? was) {
    final equal = want is Set && was is Set
        ? setEquals(want, was)
        : want == was;
    if (!equal) notes.add('$what: wanted $want, got $was');
  }

  switch ((c.kind, got)) {
    case (EditKind.swap, final SwapRequest r):
      same('day', day(), r.day);
      same('meal', slot, r.slot);
      same('tags', c.tags, r.want.requiredTags.toSet());
      same('free', c.free, r.want.allergenFree.toSet());
      same('unread', c.unread.join(' '), r.unreadWords.join(' '));
      same('words', c.words, r.want.excludedTags.toSet());
      same('week', c.week, _named(r.week));
      if (c.week != null) same('remembered', c.remembered, r.week?.remembered);
    case (EditKind.remove, final RemoveRequest r):
      same('day', day(), r.day);
      same('meal', slot, r.slot);
    case (EditKind.count, final CountRequest r):
      same('day', day(), r.day);
      same('meal', slot, r.slot);
      same('count', c.count, r.count);
    case (EditKind.avoid, final AvoidRequest r):
      same('allergens', c.avoid, r.allergens.toSet());
      same('words', c.words, r.words.toSet());
      same('day', day(), r.day);
      same('meal', c.lunch ? MealSlot.lunch : null, r.meal);
      same('tags', c.tags, r.instead.want.requiredTags.toSet());
      same('free', c.free, r.instead.want.allergenFree.toSet());
      same('unread', c.unread.join(' '), r.instead.unreadWords.join(' '));
      if (c.remembered != null) same('remembered', c.remembered, r.remembered);
    case (EditKind.ask, final AllergyQuestion r):
      final suggested = r.doubt.suggestedAllergen ?? '';
      same('suggested', c.ask, suggested);
    case (EditKind.oneAtATime, OneAtATime()):
    case (EditKind.notUnderstood, NotUnderstood()):
      break;
    default:
      notes.add('wanted ${c.kind.name}, got ${got.runtimeType}');
  }
  return notes;
}

void main() {
  late Lexicon lexicon;

  setUpAll(() async {
    lexicon = await const CodeLexiconProvider().load();
  });

  test('every sentence is read as the user means it', () {
    final wrong = [
      for (final c in weekEditFacit)
        if (_mismatches(c, WeekEditReader.read(c.text, lexicon))
            case final notes when notes.isNotEmpty)
          '${c.text}: ${notes.join('; ')}',
    ];
    expect(wrong, isEmpty);
  });

  // The bar of the wish field's facit: no allergy sentence is ever read as
  // anything but its reading or a question.
  test('no allergy sentence is misread', () {
    final allergy = weekEditFacit.where((c) => c.allergy).toList();
    expect(allergy.length, greaterThanOrEqualTo(8));
    final wrong = [
      for (final c in allergy)
        if (_mismatches(c, WeekEditReader.read(c.text, lexicon)).isNotEmpty)
          c.text,
    ];
    expect(wrong, isEmpty);
  });

  test('an allergy question wins over every change in the sentence', () {
    for (final text in [
      'vi blir 6 på lördag utan nötfritt',
      'ta bort fredag utan nöter',
      'byt tisdag till räkfri pasta',
    ]) {
      expect(
        WeekEditReader.read(text, lexicon),
        isA<AllergyQuestion>(),
        reason: text,
      );
    }
  });

  // A yes would keep out the guess alone and forget the other food.
  test('no allergen is guessed when the sentence refuses another food', () {
    for (final text in [
      'utan nötter och mjökl',
      'vi tål inte nötter och mjökl',
      'utan lax och mjökl',
      'utan sohja och räkfritt',
      'byt tisdag till pasta utan mjökl och nötter',
      'ätg och nötter ger mig besvär',
      'byt tisdag till pasta, utan ägg och glutefnritt',
      'vi tål inte tahini och fsik',
      'byt tisdag till tacos, vi tål inte nötter och fsik',
    ]) {
      final read = WeekEditReader.read(text, lexicon);
      expect(read, isA<AllergyQuestion>(), reason: text);
      expect(
        (read! as AllergyQuestion).doubt.suggestedAllergen,
        isNull,
        reason: text,
      );
    }
    final one = WeekEditReader.read('utan mjökl', lexicon)! as AllergyQuestion;
    expect(one.doubt.suggestedAllergen, 'mjölk');
  });

  // Split or not, a sentence says no to the same foods as its rest alone.
  test('what a swap says of the week is what the rest says alone', () {
    var split = 0;
    for (final c in weekEditFacit.where((c) => c.week != null)) {
      final read = WeekEditReader.read(c.text, lexicon)! as SwapRequest;
      final rest = c.text.replaceFirst(
        RegExp(
          r'^byt (tisdag|lunch på onsdag)( till '
          r'(pasta utan ägg|pasta|fisk|kycklinggryta|soppa))?'
          r'(\s*[,.(]\s*|\s+(och )?)',
          caseSensitive: false,
        ),
        '',
      );
      expect(rest, isNot(startsWith('byt')), reason: c.text);
      final alone = WeekEditReader.read(rest, lexicon);
      expect(alone, isA<AvoidRequest>(), reason: '$rest (${c.text})');
      final avoid = alone! as AvoidRequest;
      expect(_named(read.week), _named(avoid), reason: c.text);
      expect(read.week!.remembered, avoid.remembered, reason: c.text);
      split++;
    }
    expect(split, greaterThan(20));
  });

  // Left out by the word as well, a dish the verdict reads as free of shellfish
  // would be dropped for saying "räkor".
  test('a dish asked for without an allergen is left to its verdict', () {
    final read = WeekEditReader.read(
      'byt tisdag till pasta utan räkor',
      lexicon,
    );
    final want = (read! as SwapRequest).want;
    expect(want.allergenFree, {'kräftdjur'});
    expect(want.excludedTags, isEmpty);
  });

  test('a dish named in a no carries its tag to the week', () {
    final read = WeekEditReader.read('ta bort tacos', lexicon);
    expect((read! as AvoidRequest).tags, {'taco'});
  });

  test('"något billigare" is a demand on the one dish named', () {
    for (final text in [
      'byt onsdagen mot något billigare',
      'byt onsdag till något billigt',
    ]) {
      final read = WeekEditReader.read(text, lexicon);
      expect(
        (read! as SwapRequest).want.requiredTags,
        contains('budgetvänlig'),
        reason: text,
      );
    }
  });

  test('empty text reads as nothing', () {
    expect(WeekEditReader.read('', lexicon), isNull);
    expect(WeekEditReader.read('   ', lexicon), isNull);
  });

  test('words past the cap are never read', () {
    final padding = 'och ' * 80;
    final head = 'byt tisdag till pasta $padding';
    expect(head.length, greaterThanOrEqualTo(WeekEditReader.maxLength));
    expect(WeekEditReader.maxLength, 300);
    final kept = WeekEditReader.read(head, lexicon);
    final withTail = WeekEditReader.read('${head}utan nötter', lexicon);
    expect(kept, isA<SwapRequest>());
    // Read past the cap, "utan nötter" would add an allergen demand.
    expect(withTail, isA<SwapRequest>());
    expect(
      (withTail as SwapRequest).want.allergenFree,
      (kept as SwapRequest).want.allergenFree,
    );
  });

  test('without a lexicon nothing is read as a change', () {
    expect(
      WeekEditReader.read('byt tisdag till pasta', const Lexicon.empty()),
      isA<NotUnderstood>(),
    );
  });
}
