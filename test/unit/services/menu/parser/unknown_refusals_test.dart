/// A "utan" with a word the app does not know keeps nothing out, and the wish
/// has to say so (BUT-2820).
library;

import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/parser/menu_constraint_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  ParsedMenuRequest parse(String wish) =>
      MenuConstraintParser.parse(wish, CodeLexiconProvider.lexicon);

  for (final word in ['zhoug', 'oost', 'nougat', 'cheese', 'kiwwi', 'mlik']) {
    test('"utan $word" is told as not understood', () {
      final read = parse('5 middagar, utan $word');
      expect(read.trace.notUnderstood, [word]);
      expect(read.globalExcludedTags, isEmpty);
    });
  }

  for (final word in [
    'marispan', 'parmesna', 'halloumii', 'bulgr', 'almods', 'chese', //
    'shirmp', 'mustrad',
  ]) {
    test('"utan $word" is asked about', () {
      final read = parse('5 middagar, utan $word');
      expect(read.trace.allergyDoubts.single.phrase, contains(word));
      expect(read.trace.notUnderstood, isEmpty);
    });
  }

  test('an unknown word beside an allergen is told, and the allergen kept', () {
    final read = parse('5 middagar, utan nötter och zhoug');
    expect(read.globalAllergenAvoid, contains('nötter'));
    expect(read.trace.notUnderstood, ['zhoug']);
  });

  for (final wish in [
    'utan räkor',
    'utan kiwi',
    'utan fläsk',
    'utan pannkakor',
    'inga räkor idag',
    'utan dem',
    'utan dessa',
    'utan sådana',
    'utan lök nästa gång',
    'utan räkor nästa gång',
    'utan oss',
  ]) {
    test('"$wish" has no unknown word', () {
      expect(parse('5 middagar, $wish').trace.notUnderstood, isEmpty);
    });
  }
}
