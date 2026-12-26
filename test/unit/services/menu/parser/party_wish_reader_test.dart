import 'dart:convert';
import 'dart:io';

import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/models/menu/slot_count_map.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/menu/parser/menu_constraint_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Lexicon lexicon;

  setUpAll(() async => lexicon = await const CodeLexiconProvider().load());

  ParsedMenuRequest read(String wish, {bool readsParties = true}) =>
      MenuConstraintParser.parse(wish, lexicon, readsParties: readsParties);

  String pinsOf(ParsedMenuRequest wish) => wish.eaterCounts
      .map((p) {
        final party = p.isParty ? ' party' : '';
        final beside = p.besideHousehold ? ' beside' : '';
        return '${p.weekdayIndex} ${p.mealType} ${p.count}$party$beside';
      })
      .join(', ');

  group('a party is read however it is said', () {
    const said = {
      'bjudning på lördag för 10': '6 middag 10 party',
      'på lördag har vi en stor bjudning för tio personer': '6 middag 10 party',
      'kalas på fredag, vi blir 12': '5 middag 12 party',
      'fredagsbjudning för elva': '5 middag 11 party',
      'bjudning på lördag': '6 middag null party',
      'bjudning på lördag, 8 gäster': '6 middag 8 party beside',
      'vi får gäster på fredag, 3 st': '5 middag 3 party beside',
      'vi får gäster på fredag, vi blir 5': '5 middag 5 party',
      'kalas på lördag, 3 vuxna och 2 barn': '6 middag 5 party',
      'vi har folk över på lördag, 5 gäster': '6 middag 5 party beside',
    };
    said.forEach((wish, pins) {
      test(wish, () => expect(pinsOf(read(wish)), pins));
    });
  });

  group('no party is read from', () {
    for (final wish in [
      'ingen bjudning på lördag',
      'vi hade bjudning i lördags',
      'vi är bortbjudna på kalas på lördag',
      'sonen är på kalas på lördag, 3 middagar till oss',
      'grannen har fest på fredag så vi vill bara ha tacos',
      'vi skulle haft bjudning på fredag men den är inställd',
      'kollegan har fest på torsdag och jag ska dit',
      'fest i magen! tacos på fredag',
      'inbjudning till bröllop på lördag',
      'bjudning någon gång i veckan',
      'fisk på fredag och en bjudning',
    ]) {
      test(wish, () => expect(pinsOf(read(wish)), isEmpty));
    }
  });

  test('a lunch is never read as an evening party', () {
    for (final wish in [
      'bjudning på söndag till lunch',
      'dotterns kalas är på söndag, lunch för 14',
      'lunchbjudning på söndag',
    ]) {
      expect(read(wish).eaterCounts.where((p) => p.isParty), isEmpty);
    }
    expect(pinsOf(read('vi är tio på lördag lunch')), '6 lunch 10');
    expect(pinsOf(read('på söndag är vi 8 till lunch')), '7 lunch 8');
  });

  test('a number of something else is not the guests', () {
    expect(
      pinsOf(read('vi är fyra, bjudning på lördag')),
      '6 middag null party',
    );
    expect(
      pinsOf(read('kalas på fredag för 8 och bjudning på lördag')),
      '5 middag 8 party, 6 middag null party',
    );
    expect(pinsOf(read('middag för 4, fisk på fredag')), isEmpty);
  });

  test('more guests than the app counts is a party without a number, and the '
      'number is said to be not understood', () {
    final wish = read('kalas på fredag för 25 personer');
    expect(pinsOf(wish), '5 middag null party');
    expect(wish.trace.notUnderstood.join(' '), contains('25'));
  });

  test('what else is said of the week stays', () {
    final wish = read('5 middagar utan nötter, bjudning på lördag för 10');
    expect(pinsOf(wish), '6 middag 10 party');
    expect(wish.globalAllergenAvoid, contains('nötter'));
    expect(wish.slotRequests.single.totalCount, 5);

    final same = read('bjudning på lördag för 10 utan nötter');
    expect(same.globalAllergenAvoid, contains('nötter'));
  });

  test('with parties switched off the words are read as before', () {
    final wish = read('bjudning på lördag för 10', readsParties: false);
    expect(wish.eaterCounts.where((p) => p.isParty), isEmpty);
  });

  // The rounds were written one after another without sight of the reader.
  // A miss is silent, and the count the user sees is the household's own.
  test('the answer key: at least 265 of 310 read, and nothing read as a party '
      'that is none', () {
    final key =
        jsonDecode(
              File(
                'test/fixtures/menu/party_wish_facit.json',
              ).readAsStringSync(),
            )
            as List<dynamic>;
    var right = 0;
    final wrong = <String>[];
    for (final row in key.cast<Map<String, dynamic>>()) {
      final text = row['text'] as String;
      final pins = read(text).eaterCounts;
      final day = row['day'] as int?;
      final count = row['count'] as int?;
      if (day == null) {
        pins.isEmpty ? right++ : wrong.add(text);
        continue;
      }
      final pin = pins.singleOrNull;
      final isRight =
          pin != null &&
          pin.weekdayIndex == day + 1 &&
          pin.mealType == row['meal'] &&
          pin.count == count &&
          pin.isParty == row['party'];
      if (isRight) right++;
      // A wrong day, meal or number is worse than none.
      if (pins.any(
        (p) =>
            p.weekdayIndex != day + 1 ||
            p.mealType != row['meal'] ||
            (p.count != count &&
                p.count != null &&
                !p.besideHousehold &&
                count != null &&
                count <= kMaxEaterCount) ||
            (p.isParty && row['party'] == false),
      )) {
        wrong.add(text);
      }
    }
    expect(wrong, isEmpty);
    // ignore: avoid_print
    print('Party answer key: $right of ${key.length}');
    expect(right, greaterThanOrEqualTo(265));
  });
}
