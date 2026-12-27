/// BUT-2548: "Nästa vecka är också fylld · Visa" under the week header, on a
/// week that one wish filled together with another.
library;

import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';

/// Nothing when the week on screen has no filled other half, or while dishes
/// are being selected.
class PairedWeekLine extends StatelessWidget {
  const PairedWeekLine({super.key, required this.vm});

  final WeeklyMenuPlanViewModel vm;

  static const Key textKey = ValueKey('paired-week-line');
  static const Key showKey = ValueKey('paired-week-show');

  @override
  Widget build(BuildContext context) {
    final other = vm.selectionMode ? null : vm.pairedWeek;
    if (other == null) return const SizedBox.shrink();
    final l10n = context.l10n;
    final number = IsoWeekUtils.isoWeekNumber(other);
    final now = clock.now();
    final text = switch (IsoWeekUtils.weekKeyOf(other)) {
      final key when key == IsoWeekUtils.weekKeyOf(now) =>
        l10n.weeklyMenuPairedThisWeek,
      final key
          when key ==
              IsoWeekUtils.weekKeyOf(
                DateTime(now.year, now.month, now.day + 7),
              ) =>
        l10n.weeklyMenuPairedNextWeek,
      _ => l10n.weeklyMenuPairedWeek(number),
    };
    return Padding(
      padding: const EdgeInsetsDirectional.only(
        start: AppDimensions.space16,
        end: AppDimensions.space4,
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text,
              key: textKey,
              style: AppTextStyles.bodyMedium.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(width: AppDimensions.space8),
          ButleryTextButton(
            key: showKey,
            label: l10n.weeklyMenuPairedShow,
            semanticLabel: l10n.a11yWeeklyMenuPairedShow(number),
            tone: ButleryTextButtonTone.neutral,
            underlined: true,
            onPressed: () => unawaited(vm.loadWeek(other)),
          ),
        ],
      ),
    );
  }
}
