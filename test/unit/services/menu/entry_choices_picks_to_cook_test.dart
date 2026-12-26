/// BUT-2712: what the recipe page and cooking mode say the week chose on a
/// line that offers a choice, whoever is cooking.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/tagging/line_choices.dart';
import 'package:butlery/services/menu/entry_choices.dart';

import 'entry_choice_fixtures.dart';

EntryVariant _chose(
  String chosen, {
  String? reason = 'mjölk',
  String line = smorEllerMargarin,
}) => EntryVariant(
  ingredientIndex: 0,
  lineHash: LineChoices.hashOf(line),
  chosen: chosen,
  reasonKey: reason,
);

void main() {
  final kaka = butterOrMargarine();

  test('the alternative chosen, by line', () {
    expect(EntryChoices.picksToCook(kaka, [_chose('margarin')]), {
      0: 'margarin',
    });
  });

  test('nothing where nothing was chosen', () {
    expect(EntryChoices.picksToCook(kaka, const []), isEmpty);
  });

  test('not the alternative that holds what the choice was made for, an '
      'allergen or a diet', () {
    expect(EntryChoices.picksToCook(kaka, [_chose('smör')]), isEmpty);
    expect(
      EntryChoices.picksToCook(kaka, [_chose('smör', reason: 'vegansk')]),
      isEmpty,
    );
  });

  test('one the person made without a reason is said', () {
    expect(EntryChoices.picksToCook(kaka, [_chose('smör', reason: null)]), {
      0: 'smör',
    });
  });

  test('not a choice made on a line whose text has changed since', () {
    expect(
      EntryChoices.picksToCook(kaka, [
        _chose('margarin', line: '75 g smör eller margarin'),
      ]),
      isEmpty,
    );
  });
}
