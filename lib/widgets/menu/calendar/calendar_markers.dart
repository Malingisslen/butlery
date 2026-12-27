/// The small marks a calendar cell can carry, and the legend that names them.
///
/// One place for the marks, so the table cell, the legend and the Övrigt sheet
/// draw a mark the same way: a green dot for a dish the last placement added, a
/// triangle for a dish someone at the table cannot eat, a person and a number
/// when only some of the household are home.
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/surfaces/butlery_disc.dart';

const double _kDotSize = 8;

/// A dish from the latest generation or placement ("ny").
class CalendarNewDot extends StatelessWidget {
  const CalendarNewDot({super.key});

  static const Key dotKey = ValueKey('calendar-new-dot');
  static const double size = _kDotSize;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: context.l10n.weeklyMenuNewMark,
      child: ButleryDisc(
        paintOnly: true,
        key: dotKey,
        color: context.modeColors.success,
        child: const SizedBox.square(dimension: _kDotSize),
      ),
    );
  }
}

/// A dish another household member changed, not yet seen here (V-162). The
/// name of who is in the label, so the cell stays one size.
class CalendarChangedDot extends StatelessWidget {
  const CalendarChangedDot({super.key, required this.note});

  /// "Ändrad av Erik i dag".
  final String note;

  static const Key dotKey = ValueKey('calendar-changed-dot');

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: note,
      excludeFromSemantics: true,
      child: Semantics(
        label: note,
        child: ButleryDisc(
          paintOnly: true,
          key: dotKey,
          color: Theme.of(context).colorScheme.onSecondaryContainer,
          child: const SizedBox.square(dimension: _kDotSize),
        ),
      ),
    );
  }
}

/// A dish someone eating this meal cannot eat. Icon and words, not colour
/// alone: the tooltip and the screen-reader label say what is wrong and name
/// nobody.
class CalendarAllergenMark extends StatelessWidget {
  const CalendarAllergenMark({super.key, this.party = false});

  /// The mark is for a party (BUT-2546), where it may be a guest and not
  /// someone at home, and any of the dishes.
  final bool party;

  static const Key markKey = ValueKey('menu-allergen-warning');

  @override
  Widget build(BuildContext context) {
    final label = party
        ? context.l10n.partyListUnsafe
        : context.l10n.menuAllergenUnsafeAtMeal;
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: Semantics(
        label: label,
        child: ButleryIcon(
          ButleryIcons.triangleAlert,
          key: markKey,
          size: AppDimensions.iconSize14,
          color: Theme.of(context).colorScheme.error,
        ),
      ),
    );
  }
}

/// A dish that does not clear the allergen demand of the fixed day on its
/// place (BUT-2490). Same icon as [CalendarAllergenMark], its own words.
class CalendarFixedDayMark extends StatelessWidget {
  const CalendarFixedDayMark({super.key});

  static const Key markKey = ValueKey('menu-fixed-day-warning');

  @override
  Widget build(BuildContext context) {
    final label = context.l10n.menuFixedDayAllergenBroken;
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: Semantics(
        label: label,
        child: ButleryIcon(
          ButleryIcons.triangleAlert,
          key: markKey,
          size: AppDimensions.iconSize14,
          color: Theme.of(context).colorScheme.error,
        ),
      ),
    );
  }
}

/// A lunch that is a lunchbox (BUT-2486).
class CalendarLunchboxMark extends StatelessWidget {
  const CalendarLunchboxMark({super.key});

  static const Key markKey = ValueKey('calendar-lunchbox-mark');

