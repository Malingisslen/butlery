import 'dart:async';

import 'package:butlery/core/utils/contextual_time_formatter.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/models/family/household_trip.dart';
import 'package:butlery/services/family/household_trip_service.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/menu/trip_range_selection.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/widgets/common/buttons/button_row.dart';
import 'package:butlery/widgets/common/chips/butlery_filter_chip.dart';
import 'package:butlery/widgets/common/dialogs/destructive_confirmation_dialog.dart';
import 'package:butlery/widgets/common/feedback/inline_error.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';

/// Opens "Jag är bortrest" for the household week on screen. Reading the
/// trips here is one of the three moments the app reads them (Malin, kort A1).
Future<void> showTripSheet(
  BuildContext context,
  WeeklyMenuPlanViewModel planVm,
) {
  final householdId = planVm.tripHouseholdId;
  if (householdId == null) return Future.value();
  return showButlerySheet<void>(
    context: context,
    builder: (_) => TripSheet(
      householdId: householdId,
      trips: ServiceLocator.get<HouseholdTripService>(),
      refreshOverlay: planVm.refreshTrips,
    ),
  );
}

/// Picks, saves and removes the signed-in person's own trip (hushållet del
/// 5b). [refreshOverlay] re-reads the trips into the week on screen, so the
/// allergen marks and the cells follow the sheet.
class TripSheet extends StatefulWidget {
  const TripSheet({
    required this.householdId,
    required this.trips,
    required this.refreshOverlay,
    super.key,
  });

  final String householdId;
  final HouseholdTripService trips;
  final Future<void> Function() refreshOverlay;

  @override
  State<TripSheet> createState() => _TripSheetState();
}

