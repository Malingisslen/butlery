// BUT-2546: a party's starter, side and dessert are stored as övrigt rows but
// eaten at the middag (`WeeklyMenuPlanEntry.meal`). Code that asks an entry's
// `slot` which meal it is buys for the wrong number or checks the wrong
// people.
//
// Every read of an entry's slot in the code that counts portions, judges
// allergens and needs, shops, reviews the week, reminds, applies templates or
// feeds Hem is listed here. A new one fails: use `entry.meal`, or, where the
// stored place is what is meant, add the line.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Reads through `entry`, `e` or `.entry`, the names these files use.
final _slotRead = RegExp(r'(\bentry|\be|\.entry)\??\.slot\b');

const _scope = [
  'lib/services/shopping',
  'lib/services/menu/dish_portions.dart',
  'lib/services/menu/entry_choice_writer.dart',
  'lib/services/menu/week_review',
  'lib/services/menu/week_template_apply.dart',
  'lib/services/menu/party_needs_verdict.dart',
  'lib/services/notifications',
  'lib/viewmodels/menu',
  'lib/viewmodels/hem',
  'lib/widgets/menu/calendar/meal_actions.dart',
  'lib/widgets/menu/calendar/empty_cell_flow.dart',
  'lib/widgets/menu/calendar/meal_swap_suggestions.dart',
  'lib/widgets/menu/party',
  'lib/views/party',
];

/// Reads that mean the stored place, per file.
const _storedPlace = <String, List<String>>{
  'lib/services/menu/week_template_apply.dart': [
    r'e.day == day && e.slot == slot && e.course == null;',
    r'plan.entries.any((e) => _at(e, d.entry.day, d.entry.slot)),',
    r'final slot = dish.entry.slot;',
    r'if (current.hasBoxAt(e.day, e.slot)) continue;',
    r'if (_occupied(entries, e.day, e.slot, e.recipeId)) continue;',
  ],
  'lib/services/shopping/cooked_portions.dart': [
    r'final extra = entry.slot == MealSlot.middag',
    // Boxes are taken from the day's middag cell, not from a course beside it.
    r'entry.slot != MealSlot.middag',
    r'entry.slot == MealSlot.middag &&',
  ],
  'lib/viewmodels/hem/hem_dinner_move.dart': [
    r'entry.slot != MealSlot.middag) {',
  ],
  'lib/viewmodels/hem/hem_hero.dart': [
    r'.where((e) => e.day == d && e.slot == MealSlot.middag)',
  ],
  'lib/viewmodels/menu/group_weekly_menu_viewmodel.dart': [
    r'!entry.slot.isMulti &&',
    r'(e) => e.day == entry.day && e.slot == entry.slot,',
    r'(current) => current.entries.any((e) => e.day == day && e.slot == slot)',
  ],
  'lib/viewmodels/menu/household_put_back.dart': [
    r'if (cleared.any((e) => current.isOccupied(e.day, e.slot))) return null;',
    r'there != null && (there.day != e.day || there.slot != e.slot);',
    r'(!e.slot.isMulti && next.isOccupied(e.day, e.slot))) {',
  ],
  'lib/viewmodels/menu/leftover_evenings.dart': [
    r'if (e.slot == MealSlot.middag && newIds.contains(e.id)) e,',
  ],
  'lib/viewmodels/menu/week_edit_preview.dart': [
    r'final (slot, meal) = (entry.slot, entry.meal);',
  ],
  'lib/viewmodels/menu/week_edit_viewmodel.dart': [
    r'slot: e.slot,',
  ],
  'lib/viewmodels/menu/week_template_viewmodel.dart': [
    r'prefs: scope.prefsAt(dish.entry.day, dish.entry.slot),',
    r'slot: dish.entry.slot,',
    r'dish.entry.slot,',
  ],
  'lib/viewmodels/menu/weekly_menu_plan_tray_dishes.dart': [
    r'if (displaced != null) displaced.id: entry.slot.name,',
  ],
  'lib/viewmodels/menu/weekly_menu_plan_viewmodel.dart': [
    r'entry.slot != MealSlot.middag ||',
  ],
  'lib/widgets/menu/calendar/meal_actions.dart': [
    r'(entry.slot == MealSlot.middag || course != null);',
    r'? () => swapSuggestionsFor(vm, day, entry.slot, entry, household)',
    r'? mealName(context, entry.slot)',
    r'MovePickerSheet(title: title, from: (day: entry.day, slot: entry.slot)),',
  ],
};

Iterable<String> _files() sync* {
  for (final root in _scope) {
    if (root.endsWith('.dart')) {
      yield root;
      continue;
    }
    for (final e in Directory(root).listSync(recursive: true)) {
      if (e is File && e.path.endsWith('.dart')) {
        yield e.path.replaceAll(r'\', '/');
      }
    }
  }
}

List<String> _reads(String source) => [
  for (final line in source.split('\n').map((l) => l.trim()))
    if (!line.startsWith('//') && _slotRead.hasMatch(line)) line,
];

void main() {
  test('no unlisted read of an entry\'s slot', () {
    final offenders = <String>[];
    for (final path in _files()) {
      final allowed = [...?_storedPlace[path]];
      for (final line in _reads(File(path).readAsStringSync())) {
        if (!allowed.remove(line)) offenders.add('$path: $line');
      }
    }
    expect(
      offenders,
      isEmpty,
      reason: 'A party dish is eaten at `entry.meal`, not at `entry.slot`.',
    );
  });

  test('the list names no line that is gone', () {
    final stale = <String>[];
    for (final MapEntry(key: path, value: lines) in _storedPlace.entries) {
      final found = _reads(File(path).readAsStringSync());
      for (final line in lines) {
        if (!found.remove(line)) stale.add('$path: $line');
      }
    }
    expect(stale, isEmpty);
  });

  test('the matcher sees the reads it guards, and leaves `meal` alone', () {
    expect(_reads('a(entry.day, entry.slot);'), hasLength(1));
    expect(_reads('if (e.slot.isMulti) {'), hasLength(1));
    expect(_reads('prefsAt(d.entry.day, d.entry.slot)'), hasLength(1));
    expect(_reads('prefsAt(entry.day, entry.meal)'), isEmpty);
    expect(_reads('// entry.slot'), isEmpty);
  });
}
