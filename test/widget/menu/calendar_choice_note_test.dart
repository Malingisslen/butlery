/// H-56/H-57: the words under a dish that carries a choice.
library;

import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/viewmodels/menu/household_choice_sources.dart';
import 'package:butlery/viewmodels/menu/week_entry_choices.dart';
import 'package:butlery/widgets/menu/calendar/calendar_choice_note.dart';

void main() {
  final l10n = lookupAppLocalizations(const Locale('sv'));
  const variant = EntryVariant(
    ingredientIndex: 0,
    lineHash: '0123456789abcdef',
    chosen: 'havremjölk',
    reasonKey: 'mjölk',
  );

  String say(HouseholdChoiceWho? who) => calendarChoiceNote(
    l10n,
    EntryChoiceNote(variant: variant, original: 'mjölk', who: who),
  );

  test('a person\'s own week says what it is instead of', () {
    expect(say(null), 'havremjölk i stället för mjölk');
  });

  group('a household week', () {
    test('names one person', () {
      expect(
        say((self: false, names: ['Elsa'], unnamed: 0)),
        'havremjölk åt Elsa',
      );
    });

    test('says "dig" for the signed-in person', () {
      expect(say((self: true, names: [], unnamed: 0)), 'havremjölk åt dig');
    });

    test('counts one person whose sharing names nobody', () {
      expect(
        say((self: false, names: [], unnamed: 1)),
        'havremjölk åt en i hushållet',
      );
    });

    test('counts several people whose sharing names nobody', () {
      expect(
        say((self: false, names: [], unnamed: 2)),
        'havremjölk åt 2 i hushållet',
      );
    });

    test('a name and one unnamed person', () {
      expect(
        say((self: false, names: ['Elsa'], unnamed: 1)),
        'havremjölk åt Elsa och en till',
      );
    });

    test('a name and several unnamed people', () {
      expect(
        say((self: false, names: ['Elsa'], unnamed: 3)),
        'havremjölk åt Elsa och 3 till',
      );
    });

    test('"dig" first, then the names, the last joined with "och"', () {
      expect(
        say((self: true, names: ['Elsa', 'Erik'], unnamed: 0)),
        'havremjölk åt dig, Elsa och Erik',
      );
    });

    test('"dig" and unnamed people', () {
      expect(
        say((self: true, names: [], unnamed: 2)),
        'havremjölk åt dig och 2 till',
      );
    });
  });
}
