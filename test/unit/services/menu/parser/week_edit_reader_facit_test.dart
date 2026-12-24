import 'package:butlery/models/menu/week_edit_request.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/menu/parser/week_edit_reader.dart';
import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter_test/flutter_test.dart';

import '../../../../fixtures/week_edit_facit.dart';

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
