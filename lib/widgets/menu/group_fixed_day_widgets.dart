// BUT-2490: what a group's fixed days add to the group week: the band that
// opens the rule list, and the cell that says what an empty day is meant to be.
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/menu/recurring_day_rule.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/menu/group_weekly_menu_viewmodel.dart';
import 'package:butlery/viewmodels/recurring_day_rules/recurring_day_rule_store.dart';
import 'package:butlery/views/recurring_day_rules/recurring_day_rules_view.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/layout/word_fit.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';
import 'package:butlery/widgets/common/press_fill.dart';
import 'package:butlery/widgets/menu/calendar/calendar_slot_cells.dart';
import 'package:butlery/widgets/menu/fixed_days/fixed_day_label.dart';

/// The "Fasta dagar" row under the face row. A member sees it only when the
/// group has rules; an admin always, so the first one can be added.
class GroupRulesBand extends StatelessWidget {
  const GroupRulesBand({
    super.key,
    required this.vm,
    required this.chatGroupId,
    required this.groupName,
  });

  final GroupWeeklyMenuViewModel vm;
  final String chatGroupId;
  final String groupName;

  @override
  Widget build(BuildContext context) {
    final rules = vm.rules;
    if (!rules.active) return const SizedBox.shrink();
    final count = rules.rules.length;
    if (count == 0 && !rules.isGroupAdmin(vm.currentUserId)) {
      return const SizedBox.shrink();
    }
    final l = context.l10n;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppDimensions.space8),
      child: ButleryListRow(
        label: l.recurringRulesTitle,
        leading: ButleryIcons.refreshCw,
        count: count,
        countLabel: l.recurringRulesBandCount(count),
        onTap: () => Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (_) => RecurringDayRulesView(
              scope: RecurringRuleScope.group(
                chatGroupId: chatGroupId,
                groupName: groupName,
                group: rules.group,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// An empty lunch or middag place a rule governs. Tappable only where
/// [onTap] is given; otherwise it just says what is expected.
class GroupFixedDayCell extends StatelessWidget {
  const GroupFixedDayCell({
    super.key,
    required this.rule,
    this.lexicon,
    this.onTap,
  });

  final RecurringDayRule rule;

  /// Null shows the stored text, which for a group rule is already the
  /// label: "Anpassad kost" for an allergen requirement, never the allergen.
  final Lexicon? lexicon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final cellWidth = CalendarCellWidth.maybeOf(context);
    final text = WholeWordText(
      context.l10n.groupMenuFixedDayCell(fixedDayLabel(rule, lexicon)),
      style: AppTextStyles.calendarCell.copyWith(
        color: cs.onSurfaceVariant,
        height: 1.15,
      ),
      width: cellWidth == null ? null : cellWidth - kCalendarCellChrome,
    );
    final tap = onTap;
    final content = Align(
      alignment: AlignmentDirectional.centerStart,
      child: text,
    );
    if (tap == null) return CalendarCellFrame(child: content);
    final frame = CalendarCellFrame(platedByPress: true, child: content);
    return Semantics(
      button: true,
      label: context.l10n.a11yGroupMenuPickFixedDay,
      child: CalendarCellShadow(
        child: Material(
          color: context.modeColors.surfaceCard,
          borderRadius: BorderRadius.circular(AppDimensions.radiusControl),
          child: PressFill(
            surface: PressSurface.base,
            child: InkWell(
              borderRadius: BorderRadius.circular(AppDimensions.radiusControl),
              onTap: tap,
              child: frame,
            ),
          ),
        ),
      ),
    );
  }
}
