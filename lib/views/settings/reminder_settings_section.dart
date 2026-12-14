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
/// or when no account is signed in. [viewModel] and [phoneBlocksNotifications]
/// are seams for tests.
class ReminderSettingsSection extends StatefulWidget {
  const ReminderSettingsSection({
    super.key,
    this.viewModel,
    this.phoneBlocksNotifications,
  });

  final ReminderSettingsViewModel? viewModel;
  final Future<bool> Function()? phoneBlocksNotifications;

  @override
  State<ReminderSettingsSection> createState() =>
      _ReminderSettingsSectionState();
}

class _ReminderSettingsSectionState extends State<ReminderSettingsSection>
    with WidgetsBindingObserver {
  late final ReminderSettingsViewModel? _vm =
      widget.viewModel ?? ReminderSettingsViewModel.tryFromLocator();
  bool _blocked = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _vm?.addListener(_onChanged);
    if (_vm?.available ?? false) {
      unawaited(_vm!.load());
      unawaited(_checkBlocked());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _vm?.removeListener(_onChanged);
    if (widget.viewModel == null) _vm?.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Back from the phone's settings: read the answer again.
    if (state == AppLifecycleState.resumed) unawaited(_checkBlocked());
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _checkBlocked() async {
    var blocked = false;
    try {
      blocked =
          await (widget.phoneBlocksNotifications ??
              ServiceLocator.get<NotificationPermissionService>()
                  .blockedInSystem)();
    } catch (_) {
      // Unknown counts as not blocked: the switch is never hidden on a guess.
    }
    if (mounted && blocked != _blocked) setState(() => _blocked = blocked);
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
    if (vm == null || !vm.available || !vm.loaded) {
      return const SizedBox.shrink();
    }
    final l10n = context.l10n;
    final settings = vm.settings;
    final blocked = _blocked || vm.permissionRefused;
    return ButleryListSection(
      title: l10n.reminderSectionTitle,
      rows: [
        if (blocked) ...[
          ButleryListRow.note(label: l10n.reminderSystemOffRow),
          ButleryListRow(
            label: l10n.permOpenSettings,
            onTap: () => unawaited(_openPhoneSettings()),
          ),
        ] else
          ButleryListRow.toggle(
            label: l10n.reminderPlanWeekRow,
            subtitle: l10n.reminderPlanWeekSubtitle,
            checked: settings.planningEnabled,
            onChanged: (on) => unawaited(vm.setEnabled(on)),
          ),
        if (settings.planningEnabled && !blocked) ...[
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
