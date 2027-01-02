/// The cells of the week table: an empty place, a dish, and the Övrigt cell.
///
/// Drawn after the sketch (approved picture
/// 21-veckomeny-v2-1): an empty place is a bare plus, a dish is a bordered
/// 8 dp cell with its name and the marks of [calendar_markers.dart] in the
/// corner. Who is home is not drawn as faces
/// here (B-40); it opens from a tap on the cell.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/theme/app_opacity.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/avatar_circle.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/layout/word_fit.dart';
import 'package:butlery/widgets/common/press_fill.dart';
import 'package:butlery/widgets/menu/calendar/calendar_cell_marks.dart';
export 'package:butlery/widgets/menu/calendar/calendar_cell_marks.dart';
import 'package:butlery/widgets/menu/calendar/calendar_choice_note.dart';
import 'package:butlery/widgets/menu/calendar/calendar_cell_frame.dart';
export 'package:butlery/widgets/menu/calendar/calendar_cell_frame.dart';
import 'package:butlery/widgets/menu/calendar/calendar_drag.dart';

import 'package:butlery/widgets/menu/calendar/calendar_markers.dart';

/// Callback fired when an empty slot is tapped — orchestrator owns the
/// recipe-picker dialog flow.
typedef SlotTapCallback = void Function(DayOfWeek day, MealSlot slot);

/// Callback fired when a dish is opened — orchestrator owns navigation
/// routing. [presentServings] is the number of members home for this meal when
/// the lunch/middag slot has an explicit, non-empty presence selection, so
/// cooking mode can open pre-scaled to who is home. Null for övrigt, solo
/// accounts and unset or empty presence.
typedef RecipeNavCallback =
    void Function(WeeklyMenuPlanEntry entry, {int? presentServings});

/// Callback fired when a meal's presence is asked for.
typedef PresenceTapCallback = void Function(DayOfWeek day, MealSlot slot);

/// The width a week grid gives each cell, for the text in it to be sized
/// against. The grid sits in an `IntrinsicHeight`, which cannot host a
/// `LayoutBuilder`, so it measures once outside it and passes the width down.
class CalendarCellWidth extends InheritedWidget {
  const CalendarCellWidth({
    super.key,
    required this.width,
    required super.child,
  });

  final double width;

  static double? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<CalendarCellWidth>()?.width;

  @override
  bool updateShouldNotify(CalendarCellWidth old) => width != old.width;
}

/// A place with no dish: a plus the whole cell answers to.
class CalendarEmptyCell extends StatelessWidget {
  const CalendarEmptyCell({
    super.key,
    required this.day,
    required this.slot,
    required this.onTap,
    this.onLongPress,
    this.lit = false,
  });

  final DayOfWeek day;
  final MealSlot slot;
  final SlotTapCallback onTap;
  final VoidCallback? onLongPress;

  /// "Jag placerar själv": a dish in the tray fits here, so a tap places one.
  /// Drawn with the chosen edge and an ink plus.
  final bool lit;

  @override
  Widget build(BuildContext context) {
    // BUT-403: enum `name` (not displayLabel) keeps the identifier stable
    // across locale changes.
    final identifier = 'menu-slot-${day.name}-${slot.name}';
    final cs = Theme.of(context).colorScheme;
    final plus = Center(
      child: ButleryIcon(
        ButleryIcons.plus,
        size: AppDimensions.iconSizeM,
        color: lit ? cs.onSurface : cs.onSurfaceVariant,
      ),
    );
    return Semantics(
      identifier: identifier,
      button: true,
      label: lit
          ? context.l10n.a11yPlacementCell(day.displayLabel, slot.displayLabel)
          : context.l10n.a11yWeeklyMenuAddDish(
              slot.displayLabel,
              day.displayLabel,
            ),
      excludeSemantics: true,
      onTap: () => onTap(day, slot),
      child: Material(
        color: lit
            ? Colors.transparent
            : context.modeColors.surfaceCard.withValues(
                alpha: AppOpacity.onInk60,
              ),
        borderRadius: BorderRadius.circular(AppDimensions.radiusControl),
        child: PressFill(
          surface: PressSurface.base,
          child: InkWell(
            key: ValueKey('test-$identifier'),
            borderRadius: BorderRadius.circular(AppDimensions.radiusControl),
            onTap: () => onTap(day, slot),
            onLongPress: onLongPress,
            // The chosen frame keeps its fill off so the press stays visible.
            child: lit
                ? CalendarCellFrame(
                    selected: true,
                    fillWhenSelected: false,
                    platedByPress: true,
                    child: plus,
                  )
                : CalendarCellFrame(
                    empty: true,
                    platedByPress: true,
                    child: plus,
                  ),
          ),
        ),
      ),
    );
  }
}