  @override
  Widget build(BuildContext context) {
    final label = context.l10n.lunchboxMark;
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: Semantics(
        label: label,
        child: ButleryIcon(
          ButleryIcons.clipboard,
          key: markKey,
          size: AppDimensions.iconSize14,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// An evening of leftovers (BUT-2540). The words beside it say the same, so a
/// screen reader is not given it.
class LeftoverMark extends StatelessWidget {
  const LeftoverMark({super.key});

  static const Key markKey = ValueKey('leftover-mark');

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: ButleryIcon(
      ButleryIcons.refrigerator,
      key: markKey,
      size: AppDimensions.iconSize14,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    ),
  );
}

/// A dish that replaced another with "Byt rätt", a dish cooked with a swapped
/// food, or both. The words name the dish it replaced, as the week list does.
class CalendarSwappedMark extends StatelessWidget {
  const CalendarSwappedMark({super.key, this.from, this.inDish = false});

  final String? from;
  final bool inDish;

  static const Key markKey = ValueKey('calendar-swapped-mark');

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final label = [
      if (from case final title?) l10n.weeklyMenuSwappedFrom(title),
      if (inDish) l10n.calendarLegendDishSwap,
    ].join(', ');
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: Semantics(
        label: label,
        child: ButleryIcon(
          ButleryIcons.swapHorizontal,
          key: markKey,
          size: AppDimensions.iconSize14,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// A dish or lunchbox whose allergens could not be checked against the
/// people eating it (BUT-2486, BUT-2550). Says so in words, never passes as
/// safe.
class CalendarUnjudgedMark extends StatelessWidget {
  const CalendarUnjudgedMark({super.key});

  static const Key markKey = ValueKey('calendar-unjudged-mark');

  @override
  Widget build(BuildContext context) {
    final label = context.l10n.lunchboxUnjudgedMark;
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: Semantics(
        label: label,
        child: ButleryIcon(
          ButleryIcons.circleHelp,
          key: markKey,
          size: AppDimensions.iconSize14,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// How many are home, drawn only when it is not everyone.
class CalendarPresenceMark extends StatelessWidget {
  const CalendarPresenceMark({super.key, required this.count});

  final int count;

  static const Key markKey = ValueKey('calendar-presence-mark');

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    return Semantics(
      label: context.l10n.menuPresencePortions(count),
      child: ExcludeSemantics(
        child: Row(
          key: markKey,
          mainAxisSize: MainAxisSize.min,
          children: [
            ButleryIcon(
              ButleryIcons.user,
              size: AppDimensions.iconSizeXs,
              color: color,
            ),
            const SizedBox(width: AppDimensions.markerCountGap),
            Text(
              '$count',
              style: AppTextStyles.labelSmall.copyWith(color: color),
            ),
          ],
        ),
      ),
    );
  }
}

/// The placement order as a number in the cell, in the text accent colour
/// (text.accent.onRaised: #8A5212 light, #DCA968 dark). The number is announced
/// through the cell's semantics value, so it is excluded here.
class PlacementOrderNumber extends StatelessWidget {
  const PlacementOrderNumber({super.key, required this.order});

  final int order;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: Text(
        '$order',
        key: ValueKey('placement-order-$order'),
        style: AppTextStyles.labelSmall.copyWith(
          color: Theme.of(context).colorScheme.onSecondaryContainer,
        ),
      ),
    );
  }
}

/// The line under the table that names the marks the week actually shows.
class CalendarLegend extends StatelessWidget {
  const CalendarLegend({
    super.key,
    required this.showNew,
    required this.showAllergen,
    required this.showPresence,
    this.showLunchbox = false,
    this.showLeftovers = false,
    this.showUnjudged = false,
    this.showFixedDay = false,
    this.showSwapped = false,
    this.showDishSwap = false,
    this.showChanged = false,
    this.showParty = false,
  });

  final bool showNew;
  final bool showAllergen;
  final bool showPresence;
  final bool showLunchbox;
  final bool showLeftovers;
  final bool showUnjudged;
  final bool showFixedDay;
  final bool showSwapped;
  final bool showDishSwap;
  final bool showChanged;
  final bool showParty;

  static const Key legendKey = ValueKey('calendar-legend');

  @override
  Widget build(BuildContext context) {
    if (!showNew &&
        !showAllergen &&
        !showPresence &&
        !showLunchbox &&
        !showLeftovers &&
        !showUnjudged &&
        !showFixedDay &&
        !showSwapped &&
        !showDishSwap &&
        !showChanged &&
        !showParty) {
      return const SizedBox.shrink();
    }
    final l10n = context.l10n;
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    final style = AppTextStyles.labelSmallBold.copyWith(color: color);
    Widget entry(Widget mark, String text) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ExcludeSemantics(child: mark),
        const SizedBox(width: AppDimensions.space4),
        Text(text, style: style),
      ],
    );
    return Padding(
      key: legendKey,
      padding: const EdgeInsets.only(top: AppDimensions.space8),
      child: Wrap(
        alignment: WrapAlignment.center,
        spacing: AppDimensions.space16,
        runSpacing: AppDimensions.space4,
        children: [
          if (showParty)
            entry(
              ButleryIcon(
                ButleryIcons.users,
                size: AppDimensions.iconSize14,
                color: color,
              ),
              l10n.partyLegend,
            ),
          if (showNew)
            entry(
              ButleryDisc(
                paintOnly: true,
                color: context.modeColors.success,
                child: const SizedBox.square(dimension: _kDotSize),
              ),
              l10n.weeklyMenuLegendNew,
            ),
          if (showChanged)
            entry(
              ButleryDisc(
                paintOnly: true,
                color: Theme.of(context).colorScheme.onSecondaryContainer,
                child: const SizedBox.square(dimension: _kDotSize),
              ),
              l10n.weeklyMenuLegendChanged,
            ),
          if (showLunchbox)
            Text(
              l10n.weeklyMenuLegendBoxEdge,
              textAlign: TextAlign.center,
              style: style,
            ),
          if (showLeftovers)
            Text(
              l10n.weeklyMenuLegendLeftoverEdge,
              textAlign: TextAlign.center,
              style: style,
            ),
          if (showAllergen)
            entry(
              ButleryIcon(
                ButleryIcons.triangleAlert,
                size: AppDimensions.iconSize14,
                color: Theme.of(context).colorScheme.error,
              ),
              l10n.weeklyMenuLegendAllergen,
            ),
          if (showFixedDay)
            entry(
              ButleryIcon(
                ButleryIcons.triangleAlert,
                size: AppDimensions.iconSize14,
                color: Theme.of(context).colorScheme.error,
              ),
              l10n.weeklyMenuLegendFixedDay,
            ),
          if (showPresence)
            entry(
              ButleryIcon(
                ButleryIcons.user,
                size: AppDimensions.iconSizeXs,
                color: color,
              ),
              l10n.weeklyMenuLegendPresence,
            ),
          if (showLunchbox)
            entry(
              ButleryIcon(
                ButleryIcons.clipboard,
                size: AppDimensions.iconSize14,
                color: color,
              ),
              l10n.lunchboxMark,
            ),
          if (showLeftovers)
            entry(const LeftoverMark(), l10n.weeklyMenuLegendLeftovers),
          if (showUnjudged)
            entry(
              ButleryIcon(
                ButleryIcons.circleHelp,
                size: AppDimensions.iconSize14,
                color: color,
              ),
              l10n.lunchboxUnjudgedMark,
            ),
          if (showSwapped || showDishSwap)
            entry(
              ButleryIcon(
                ButleryIcons.swapHorizontal,
                size: AppDimensions.iconSize14,
                color: color,
              ),
              // One mark, so one line that says both.
              !showDishSwap
                  ? l10n.weeklyMenuLegendSwapped
                  : showSwapped
                  ? l10n.calendarLegendSwappedBoth
                  : l10n.calendarLegendDishSwap,
            ),
        ],
      ),
    );
  }
}
