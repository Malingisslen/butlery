// "Vad vill du ändra?" with misspelled words.
import 'package:butlery/models/menu/week_edit_request.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/parser/week_edit_reader.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  WeekEditRequest? read(String text) =>
      WeekEditReader.read(text, CodeLexiconProvider.lexicon);

  for (final text in [
    'byt tisdga till pasta',
    'byt tisdag till pasat',
    'byt tisdga till pasat',
  ]) {
    test('"$text" is the same change spelled right', () {
      final request = read(text);
      expect(request, isA<SwapRequest>());
      final swap = request! as SwapRequest;
      expect(swap.day.isoWeekday, DateTime.tuesday);
      final right = read('byt tisdag till pasta')! as SwapRequest;
      expect(right.want.requiredTags, isNotEmpty);
      expect(swap.want.requiredTags, right.want.requiredTags);
      expect(swap.unreadWords, isEmpty);
    });
  }

  test('a misspelled diet is asked about', () {
    final request = read('byt tisdag till vegna');
    expect(request, isA<AllergyQuestion>());
    expect((request! as AllergyQuestion).doubt.suggestedDiet, 'veganskt');
  });

  test('what no reading helps stays not understood', () {
    expect(read('hej på dig'), isA<NotUnderstood>());
  });
}