class _TripSheetState extends State<TripSheet> {
  late HouseholdTrip? _trip = widget.trips.ownTrip(
    householdId: widget.householdId,
  );
  late final TripRangeSelection _selection = TripRangeSelection(
    existing: _trip,
  );
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _selection.dispose();
    super.dispose();
  }

  // A trip saved on another phone shows once the read is back.
  Future<void> _load() async {
    await widget.refreshOverlay();
    if (!mounted) return;
    final trip = widget.trips.ownTrip(householdId: widget.householdId);
    setState(() => _trip = trip);
    _selection.adopt(trip);
  }

  Future<void> _run(Future<void> Function() write) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await write();
      await widget.refreshOverlay();
      if (mounted) Navigator.of(context).pop();
    } on HouseholdTripOfflineException {
      if (mounted) setState(() => _error = context.l10n.tripSheetOffline);
    } catch (_) {
      if (mounted) setState(() => _error = context.l10n.tripSheetRefused);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() => _run(
    () => widget.trips.saveOwnTrip(
      widget.householdId,
      _selection.start!,
      _selection.end!,
    ),
  );

  Future<void> _delete() async {
    final l10n = context.l10n;
    final confirmed = await DestructiveConfirmationDialog.show(
      context,
      title: l10n.tripSheetDeleteTitle,
      message: l10n.tripSheetDeleteBody,
      primaryActionText: l10n.tripSheetDelete,
    );
    if (confirmed != true || !mounted) return;
    await _run(() => widget.trips.deleteOwnTrip(widget.householdId));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return ListenableBuilder(
      listenable: _selection,
      builder: (context, _) {
        final canSave =
            _selection.complete &&
            HouseholdTrip.isValidRange(_selection.start!, _selection.end!);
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
            spacing: AppDimensions.space12,
            children: [
              Semantics(
                header: true,
                child: Text(
                  l10n.tripSheetTitle,
                  style: AppTextStyles.subpageTitle,
                ),
              ),
              Text(l10n.tripSheetIntro, style: AppTextStyles.bodyMedium),
              _WeekBar(selection: _selection),
              _DayChips(selection: _selection, enabled: !_busy),
              if (_selection.complete)
                Text(_summary(context), style: AppTextStyles.bodySmall),
              if (_selection.limitNote)
                Text(
                  l10n.tripSheetLimit(HouseholdTrip.maxDays),
                  style: AppTextStyles.bodySmall,
                ),
              if (_error != null) InlineError(what: _error!),
              ButtonRow(
                children: [
                  ActionButtons.primaryButton(
                    context,
                    key: const ValueKey('trip-sheet-save'),
                    label: _trip == null
                        ? l10n.tripSheetCreate
                        : l10n.tripSheetSave,
                    isLoading: _busy,
                    onPressed: canSave && !_busy
                        ? () => unawaited(_save())
                        : null,
                    isExpanded: true,
                  ),
                  if (_trip != null)
                    ActionButtons.outlinedButton(
                      context,
                      key: const ValueKey('trip-sheet-delete'),
                      label: l10n.tripSheetDelete,
                      onPressed: _busy ? null : () => unawaited(_delete()),
                      isExpanded: true,
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  String _summary(BuildContext context) {
    final locale = Localizations.localeOf(context).toString();
    String format(DateTime day) =>
        ContextualTimeFormatter.shortDateWithWeekday(day, localeName: locale);
    return context.l10n.tripSheetSummary(
      _selection.dayCount,
      format(_selection.start!),
      format(_selection.end!),
    );
  }
}

class _WeekBar extends StatelessWidget {
  const _WeekBar({required this.selection});

  final TripRangeSelection selection;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final locale = Localizations.localeOf(context).toString();
    String format(DateTime day) =>
        ContextualTimeFormatter.shortDate(day, localeName: locale);
    final days = selection.shownDays;
    return Row(
      children: [
        Visibility(
          visible: selection.canGoBack,
          maintainSize: true,
          maintainAnimation: true,
          maintainState: true,
          child: AppIconButton(
            key: const ValueKey('trip-sheet-prev'),
            icon: ButleryIcons.arrowLeft,
            semanticLabel: l10n.tripSheetPrevWeek,
            onPressed: () => selection.showWeek(-1),
          ),
        ),
        Expanded(
          child: Column(
            children: [
              Text(
                l10n.tripSheetWeekHeading(
                  IsoWeekUtils.isoWeekNumber(selection.shownWeek),
                ),
                style: AppTextStyles.bodyBold,
                textAlign: TextAlign.center,
              ),
              Text(
                '${format(days.first)} – ${format(days.last)}',
                style: AppTextStyles.bodySmall,
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
        AppIconButton(
          key: const ValueKey('trip-sheet-next'),
          icon: ButleryIcons.arrowRight,
          semanticLabel: l10n.tripSheetNextWeek,
          onPressed: () => selection.showWeek(1),
        ),
      ],
    );
  }
}

class _DayChips extends StatelessWidget {
  const _DayChips({required this.selection, required this.enabled});

  final TripRangeSelection selection;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final locale = Localizations.localeOf(context).toString();
    final short = DateFormat.E(locale);
    return Wrap(
      spacing: AppDimensions.space8,
      runSpacing: AppDimensions.space8,
      children: [
        for (final day in selection.shownDays)
          MergeSemantics(
            key: ValueKey('trip-day-${HouseholdTrip.formatDay(day)}'),
            child: Semantics(
              hint: ContextualTimeFormatter.shortDateWithWeekday(
                day,
                localeName: locale,
              ),
              value: selection.isFirst(day) && selection.isLast(day)
                  ? l10n.tripDayOnly
                  : selection.isFirst(day)
                  ? l10n.tripDayFirst
                  : selection.isLast(day)
                  ? l10n.tripDayLast
                  : null,
              child: ButleryFilterChip(
                label: toBeginningOfSentenceCase(short.format(day), locale),
                selected: selection.isSelected(day),
                onSelected: enabled && selection.isSelectable(day)
                    ? (_) => selection.tap(day)
                    : null,
              ),
            ),
          ),
      ],
    );
  }
}
