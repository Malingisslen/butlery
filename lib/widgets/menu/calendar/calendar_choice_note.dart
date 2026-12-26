import 'package:flutter/material.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/menu/week_entry_choices.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/press_fill.dart';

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

/// What a tap on the row does, and that the dish has more choices.
String choiceSwitchBackLabel(AppLocalizations l10n, EntryChoiceNote note) {
  final back = l10n.a11yWeeklyMenuChoiceSwitchBack(note.original);
  return note.more == 0 ? back : l10n.a11yWeeklyMenuChoiceMore(back, note.more);
}

/// The row itself; a tap takes the choice back.
class CalendarChoiceRow extends StatelessWidget {
  const CalendarChoiceRow({
    super.key,
    required this.text,
    required this.semanticsLabel,
    required this.onTap,
    this.more = 0,
  });

  final String text;
  final String? semanticsLabel;
  final VoidCallback? onTap;

  /// The dish's other choices, written "+1" where a long [text] cannot cut it.
  final int more;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final row = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ButleryIcon(
          ButleryIcons.swapHorizontal,
          size: AppDimensions.iconSize14,
          color: cs.onSurfaceVariant,
        ),
        const SizedBox(width: AppDimensions.space4),
        Flexible(
          child: Text(
            text,
            key: const ValueKey('calendar-choice-note'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyles.labelSmall.copyWith(
              color: cs.onSurfaceVariant,
            ),
          ),
        ),
        if (more > 0)
          Text(
            ' +$more',
            style: AppTextStyles.labelSmall.copyWith(
              color: cs.onSurfaceVariant,
            ),
          ),
      ],
    );
    if (onTap == null) return row;
    return Semantics(
      label: semanticsLabel,
      button: true,
      container: true,
      excludeSemantics: true,
      onTap: onTap,
      child: PressFill(
        surface: PressSurface.base,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: AppDimensions.space8),
            child: row,
          ),
        ),
      ),
    );
  }
}
