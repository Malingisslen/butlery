import 'package:butlery/models/menu/week_template_entry.dart';
import 'package:butlery/viewmodels/menu/week_template_viewmodel.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/viewmodels/menu_viewmodel.dart';
import 'package:butlery/widgets/menu/templates/week_template_preview_sheet.dart';
import 'package:butlery/widgets/menu/veckomeny_dialogs.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:flutter/material.dart';

/// BUT-2522: the week menu's "Mallar och sparade menyer" sheet, with the
/// template actions wired to the calendar the view shows.
Future<void> showTemplatesAndSavedMenus(
  BuildContext context, {
  required MenuViewModel viewModel,
  required WeeklyMenuPlanViewModel calendar,
  ValueChanged<String>? onTemplateSelected,
}) {
  return VeckomenyDialogs.showLoadMenuBottomSheet(
    context,
    viewModel: viewModel,
    onTemplateSelected: onTemplateSelected,
    onUseWeekTemplate: (template) {
      final entries = template.templateEntries;
      if (entries == null || !context.mounted) return;
      showWeekTemplatePreview(
        context,
        calendar: calendar,
        name: template.name,
        entries: entries,
      );
    },
    // Hushållet del 5a-ii: an own week kept under the household week is put
    // on the shown week the way a template is. Without the household week
    // there is nothing to keep, so the section is not offered.
    onUseOwnWeek: !_householdWeekOn()
        ? null
        : (week) {
            if (!context.mounted) return;
            showWeekTemplatePreview(
              context,
              calendar: calendar,
              name: context.l10n.ownWeekRowTitle(
                IsoWeekUtils.isoWeekNumber(week.weekStartDate),
              ),
              entries: WeekTemplateEntry.fromPlan(week),
            );
          },
    onRenameWeekTemplate: (menuId, name) async {
      final vm = WeekTemplateViewModel.fromLocator(calendar);
      final ok = await vm.rename(menuId, name);
      vm.dispose();
      return ok;
    },
  );
}

bool _householdWeekOn() =>
    ServiceLocator.tryGet<FeatureFlagService>()?.isEnabled(
      FeatureFlags.enableHouseholdWeek,
    ) ??
    false;
