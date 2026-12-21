import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/notifications/reminder_settings.dart';
import 'package:butlery/services/notifications/thaw_reminder_schedule.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/notifications/reminder_settings_viewmodel.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/widgets/common/buttons/button_row.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';
import 'package:butlery/widgets/notifications/reminder_blocked_rows.dart';
import 'package:butlery/widgets/notifications/reminder_labels.dart';

/// True while an offer is being prepared or shown, so two placements in a row
/// cannot stack two sheets.
bool _offerInFlight = false;

/// Offers the planning reminder once, right after the first menu was placed.
/// Nothing is shown when the switch is off, on web, or when either answer was
/// given before. [viewModel] and [now] are seams for tests; production builds
/// the first from the app's services and reads the clock for the second.
Future<void> offerPlanningReminderIfDue(
  BuildContext context, {
  ReminderSettingsViewModel? viewModel,
  DateTime? now,
}) async {
  if (_offerInFlight) return;
  final vm = viewModel ?? ReminderSettingsViewModel.tryFromLocator();
  if (vm == null) return;
  _offerInFlight = true;
  try {
    if (!vm.available) return;
    await vm.load();
    if (!vm.offerDue || !context.mounted) return;
    final offered = ReminderSettings.offeredAt(now ?? clock.now());
    await showButlerySheet<void>(
      context: context,
      builder: (_) => PlanningReminderOfferSheet(
        viewModel: vm,
        offered: offered,
      ),
    );
    // A swipe away counts as "Inte nu": the offer is never shown twice.
    if (!vm.settings.offerShown) await vm.declineOffer();
  } finally {
    _offerInFlight = false;
    if (viewModel == null) vm.dispose();
  }
}

@visibleForTesting
void resetPlanningReminderOfferGuard() => _offerInFlight = false;

class PlanningReminderOfferSheet extends StatefulWidget {
  const PlanningReminderOfferSheet({
    required this.viewModel,
    required this.offered,
    super.key,
  });

  final ReminderSettingsViewModel viewModel;
  final ReminderSettings offered;

  @override
  State<PlanningReminderOfferSheet> createState() =>
      _PlanningReminderOfferSheetState();
}

class _PlanningReminderOfferSheetState
    extends State<PlanningReminderOfferSheet> {
  bool _planWeek = true;
  bool _thaw = true;
  bool _busy = false;
  bool _refused = false;

  Future<void> _enable() async {
    setState(() => _busy = true);
    final vm = widget.viewModel;
    await vm.acceptOffer(
      widget.offered,
      planWeek: _planWeek,
      thaw: vm.thawAvailable && _thaw,
    );
    if (!mounted) return;
    // A refused phone keeps the sheet, so the person learns why nothing will
    // come and can go to the settings.
    if (vm.permissionRefused) {
      setState(() => _refused = true);
      return;
    }
    Navigator.of(context).pop();
  }

  Future<void> _decline() async {
    setState(() => _busy = true);
    await widget.viewModel.declineOffer();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final offered = widget.offered;
    return SingleChildScrollView(
      padding: EdgeInsetsDirectional.fromSTEB(
        AppDimensions.layoutMarginOf(context),
        0,
        AppDimensions.layoutMarginOf(context),
        AppDimensions.space24,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              l10n.reminderOfferTitle,
              style: AppTextStyles.subpageTitle,
            ),
          ),
          if (_refused) ...[
            ButleryListSection(rows: reminderBlockedRows(context)),
            const SizedBox(height: AppDimensions.space16),
            ActionButtons.outlinedButton(
              context,
              key: const ValueKey('reminder-offer-close'),
              label: l10n.commonClose,
              onPressed: () => Navigator.of(context).pop(),
              isExpanded: true,
            ),
          ] else ...[
            ButleryListSection(
              rows: [
                ButleryListRow.toggle(
                  label: l10n.reminderOfferPlanRow(
                    ReminderLabels.weekdayPlural(context, offered.weekday),
                    ReminderLabels.clock(context, offered.hour, offered.minute),
                  ),
                  checked: _planWeek,
                  enabled: !_busy,
                  onChanged: (value) => setState(() => _planWeek = value),
                ),
                if (widget.viewModel.thawAvailable)
                  ButleryListRow.toggle(
                    label: l10n.reminderOfferThawRow(
                      ThawReminderSchedule.hour.toString(),
                    ),
                    checked: _thaw,
                    enabled: !_busy,
                    onChanged: (value) => setState(() => _thaw = value),
                  ),
              ],
            ),
            const SizedBox(height: AppDimensions.space16),
            ButtonRow(
              children: [
                ActionButtons.primaryButton(
                  context,
                  key: const ValueKey('reminder-offer-enable'),
                  label: l10n.reminderOfferEnable,
                  onPressed: _busy ? null : () => unawaited(_enable()),
                  isExpanded: true,
                ),
                ActionButtons.outlinedButton(
                  context,
                  key: const ValueKey('reminder-offer-decline'),
                  label: l10n.permNotNow,
                  onPressed: _busy ? null : () => unawaited(_decline()),
                  isExpanded: true,
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
