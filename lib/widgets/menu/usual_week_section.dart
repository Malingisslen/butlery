// meny-inkop 3d: the usual week at the top of "Fasta dagar", the days that
// get a middag and the days that get a lunchbox (mockup version 20).
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/di/leftover_dinners_from_locator.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';
import 'package:butlery/core/di/meal_box_feature_from_locator.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/services/menu/usual_week_days.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/widgets/menu/veckomeny_lunchbox_days.dart';

class UsualWeekSection extends StatefulWidget {
  const UsualWeekSection({this.usualWeek, this.mealBoxesOn, super.key});

  /// Defaults to the app's one [UsualWeekDays].
  final UsualWeekDays? usualWeek;

  /// Defaults to the meal-box switch.
  final bool Function()? mealBoxesOn;

  @override
  State<UsualWeekSection> createState() => _UsualWeekSectionState();
}

class _UsualWeekSectionState extends State<UsualWeekSection> {
  late final UsualWeekDays _days;
  late final bool _boxes;
  late final Future<void> _ready;

  @override
  void initState() {
    super.initState();
    _days = widget.usualWeek ?? ServiceLocator.get<UsualWeekDays>();
    _boxes = (widget.mealBoxesOn ?? mealBoxesEnabled)();
    _ready = _days.ensureLoaded();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return FutureBuilder<void>(
      future: _ready,
      // Until the stored days are read the rows stay out, so they never
      // flash every day ticked before the saved choice arrives.
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const SizedBox.shrink();
        }
        return ListenableBuilder(
          listenable: _days,
          builder: (context, _) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                l.usualWeekIntro,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              const SizedBox(height: AppDimensions.space8),
              VeckomenyLunchboxDays(
                key: const ValueKey('usual-week-dinner'),
                title: l.usualWeekDinnerTitle,
                hint: '',
                keyPrefix: 'dinner-day',
                selected: _days.dinnerDays,
                onToggle: _days.toggleDinnerDay,
              ),
              if (leftoverDinnersEnabled()) ...[
                const SizedBox(height: AppDimensions.space16),
                ButleryListSection(
                  key: const ValueKey('usual-week-leftovers'),
                  rows: [
                    ButleryListRow.toggle(
                      label: l.leftoverDinnersSwitch,
                      subtitle: _days.leftoverDinners
                          ? l.leftoverDinnersOnHint
                          : l.leftoverDinnersOffHint,
                      checked: _days.leftoverDinners,
                      onChanged: _days.setLeftoverDinners,
                    ),
                  ],
                ),
              ],
              if (_boxes) ...[
                const SizedBox(height: AppDimensions.space16),
                VeckomenyLunchboxDays(
                  key: const ValueKey('usual-week-lunchbox'),
                  hint: l.usualWeekLunchboxHint,
                  selected: _days.lunchboxDays,
                  onToggle: _days.toggleLunchboxDay,
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}
