// Intention: the field and the cell sheet save through one model. A sentence
// replaces only the cells it names, a refused sentence saves nothing, and a
// group cell is saved as the phrase "anpassad kost" with its allergens in
// `need`, never as an allergen word.
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/recurring_day_rule.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/viewmodels/recurring_day_rules/fixed_day_apply.dart';
import 'package:butlery/viewmodels/recurring_day_rules/recurring_day_rule_store.dart';
import 'package:butlery/viewmodels/recurring_day_rules_viewmodel.dart';
import 'package:butlery/widgets/menu/fixed_days/fixed_day_label.dart';

class _MemoryStore extends ChangeNotifier implements RecurringDayRuleStore {
  _MemoryStore(this.rules);

  @override
  List<RecurringDayRule> rules;

  @override
  bool canEdit = true;

  bool failWrites = false;

  @override
  Future<bool> write(List<RecurringDayRule> next) async {
    if (failWrites) return false;
    rules = next;
    notifyListeners();
    return true;
  }
}

class _FailingLexicon implements LexiconProvider {
  @override
  Future<Lexicon> load() async => throw Exception('offline');
}

RecurringDayRule _rule(DayOfWeek day, String text, {MealSlot? meal}) =>
    RecurringDayRule(day: day, meal: meal ?? MealSlot.middag, text: text);

