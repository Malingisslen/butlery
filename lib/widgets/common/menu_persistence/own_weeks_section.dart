import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/viewmodels/menu/own_weeks_viewmodel.dart';
import 'package:butlery/widgets/common/cards/styled_card.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/list/butlery_item_row.dart';
import 'package:butlery/widgets/common/section_heading.dart';

/// "Dina egna veckor" in the saved-menus sheet (hushållet del 5a-ii): the
/// person's own weeks kept while the household week is shown. Draws nothing
/// unless [OwnWeeksViewModel.hasContent].
class OwnWeeksSection extends StatelessWidget {
  const OwnWeeksSection({
    super.key,
    required this.viewModel,
    required this.onUseWeek,
  });

  final OwnWeeksViewModel viewModel;
  final ValueChanged<WeeklyMenuPlan> onUseWeek;

  @override
  Widget build(BuildContext context) {
    if (!viewModel.hasContent) return const SizedBox.shrink();
    final l = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppDimensions.space16,
            AppDimensions.space12,
            AppDimensions.space16,
            AppDimensions.space4,
          ),
          child: SectionHeading(l.ownWeeksSectionTitle),
        ),
        if (viewModel.state == OwnWeeksState.failed)
          _card(
            ButleryItemRow(
              leadingIcon: ButleryIcons.calendar,
              title: l.ownWeeksLoadFailed,
              subtitle: l.commonRetry,
              onTap: viewModel.load,
            ),
          )
        else
          for (final week in viewModel.weeks) _weekRow(context, week),
      ],
    );
  }

  Widget _weekRow(BuildContext context, WeeklyMenuPlan week) {
    final l = context.l10n;
    final title = l.ownWeekRowTitle(
      IsoWeekUtils.isoWeekNumber(week.weekStartDate),
    );
    final subtitle = l.weekTemplateRowSubtitle(week.entries.length);
    return _card(
      ButleryItemRow(
        leadingIcon: ButleryIcons.calendar,
        title: title,
        subtitle: subtitle,
        showChevron: true,
        onTap: () => onUseWeek(week),
      ),
    );
  }

  Widget _card(Widget child) => StyledCard(
    margin: const EdgeInsets.symmetric(
      horizontal: AppDimensions.space12,
      vertical: AppDimensions.space4,
    ),
    child: child,
  );
}