const double _kEdgeWidth = 4;
const double _kSecondLineMarkRoom =
    AppDimensions.iconSize14 + AppDimensions.space4;
const double _kEdgeRoom = _kEdgeWidth + AppDimensions.space8;

/// A dish in a lunch or middag place, or the one dish of an Övrigt place.
class CalendarDishCell extends StatelessWidget {
  const CalendarDishCell({
    super.key,
    required this.title,
    required this.marks,
    required this.semanticsLabel,
    required this.onTap,
    this.semanticsValue,
    this.extraCount = 0,
    this.selectionMode = false,
    this.selected = false,
    this.dragPayload,
    this.maxTitleLines,
    this.meta,
    this.metaBold = false,
    this.metaIcon,
    this.metaSemanticsLabel,
    this.choiceNote,
    this.moreChoices = 0,
    this.onChoiceTap,
    this.choiceSemanticsLabel,
    this.edgeColor,
  });

  static const Key cookKey = ValueKey('calendar-cook-mark');

  final String title;
  final CalendarCellMarks marks;
  final String semanticsLabel;
  final String? semanticsValue;

  /// Dishes beyond the first in an Övrigt place, written "+N" after the name.
  final int extraCount;

  /// A quiet second line: how many eat, or what a lunchbox holds. Bold when it
  /// differs from the household.
  final String? meta;
  final bool metaBold;

  /// Drawn before [meta]: a party's middag (BUT-2546).
  final IconData? metaIcon;

  /// What a screen reader hears in place of [meta].
  final String? metaSemanticsLabel;

  /// BUT-2483: "Margarin i stället för smör" under the name. One tap takes the
  /// choice back ([onChoiceTap]); the dish itself still opens on its own tap.
  final String? choiceNote;
  final int moreChoices;
  final VoidCallback? onChoiceTap;
  final String? choiceSemanticsLabel;

  /// A lunchbox is marked by a left edge: grey from the fridge or freezer, a
  /// colour from the middag it was made from.
  final Color? edgeColor;

  /// Caps the name with an ellipsis; null lets a long name grow the cell.
  final int? maxTitleLines;
  final bool selectionMode;
  final bool selected;
  final VoidCallback onTap;

  /// Drag is suppressed in selection mode so the two gestures do not fight
  /// over one cell, and for a place that holds more than one dish.
  final CalendarDragPayload? dragPayload;

  /// A count beside [metaIcon] stays on one line; other meta may wrap between
  /// words.
  double _metaNeeds(BuildContext context, TextStyle style) {
    final word = widestWord(context, [meta!], style);
    if (metaIcon == null) return word;
    final drawn = DefaultTextStyle.of(context).style.merge(style);
    final line = singleLineWidth(context, meta!.split('\n').first, drawn);
    return math.max(word, line);
  }

