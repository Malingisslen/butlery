import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/viewmodels/menu/week_entry_choices.dart';

/// The row under a dish that carries a choice: "havremjölk i stället för
/// mjölk" on a person's own week, "havremjölk åt Elsa" on a household week
/// (H-56/H-57), with the signed-in person as "dig" first and the people whose
/// sharing does not name them counted last.
String calendarChoiceNote(AppLocalizations l10n, EntryChoiceNote note) {
  final who = note.who;
  if (who == null) {
    return l10n.weeklyMenuChoiceNote(note.variant.chosen, note.original);
  }
  final parts = [if (who.self) l10n.weeklyMenuChoiceWhoYou, ...who.names];
  if (parts.isEmpty) {
    parts.add(l10n.weeklyMenuChoiceWhoUnnamed(who.unnamed));
  } else if (who.unnamed > 0) {
    parts.add(l10n.weeklyMenuChoiceWhoMore(who.unnamed));
  }
  final text = parts.length == 1
      ? parts.single
      : l10n.weeklyMenuChoiceWhoAnd(
          parts.sublist(0, parts.length - 1).join(', '),
          parts.last,
        );
  return l10n.weeklyMenuChoiceFor(note.variant.chosen, text);
}
