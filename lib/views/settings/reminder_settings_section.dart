import 'dart:async';

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/services/notifications/notification_permission_service.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/viewmodels/notifications/reminder_settings_viewmodel.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';
import 'package:butlery/widgets/common/list/butlery_list_sheet.dart';
import 'package:butlery/widgets/notifications/reminder_labels.dart';

/// "Påminnelser" in notification settings: the planning reminder's switch,
/// weekday and time. Draws nothing on web, with the Remote Config switch off,
/// or when no account is signed in. [phoneBlocked] is the page's own reading
/// of the phone's notification setting: the page already warns about it, so
/// the section only greys its switch and adds no second notice. [viewModel] is
/// a seam for tests.
class ReminderSettingsSection extends StatefulWidget {
  const ReminderSettingsSection({
    super.key,
    this.viewModel,
    this.phoneBlocked = false,
  });

  final ReminderSettingsViewModel? viewModel;
  final bool phoneBlocked;

  @override
  State<ReminderSettingsSection> createState() =>
      _ReminderSettingsSectionState();
}

class _ReminderSettingsSectionState extends State<ReminderSettingsSection> {
  late final ReminderSettingsViewModel? _vm =
      widget.viewModel ?? ReminderSettingsViewModel.tryFromLocator();

  @override
  void initState() {
    super.initState();
    _vm?.addListener(_onChanged);
    final vm = _vm;
    if (vm != null && (vm.available || vm.thawAvailable)) {
      unawaited(vm.load());
    }
  }

  @override
  void dispose() {
    _vm?.removeListener(_onChanged);
    if (widget.viewModel == null) _vm?.dispose();
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _openPhoneSettings() async {
    try {
      await ServiceLocator.get<NotificationPermissionService>()
          .openSystemSettings();
    } catch (_) {}
  }

  Future<void> _pickWeekday() async {
    final vm = _vm!;
    final picked = await showButleryChoiceSheet<int>(
      context,
      title: context.l10n.reminderDayPickerTitle,
      options: [
        for (var day = DateTime.monday; day <= DateTime.sunday; day++)
          (day, ReminderLabels.weekday(context, day)),
      ],
      selected: vm.settings.weekday,
    );
    if (picked != null && picked != vm.settings.weekday) {
      await vm.setWeekday(picked);
    }
  }

  Future<void> _pickTime() async {
    final vm = _vm!;
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
        hour: vm.settings.hour,
        minute: vm.settings.minute,
      ),
      switchToInputEntryModeIcon: const ButleryIcon(ButleryIcons.pencil),
      switchToTimerEntryModeIcon: const ButleryIcon(ButleryIcons.clock),
    );
    if (picked != null) await vm.setTime(picked.hour, picked.minute);
  }

  @override
  Widget build(BuildContext context) {
    final vm = _vm;
    if (vm == null || !(vm.available || vm.thawAvailable) || !vm.loaded) {
      return const SizedBox.shrink();
    }
    final l10n = context.l10n;
    final settings = vm.settings;
    final phoneBlocked = widget.phoneBlocked;
    // The page's row covers a blocked phone; the section's own notice is only
    // for a refused prompt the page cannot see.
    final refused = vm.permissionRefused && !phoneBlocked;
    return ButleryListSection(
      title: l10n.reminderSectionTitle,
      rows: [
        if (vm.available && refused) ...[
          ButleryListRow.note(label: l10n.reminderSystemOffRow),
          ButleryListRow(
            label: l10n.permOpenSettings,
            onTap: () => unawaited(_openPhoneSettings()),
          ),
        ] else if (vm.available)
          ButleryListRow.toggle(
            label: l10n.reminderPlanWeekRow,
            subtitle: l10n.reminderPlanWeekSubtitle,
            checked: settings.planningEnabled,
            enabled: !phoneBlocked,
            onChanged: (on) => unawaited(vm.setEnabled(on)),
          ),
        if (vm.thawAvailable && (!refused || settings.thawEnabled))
          ButleryListRow.toggle(
            label: l10n.reminderThawRow,
            subtitle: l10n.reminderThawSubtitle,
            checked: settings.thawEnabled,
            enabled: !phoneBlocked,
            onChanged: (on) => unawaited(vm.setThawEnabled(on)),
          ),
        if (vm.available &&
            settings.planningEnabled &&
            !refused &&
            !phoneBlocked) ...[
          ButleryListRow(
            label: l10n.reminderDayRow,
            value: ReminderLabels.weekday(context, settings.weekday),
            onTap: () => unawaited(_pickWeekday()),
          ),
          ButleryListRow(
            label: l10n.reminderTimeRow,
            value: ReminderLabels.clock(
              context,
              settings.hour,
              settings.minute,
            ),
            onTap: () => unawaited(_pickTime()),
          ),
        ],
      ],
    );
  }
}
