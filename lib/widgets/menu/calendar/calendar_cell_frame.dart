/// The plate every cell of the week table shares, and what tells it whether
/// its day is today.
library;

import 'package:flutter/material.dart';

import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/theme/app_opacity.dart';
import 'package:butlery/theme/app_shadows.dart';
import 'package:butlery/widgets/common/surfaces/butlery_outlined_box.dart';

/// The place a cell has to stay tappable: B-03.
const double kCalendarCellMinHeight = AppDimensions.minTouchTarget;

/// What a cell's frame takes of its width: padding and the thicker edge.
const double kCalendarCellChrome =
    AppDimensions.space16 + AppDimensions.borderWidthOutlinedEdge * 2;

/// Tells the cells of one day whether it is today, so the frame can mark the
/// day's dishes without every cell being handed the flag.
class CalendarTodayScope extends InheritedWidget {
  const CalendarTodayScope({
    super.key,
    required this.isToday,
    required super.child,
  });

  final bool isToday;

  static bool of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<CalendarTodayScope>()
          ?.isToday ??
      false;

  @override
  bool updateShouldNotify(CalendarTodayScope old) => isToday != old.isToday;
}

/// The soft shadow of a filled cell that sits under an ink press (V-160). It
/// goes outside the press's Material, where it cannot darken the plate. A
/// chosen cell and today's dishes have their edge instead.
class CalendarCellShadow extends StatelessWidget {
  const CalendarCellShadow({
    super.key,
    this.selected = false,
    required this.child,
  });

  final bool selected;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final marked = selected || CalendarTodayScope.of(context);
    return ButleryOutlinedBox(
      paintOnly: true,
      radius: AppDimensions.radiusControl,
      boxShadow: marked ? null : AppShadows.card(context),
      child: child,
    );
  }
}

/// What every cell of the table shares: the white plate, the radius and the
/// chosen state (rutnät E, Malin 2026-12-06). A cell never draws its own frame.
class CalendarCellFrame extends StatelessWidget {
  const CalendarCellFrame({
    super.key,
    required this.child,
    this.selected = false,
    this.fillWhenSelected = true,
    this.empty = false,
    this.platedByPress = false,
    this.padding = const EdgeInsets.all(AppDimensions.space8),
  });

  /// Tighter where seven days share the width, as in the slot picker.
  final EdgeInsets padding;

  final Widget child;
  final bool selected;

  /// The cell sits under an ink press whose Material already carries the plate;
  /// a plate here would cover the press (BUT-2205).
  final bool platedByPress;

  /// A place with no dish: a faint white plate and no edge.
  final bool empty;

  /// A cell that sits under an ink press keeps its fill off, or the fill
  /// would cover the press; the border alone then marks it chosen.
  final bool fillWhenSelected;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final plate = context.modeColors.surfaceCard;
    final marked = selected || (!empty && CalendarTodayScope.of(context));
    return ButleryOutlinedBox(
      color: selected && fillWhenSelected
          ? cs.surfaceContainerHighest
          : platedByPress
          ? null
          : empty
          ? plate.withValues(alpha: AppOpacity.onInk60)
          : plate,
      // A transparent edge keeps the cell's inner width the same as a marked one.
      borderColor: marked ? cs.onSurface : Colors.transparent,
      borderWidth: marked ? 1.5 : 1,
      boxShadow: marked || empty || platedByPress
          ? null
          : AppShadows.card(context),
      radius: AppDimensions.radiusControl,
      padding: padding,
      constraints: const BoxConstraints(minHeight: kCalendarCellMinHeight),
      child: child,
    );
  }
}