void main() {
  RecurringDayRulesViewModel vmFor(
    _MemoryStore store, {
    bool group = false,
    LexiconProvider? lexicon,
  }) {
    final vm = RecurringDayRulesViewModel(
      store: store,
      lexiconProvider: lexicon ?? const CodeLexiconProvider(),
      group: group,
    );
    addTearDown(vm.dispose);
    return vm;
  }

  group('applyField', () {
    test('Malins mening fills the three days and leaves other cells', () async {
      final other = _rule(DayOfWeek.sun, 'soppa');
      final store = _MemoryStore([other]);
      final vm = vmFor(store);

      final result = await vm.applyField(
        'fisk på måndagar, något snabbt och vegetariskt på onsdagar, '
        'tacos på fredagar',
      );

      expect(result.saved, isTrue);
      expect(result.issues, isEmpty);
      expect(store.rules.map((r) => r.id), [
        '1-middag',
        '3-middag',
        '5-middag',
        '7-middag',
      ]);
      expect(store.rules.last, other);
      expect(result.before, [other]);
    });

    test('a sentence replaces the cell it names', () async {
      final store = _MemoryStore([_rule(DayOfWeek.mon, 'fisk')]);
      final vm = vmFor(store);

      await vm.applyField('tacos på måndagar');

      expect(store.rules.single.text, 'tacos');
    });

    test('restore puts the earlier list back', () async {
      final store = _MemoryStore([_rule(DayOfWeek.mon, 'fisk')]);
      final vm = vmFor(store);
      final result = await vm.applyField('tacos på fredagar');

      expect(await vm.restore(result.before), isTrue);

      expect(store.rules.map((r) => r.text), ['fisk']);
    });

    test('one refused sentence saves none of the others', () async {
      final store = _MemoryStore(const []);
      final vm = vmFor(store);

      final result = await vm.applyField(
        'fisk på måndagar, pistagefritt på fredagar',
      );

      expect(result.saved, isFalse);
      expect(store.rules, isEmpty);
      expect(result.issues.single.fault, FixedDayFault.allergenUnclear);
      expect(result.issues.single.text, 'pistagefritt');
    });

    test('a sentence with no day is named and saves nothing', () async {
      final store = _MemoryStore(const []);
      final vm = vmFor(store);

      final result = await vm.applyField('fisk');

      expect(result.saved, isFalse);
      expect(result.issues.single.fault, FixedDayFault.noDay);
      expect(result.issues.single.text, 'fisk');
    });

    test('a trailing sentence with no day is reported as left out', () async {
      final store = _MemoryStore(const []);
      final vm = vmFor(store);

      final result = await vm.applyField('fisk på måndagar, lax');

      expect(result.saved, isTrue);
      expect(result.notUnderstood, ['lax']);
    });

    test('a personal allergen is kept in the text of that cell', () async {
      final store = _MemoryStore(const []);
      final vm = vmFor(store);

      final result = await vm.applyField('glutenfritt på tisdagar');

      expect(result.saved, isTrue);
      expect(store.rules.single.text, 'glutenfritt');
      expect(store.rules.single.need, isEmpty);
    });

    test('a failed write is a failed save with the error set', () async {
      final store = _MemoryStore(const [])..failWrites = true;
      final vm = vmFor(store);

      final result = await vm.applyField('fisk på måndagar');

      expect(result.saved, isFalse);
      expect(vm.error, isNotNull);
    });

    test('a lexicon that cannot load saves nothing', () async {
      final store = _MemoryStore(const []);
      final vm = vmFor(store, lexicon: _FailingLexicon());

      final result = await vm.applyField('fisk på måndagar');

      expect(result.saved, isFalse);
      expect(vm.error, isNotNull);
      expect(store.rules, isEmpty);
    });
  });

  group('saveCell', () {
    test('a day named in the text is refused', () async {
      final vm = vmFor(_MemoryStore(const []));

      final result = await vm.saveCell(
        DayOfWeek.mon,
        MealSlot.middag,
        'fisk på fredag',
      );

      expect(result.issues.single.fault, FixedDayFault.dayInText);
    });

    test('another cell\'s meal in the text is a meal conflict', () async {
      final vm = vmFor(_MemoryStore(const []));

      final result = await vm.saveCell(
        DayOfWeek.mon,
        MealSlot.middag,
        'fisk till lunch',
      );

      expect(result.issues.single.fault, FixedDayFault.mealConflict);
    });

    test('text nobody understands is refused', () async {
      final vm = vmFor(_MemoryStore(const []));

      final result = await vm.saveCell(
        DayOfWeek.mon,
        MealSlot.middag,
        'blorp',
      );

      expect(result.issues.single.fault, FixedDayFault.nothingUnderstood);
    });

    test('setPaused and deleteCell write the whole list', () async {
      final rule = _rule(DayOfWeek.mon, 'fisk');
      final store = _MemoryStore([rule]);
      final vm = vmFor(store);

      expect(await vm.setPaused(rule, true), isTrue);
      expect(store.rules.single.paused, isTrue);
      expect(await vm.deleteCell(store.rules.single), isTrue);
      expect(store.rules, isEmpty);
    });
  });

  group('group cells', () {
    test(
      'an allergen becomes need and the text says only the phrase',
      () async {
        final store = _MemoryStore(const []);
        final vm = vmFor(store, group: true);

        final result = await vm.saveCell(
          DayOfWeek.fri,
          MealSlot.middag,
          'fisk, utan nötter',
        );

        expect(result.saved, isTrue);
        final rule = store.rules.single;
        expect(rule.need, ['nötter']);
        expect(rule.text.toLowerCase(), contains('anpassad kost'));
        expect(rule.text.toLowerCase(), isNot(contains('nötter')));
        expect(rule.text.toLowerCase(), isNot(contains('utan')));
      },
    );

    test('a picked allergen alone is a valid cell', () async {
      final store = _MemoryStore(const []);
      final vm = vmFor(store, group: true);

      final result = await vm.saveCell(
        DayOfWeek.fri,
        MealSlot.middag,
        '',
        need: {'gluten'},
      );

      expect(result.saved, isTrue);
      expect(store.rules.single.text, 'Anpassad kost');
      expect(store.rules.single.need, ['gluten']);
    });

    test('the field gives a group the same label and need', () async {
      final store = _MemoryStore(const []);
      final vm = vmFor(store, group: true);

      await vm.applyField('fisk utan nötter på fredagar');

      expect(store.rules.single.need, ['nötter']);
      expect(store.rules.single.text.toLowerCase(), isNot(contains('nötter')));
    });

    test('fixedDayLabel never shows the allergen of a group rule', () async {
      final lexicon = await const CodeLexiconProvider().load();
      final rule = RecurringDayRule(
        day: DayOfWeek.fri,
        meal: MealSlot.middag,
        text: 'Fisk, anpassad kost',
        need: const ['nötter'],
      );

      expect(fixedDayLabel(rule, lexicon), 'Fisk, anpassad kost');
      expect(fixedDayLabel(rule, null), 'Fisk, anpassad kost');
    });
  });

  test(
    'fixedDayLabel shows the lexicon word and falls back to the text',
    () async {
      final lexicon = await const CodeLexiconProvider().load();
      final rule = _rule(DayOfWeek.mon, 'vegetarisk snabb');

      expect(fixedDayLabel(rule, lexicon), 'Vegetariskt, snabbt');
      expect(fixedDayLabel(rule, null), 'vegetarisk snabb');
      expect(fixedDayLabel(_rule(DayOfWeek.mon, 'blorp'), lexicon), 'blorp');
    },
  );
}
