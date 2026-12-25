// Fixed days with misspelled words.
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/fixed_days/fixed_day_reading.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  FixedDayReading read(String text) => FixedDayReader.read(
    text,
    MealSlot.middag,
    CodeLexiconProvider.lexicon,
  );

  test('a dish is read with the slip put right', () {
    final reading = read('pasat');
    expect(reading.isOk, isTrue);
    expect(reading.slips.single.read, 'pasta');
    expect(reading.constraint.requiredTags, {'pasta-dish'});
  });

  test('a misspelled diet keeps the day empty', () {
    final reading = read('vegitariskt');
    expect(reading.outcome, FixedDayOutcome.dietUnclear);
    expect(reading.isUnsafe, isTrue);
    expect(reading.unclearWord, 'vegitariskt');
    expect(reading.meantDiet, 'vegetariskt');
  });

  test('an unclear allergy is told before an unclear diet', () {
    final reading = read('vegitariskt, utan mjökl');
    expect(reading.outcome, FixedDayOutcome.allergenUnclear);
  });

  test('a misspelled meal is told as the wrong meal, before it is saved', () {
    expect(read('pasta lunhc').outcome, FixedDayOutcome.mealConflict);
    expect(read('pasta lunch').outcome, FixedDayOutcome.mealConflict);
  });
}
