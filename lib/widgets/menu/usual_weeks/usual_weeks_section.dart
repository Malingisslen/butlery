// BUT-2539: "Fasta dagar" with usual weeks. One week keeps the days of the
// phone and offers a second; two or more show as a list.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import 'package:butlery/core/di/leftover_dinners_from_locator.dart';
import 'package:butlery/core/di/meal_box_feature_from_locator.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/models/menu/usual_week_pattern.dart';
import 'package:butlery/models/menu/usual_weeks.dart';
import 'package:butlery/services/menu/usual_weeks_service.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/viewmodels/menu/usual_weeks_viewmodel.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/widgets/common/dialogs/base_dialog.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';
import 'package:butlery/widgets/menu/usual_week_section.dart';
import 'package:butlery/widgets/menu/usual_weeks/usual_week_text.dart';
import 'package:butlery/widgets/menu/usual_weeks/usual_weeks_sheets.dart';

class UsualWeeksSection extends StatefulWidget {
  const UsualWeeksSection({this.viewModel, this.mealBoxesOn, super.key});

  /// Defaults to one of its own.
  final UsualWeeksViewModel? viewModel;

  /// Defaults to the meal-box switch.
  final bool Function()? mealBoxesOn;

  @override
  State<UsualWeeksSection> createState() => _UsualWeeksSectionState();
}

class _UsualWeeksSectionState extends State<UsualWeeksSection> {
  late final UsualWeeksViewModel _vm;
  late final bool _boxes;

  @override
  void initState() {
    super.initState();
    _vm = widget.viewModel ?? UsualWeeksViewModel();
    _boxes = (widget.mealBoxesOn ?? mealBoxesEnabled)();
    unawaited(_vm.retryIfUnreadable());
  }

  @override
  void dispose() {
    if (widget.viewModel == null) _vm.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _vm,
      builder: (context, _) {
        final usual = _vm.usual;
        if (usual != null && usual.weeks.length > 1) {
          return _list(context, usual);
        }
        final known = _vm.known;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            UsualWeekSection(
              usualWeek: _vm.days,
              mealBoxesOn: widget.mealBoxesOn,
            ),
            if (known != null && known.mayShare && _vm.days != null)
              ButleryListSection(
                rows: [
                  ButleryListRow(
                    key: const ValueKey('usual-weeks-more'),
                    label: context.l10n.usualWeeksMore,
                    subtitle: context.l10n.usualWeeksMoreSubtitle,
                    onTap: () => unawaited(
                      showNewUsualWeeksSheets(context, _vm, boxes: _boxes),
                    ),
                  ),
                ],
              ),
          ],
        );
      },
    );
  }

  String _switching(BuildContext context, UsualWeekPattern? pattern) {
    final l = context.l10n;
    if (pattern == null) return l.usualWeeksByHand;
    final locale = Localizations.localeOf(context).toString();
    return l.usualWeeksEveryOtherOn(
      usualWeekdayName(pattern.changeDay, locale),
    );
  }

  Widget _list(BuildContext context, UsualWeeks usual) {
    final l = context.l10n;
    final mayChange = _vm.known?.mayChange ?? false;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ButleryListSection(
          title: l.usualWeeksTitle,
          rows: [
            for (final week in usual.weeks)
              mayChange
                  ? ButleryListRow(
                      key: ValueKey('usual-week-${week.id}'),
                      label: week.name,
                      subtitle: usualWeekLine(l, week, _vm.roster),
                      onTap: () => unawaited(
                        showUsualWeekSheet(
                          context,
                          _vm,
                          week.id,
                          boxes: _boxes,
                        ),
                      ),
                    )
                  : ButleryListRow.info(
                      label: week.name,
                      value: usualWeekLine(l, week, _vm.roster),
                    ),
            mayChange
                ? ButleryListRow(
                    key: const ValueKey('usual-weeks-switching'),
                    label: l.usualWeeksSwitches,
                    subtitle: _switching(context, usual.pattern),
                    onTap: () =>
                        unawaited(showUsualWeekChangeSheet(context, _vm)),
                  )
                : ButleryListRow.info(
                    label: l.usualWeeksSwitches,
                    value: _switching(context, usual.pattern),
                  ),
          ],
        ),
        if (mayChange && usual.weeks.length < UsualWeeks.maxWeeks)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: ActionButtons.textButton(
              context,
              key: const ValueKey('usual-weeks-new'),
              label: l.usualWeeksNewWeek,
              icon: ButleryIcons.plus,
              // The icon lines up with the page margin.
              style: TextButton.styleFrom(
                padding: const EdgeInsetsDirectional.only(
                  end: AppDimensions.space16,
                ),
              ),
              onPressed: () => unawaited(
                showAddUsualWeekSheets(context, _vm, boxes: _boxes),
              ),
            ),
          ),
        if (leftoverDinnersEnabled())
          ButleryListSection(
            rows: [
              ButleryListRow.toggle(
                label: l.leftoverDinnersSwitch,
                checked: usual.leftoverDinners,
                enabled: mayChange,
                onChanged: (on) => unawaited(_setLeftovers(on)),
              ),
            ],
          ),
      ],
    );
  }

  Future<void> _setLeftovers(bool wanted) async {
    final known = _vm.known;
    if (known == null) return;
    // No sheet says it here, and this save would share a person's own weeks.
    if (known.household != null && !known.isShared) {
      final agreed = await ConfirmationDialog.show(
        context,
        title: context.l10n.usualWeeksTitle,
        message: context.l10n.usualWeeksSharedNotice,
        primaryActionText: context.l10n.commonContinue,
      );
      if (agreed != true || !mounted) return;
    }
    final result = await _vm.save(
      (now) => now?.withLeftoverDinners(wanted),
      basis: known,
    );
    if (result != UsualWeeksSave.saved && mounted) {
      SnackBarUtils.showFailure(
        context,
        what: context.l10n.usualWeeksSaveFailed,
      );
    }
  }
}