  /// Whether the first line of [shownTitle] runs into a dot in the corner.
  bool _nameReachesDot(
    BuildContext context,
    String shownTitle,
    TextStyle style,
    double fullWidth,
  ) {
    // The Material under this context gives the name its ambient style.
    final drawn = Theme.of(context).textTheme.bodyMedium!.merge(style);
    // An unmarked cell has a thinner edge than kCalendarCellChrome counts.
    final room = selected || CalendarTodayScope.of(context)
        ? fullWidth
        : fullWidth + (AppDimensions.borderWidthOutlinedEdge - 1) * 2;
    final fitted = wordFitScale(context, shownTitle, drawn, fullWidth);
    final line = firstLineWidth(
      context,
      shownTitle,
      drawn,
      maxWidth: room,
      scaler: fitted == null ? null : TextScaler.linear(fitted),
      maxLines: maxTitleLines,
    );
    return line > room - CalendarNewDot.size;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final style = AppTextStyles.calendarCell.copyWith(
      color: cs.onSurface,
      height: 1.15,
    );
    final cellWidth = CalendarCellWidth.maybeOf(context);
    final fullWidth = cellWidth == null
        ? null
        : cellWidth -
              kCalendarCellChrome -
              (edgeColor == null ? 0 : _kEdgeRoom);
    final shownTitle = extraCount > 0 ? '$title +$extraCount' : title;
    final cornerWidth = marks.drawnWidth(context);
    // A long word beside a number or beside several marks would be drawn too
    // small to read, so the corner takes a line of its own over the name.
    // It also moves when a word of the second line would otherwise be broken
    // between letters.
    final largeText = isLargeText(context);
    final metaStyle =
        (metaBold ? AppTextStyles.labelSmallBold : AppTextStyles.labelSmall)
            .copyWith(color: cs.onSurfaceVariant);
    final swapOnSecondLine =
        marks.swappedFrom != null || marks.dishSwap && choiceNote == null;
    // A dot alone in the corner reserves no width, so it moves under the name
    // instead of covering its end.
    final dotOnSecondLine =
        !selectionMode &&
        marks.isNew &&
        cornerWidth == 0 &&
        fullWidth != null &&
        _nameReachesDot(context, shownTitle, style, fullWidth);
    final secondLineMarks =
        (dotOnSecondLine ? CalendarNewDot.size + AppDimensions.space4 : 0.0) +
        (swapOnSecondLine ? _kSecondLineMarkRoom : 0.0) +
        (marks.leftovers ? _kSecondLineMarkRoom : 0.0) +
        (metaIcon == null ? 0.0 : _kSecondLineMarkRoom);
    final cornerOnOwnLine =
        !selectionMode &&
        cornerWidth > 0 &&
        fullWidth != null &&
        ((marks.placementOrder != null ||
                    marks.isNew ||
                    marks.holdsSeveralMarks ||
                    largeText) &&
                widestWord(context, [shownTitle], style) >
                    fullWidth - cornerWidth ||
            meta != null &&
                _metaNeeds(context, metaStyle) >
                    fullWidth - cornerWidth - secondLineMarks);
    final cornerRoom = selectionMode || cornerOnOwnLine ? 0.0 : cornerWidth;
    final metaWidth = fullWidth == null
        ? null
        : fullWidth - cornerRoom - secondLineMarks;
    final name = WholeWordText(
      shownTitle,
      style: style,
      maxLines: maxTitleLines,
      width: fullWidth == null ? null : fullWidth - cornerRoom,
    );
    final metaText = meta == null
        ? null
        : metaWidth != null
        ? WholeWordText(meta!, style: metaStyle, width: metaWidth)
        : Text(meta!, style: metaStyle);
    final corner = <Widget>[
      if (marks.placementOrder != null)
        PlacementOrderNumber(order: marks.placementOrder!),
      if (marks.lunchbox) const CalendarLunchboxMark(),
      if (marks.allergenUnsafe) CalendarAllergenMark(party: marks.party),
      if (marks.fixedDayBroken) const CalendarFixedDayMark(),
      if (marks.unjudged) const CalendarUnjudgedMark(),
      if (marks.presentCount != null)
        CalendarPresenceMark(count: marks.presentCount!),
      if (marks.cookName case final cook?)
        AvatarCircle(
          key: CalendarDishCell.cookKey,
          displayName: cook,
          size: AvatarCircleSize.inline,
          announceName: true,
        ),
      if (marks.changeNote case final note?) CalendarChangedDot(note: note),
      if (marks.isNew && !dotOnSecondLine) const CalendarNewDot(),
    ];
    final cell = Semantics(
      label: semanticsLabel,
      value: semanticsValue,
      button: true,
      selected: selectionMode ? selected : null,
      child: CalendarCellShadow(
        selected: selected,
        child: Material(
          color: context.modeColors.surfaceCard,
          borderRadius: BorderRadius.circular(AppDimensions.radiusControl),
          child: PressFill(
            surface: PressSurface.base,
            child: InkWell(
              borderRadius: BorderRadius.circular(AppDimensions.radiusControl),
              onTap: onTap,
              child: CalendarCellFrame(
                selected: selected,
                platedByPress: true,
                child: Stack(
                  children: [
                    if (edgeColor case final color?)
                      PositionedDirectional(
                        start: 0,
                        top: 0,
                        bottom: 0,
                        width: _kEdgeWidth,
                        child: ColoredBox(color: color),
                      ),
                    Padding(
                      padding: EdgeInsetsDirectional.only(
                        start: edgeColor == null ? 0 : _kEdgeRoom,
                        end: cornerRoom,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (cornerOnOwnLine)
                            Align(
                              alignment: AlignmentDirectional.centerEnd,
                              child: Wrap(
                                alignment: WrapAlignment.end,
                                spacing: AppDimensions.space4,
                                children: corner,
                              ),
                            ),
                          // The choice row under it already draws this mark.
                          if (marks.dishSwap && choiceNote != null)
                            Semantics(
                              label: context.l10n.calendarLegendDishSwap,
                              child: name,
                            )
                          else
                            name,
                          if (swapOnSecondLine ||
                              meta != null ||
                              marks.leftovers ||
                              dotOnSecondLine)
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              spacing: AppDimensions.space4,
                              children: [
                                if (metaIcon case final icon?)
                                  ExcludeSemantics(
                                    child: ButleryIcon(
                                      icon,
                                      size: AppDimensions.iconSize14,
                                      color: cs.onSurfaceVariant,
                                    ),
                                  ),
                                Expanded(
                                  child: switch (metaSemanticsLabel) {
                                    final label? when metaText != null =>
                                      Semantics(
                                        label: label,
                                        excludeSemantics: true,
                                        child: metaText,
                                      ),
                                    _ => metaText ?? const SizedBox.shrink(),
                                  },
                                ),
                                if (marks.leftovers) const LeftoverMark(),
                                if (swapOnSecondLine)
                                  CalendarSwappedMark(
                                    from: marks.swappedFrom,
                                    inDish: marks.dishSwap,
                                  ),
                                if (dotOnSecondLine) const CalendarNewDot(),
                              ],
                            ),
                          if (choiceNote case final text?)
                            CalendarChoiceRow(
                              text: text,
                              more: moreChoices,
                              semanticsLabel: choiceSemanticsLabel,
                              onTap: selectionMode ? null : onChoiceTap,
                            ),
                        ],
                      ),
                    ),
                    if (!cornerOnOwnLine)
                      PositionedDirectional(
                        top: 0,
                        end: 0,
                        child: selectionMode
                            ? ButleryIcon(
                                selected
                                    ? ButleryIcons.circleCheck
                                    : ButleryIcons.circle,
                                size: AppDimensions.iconSize14,
                                color: cs.secondary,
                              )
                            : Row(
                                mainAxisSize: MainAxisSize.min,
                                spacing: AppDimensions.space4,
                                children: corner,
                              ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final payload = dragPayload;
    if (selectionMode || payload == null) return cell;
    return wrapAsDraggable(context: context, payload: payload, child: cell);
  }
}
