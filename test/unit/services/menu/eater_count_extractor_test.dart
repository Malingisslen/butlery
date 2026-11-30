import 'package:flutter_test/flutter_test.dart';
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/menu/parser/menu_constraint_parser.dart';

late Lexicon _lex;

void main() {
  setUpAll(() async {
    _lex = await const CodeLexiconProvider().load();
  });

  List<EaterCountPin> pins(String prompt) =>
      MenuConstraintParser.parse(prompt, _lex).eaterCounts;

  void expectSinglePin(
    String prompt, {
    required int weekday,
    required String meal,
    required int count,
  }) {
    final result = pins(prompt);
    expect(result, hasLength(1), reason: 'pins for "$prompt"');
    expect(result.single.weekdayIndex, weekday, reason: prompt);
    expect(result.single.mealType, meal, reason: prompt);
    expect(result.single.count, count, reason: prompt);
  }

  group('phrase forms', () {
    test('"vi blir 8 på lördag" pins 8 to Saturday dinner', () {
      expectSinglePin(
        'vi blir 8 på lördag',
        weekday: 6,
        meal: 'middag',
        count: 8,
      );
    });

    test('"vi är 6 på fredag" pins 6 to Friday dinner', () {
      expectSinglePin(
        'vi är 6 på fredag',
        weekday: 5,
        meal: 'middag',
        count: 6,
      );
    });

    test('"8 personer på lördag" pins 8 to Saturday dinner', () {
      expectSinglePin(
        '8 personer på lördag',
        weekday: 6,
        meal: 'middag',
        count: 8,
      );
    });

    test('"lördag blir vi 8" pins 8 to Saturday dinner', () {
      expectSinglePin(
        'lördag blir vi 8',
        weekday: 6,
        meal: 'middag',
        count: 8,
      );
    });

    test('"på lördag till lunch blir vi 4" pins Saturday lunch', () {
      expectSinglePin(
        'på lördag till lunch blir vi 4',
        weekday: 6,
        meal: 'lunch',
        count: 4,
      );
    });

    test('"vi blir 5 till lunch på söndag" reads lunch before the day', () {
      expectSinglePin(
        'vi blir 5 till lunch på söndag',
        weekday: 7,
        meal: 'lunch',
        count: 5,
      );
    });

    test('"vi blir 8 på lördag till lunch" reads lunch after the day', () {
      expectSinglePin(
        'vi blir 8 på lördag till lunch',
        weekday: 6,
        meal: 'lunch',
        count: 8,
      );
    });

    test('number words are read as their digit', () {
      expectSinglePin(
        'vi blir åtta på lördag',
        weekday: 6,
        meal: 'middag',
        count: 8,
      );
      expectSinglePin(
        'vi är tolv på fredag',
        weekday: 5,
        meal: 'middag',
        count: 12,
      );
    });

    test('the definite form "lördagen" counts as the day', () {
      expectSinglePin(
        'vi blir 8 på lördagen',
        weekday: 6,
        meal: 'middag',
        count: 8,
      );
    });

    test('two phrases in one wish give two pins', () {
      final result = pins('vi blir 8 på lördag och vi är 6 på fredag');
      expect(
        result.map((p) => (p.weekdayIndex, p.count)).toSet(),
        {(6, 8), (5, 6)},
      );
    });
  });

  group('guards', () {
    test('0 and 21 eaters are ignored', () {
      expect(pins('vi blir 0 på lördag'), isEmpty);
      expect(pins('vi blir 21 på lördag'), isEmpty);
    });

    test('1 and 20 eaters are accepted at the edges', () {
      expectSinglePin(
        'vi blir 1 på lördag',
        weekday: 6,
        meal: 'middag',
        count: 1,
      );
      expectSinglePin(
        'vi blir 20 på lördag',
        weekday: 6,
        meal: 'middag',
        count: 20,
      );
    });

    test('short day forms "man" and "tor" never match', () {
      expect(pins('vi blir 4 på tor'), isEmpty);
      expect(pins('vi blir 4 på man'), isEmpty);
    });

    test('a prompt without a count gives no pins', () {
      expect(pins('3 middagar'), isEmpty);
      expect(pins('vegetarisk middag på lördag'), isEmpty);
    });
  });

  group('interplay with dish counts', () {
    test('"3 middagar, vi blir 8 på lördag" keeps 3 dinners and one pin', () {
      final result = MenuConstraintParser.parse(
        '3 middagar, vi blir 8 på lördag',
        _lex,
      );
      final dinners = result.slotRequests.firstWhere(
        (s) => s.mealType == 'middag',
      );
      expect(dinners.totalCount, 3);
      expect(result.eaterCounts, hasLength(1));
      expect(result.eaterCounts.single.weekdayIndex, 6);
      expect(result.eaterCounts.single.mealType, 'middag');
      expect(result.eaterCounts.single.count, 8);
      expect(result.trace.notUnderstood, isEmpty);
    });

    test('"5 middagar och 8 personer på lördag" does not read 8 as a dish '
        'count', () {
      final result = MenuConstraintParser.parse(
        '5 middagar och 8 personer på lördag',
        _lex,
      );
      final dinners = result.slotRequests.where((s) => s.mealType == 'middag');
      expect(dinners.fold<int>(0, (a, s) => a + s.totalCount), 5);
      expect(result.eaterCounts.single.count, 8);
    });
  });
}
