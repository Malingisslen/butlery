/// The cells of the week table: an empty place, a dish, and the Övrigt cell.
///
/// Drawn after the sketch (approved picture
/// 21-veckomeny-v2-1): an empty place is a bare plus, a dish is a bordered
/// 8 dp cell with its name and the marks of [calendar_markers.dart] in the
/// corner. Who is home is not drawn as faces
/// here (B-40); it opens from a tap on the cell.
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/avatar_circle.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/layout/word_fit.dart';
import 'package:butlery/widgets/common/press_fill.dart';
import 'package:butlery/widgets/menu/calendar/calendar_drag.dart';
import 'package:butlery/widgets/menu/calendar/calendar_markers.dart';
import 'package:butlery/widgets/common/surfaces/butlery_outlined_box.dart';

/// Callback fired when an empty slot is tapped — orchestrator owns the
/// recipe-picker dialog flow.
typedef SlotTapCallback = void Function(DayOfWeek day, MealSlot slot);

/// Callback fired when a dish is opened — orchestrator owns navigation
/// routing. [presentServings] is the number of members home for this meal when
/// the lunch/middag slot has an explicit, non-empty presence selection, so
/// cooking mode can open pre-scaled to who is home. Null for övrigt, solo
/// accounts and unset or empty presence.
typedef RecipeNavCallback =
    void Function(String recipeId, {int? presentServings});

/// Callback fired when a meal's presence is asked for.
typedef PresenceTapCallback = void Function(DayOfWeek day, MealSlot slot);

/// The place a cell has to stay tappable: B-03.
const double kCalendarCellMinHeight = AppDimensions.minTouchTarget;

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

/// What a cell's frame takes of its width: padding and the thicker edge.
const double kCalendarCellChrome =
    AppDimensions.space16 + AppDimensions.borderWidthOutlinedEdge * 2;

/// What every cell of the table shares: the border, the radius and the chosen
/// state. A cell never draws its own frame.
class CalendarCellFrame extends StatelessWidget {
  const CalendarCellFrame({
    super.key,
    required this.child,
    this.selected = false,
    this.fillWhenSelected = true,
  });

  final Widget child;
  final bool selected;

  /// A cell that sits under an ink press keeps its fill off, or the fill
  /// would cover the press; the border alone then marks it chosen.
  final bool fillWhenSelected;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ButleryOutlinedBox(
      color: selected && fillWhenSelected ? cs.surfaceContainerHighest : null,
      borderColor: selected ? cs.onSurface : cs.outlineVariant,
      borderWidth: selected ? 1.5 : 1,
      radius: AppDimensions.radiusControl,
      padding: const EdgeInsets.all(AppDimensions.space8),
      constraints: const BoxConstraints(minHeight: kCalendarCellMinHeight),
      child: child,
    );
  }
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
        type: MaterialType.transparency,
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
                    child: plus,
                  )
                : ConstrainedBox(
                    constraints: const BoxConstraints(
                      minHeight: kCalendarCellMinHeight,
                    ),
                    child: plus,
                  ),
          ),
        ),
      ),
    );
  }
}

/// What the corner of a dish cell says.
class CalendarCellMarks {
  const CalendarCellMarks({
    this.isNew = false,
    this.allergenUnsafe = false,
    this.presentCount,
    this.placementOrder,
    this.lunchbox = false,
    this.unjudged = false,
    this.fixedDayBroken = false,
    this.swappedFrom,
    this.cookName,
  });

  final bool isNew;
  final bool allergenUnsafe;

  /// The cook's name on a household week, drawn as a letter box; null when
  /// nobody cooks or the name cannot be told.
  final String? cookName;

  /// Name of the dish "Byt rätt" replaced; null when none was.
  final String? swappedFrom;

  /// The dish does not clear the allergen demand of the fixed day on its
  /// place (BUT-2490).
  final bool fixedDayBroken;

  /// The lunch is a lunchbox (BUT-2486).
  final bool lunchbox;

  /// The dish could not be checked for allergens, so it is never drawn as
  /// safe (BUT-2486).
  final bool unjudged;

  /// How many are home; null when it is everyone.
  final int? presentCount;

  /// 1-based order of the automatic placement, or null.
  final int? placementOrder;

  /// Room the corner takes from the first line of the name. The dot overlays
  /// the line instead: it does not push the name aside. The swap mark has a
  /// line of its own under the name, where no word of the name can reach it,
  /// so the name keeps its type size in a narrow column.
  /// The widths are approximations of each mark's painted width, not derived
  /// from the text scale.
  double get reservedWidth =>
      (allergenUnsafe ? 18.0 : 0) +
      (unjudged ? 18.0 : 0) +
      (fixedDayBroken ? 18.0 : 0) +
      (lunchbox ? 18.0 : 0) +
      (presentCount != null ? 28.0 : 0) +
      (cookName != null ? AvatarCircleSize.inline.pixels : 0) +
      (placementOrder != null ? 14.0 : 0);
}

const double _kEdgeWidth = 4;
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
    this.changeNote,
    this.choiceNote,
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

  /// "Ändrad av Erik i dag" on a household week, under [meta].
  final String? changeNote;

  /// BUT-2483: "Margarin i stället för smör" under the name. One tap takes the
  /// choice back ([onChoiceTap]); the dish itself still opens on its own tap.
  final String? choiceNote;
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

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final style = AppTextStyles.calendarCell.copyWith(
      color: cs.onSurface,
      height: 1.15,
    );
    final cellWidth = CalendarCellWidth.maybeOf(context);
    final name = WholeWordText(
      extraCount > 0 ? '$title +$extraCount' : title,
      style: style,
      maxLines: maxTitleLines,
      width: cellWidth == null
          ? null
          : cellWidth -
                kCalendarCellChrome -
                marks.reservedWidth -
                (edgeColor == null ? 0 : _kEdgeRoom),
    );
    final corner = <Widget>[
      if (marks.placementOrder != null)
        PlacementOrderNumber(order: marks.placementOrder!),
      if (marks.lunchbox) const CalendarLunchboxMark(),
      if (marks.allergenUnsafe) const CalendarAllergenMark(),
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
      if (marks.isNew) const CalendarNewDot(),
    ];
    final cell = Semantics(
      label: semanticsLabel,
      value: semanticsValue,
      button: true,
      selected: selectionMode ? selected : null,
      child: Material(
        type: MaterialType.transparency,
        child: PressFill(
          surface: PressSurface.base,
          child: InkWell(
            borderRadius: BorderRadius.circular(AppDimensions.radiusControl),
            onTap: onTap,
            child: CalendarCellFrame(
              selected: selected,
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
                      end: selectionMode ? 0 : marks.reservedWidth,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        name,
                        if (marks.swappedFrom != null || meta != null)
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            spacing: AppDimensions.space4,
                            children: [
                              Expanded(
                                child: meta == null
                                    ? const SizedBox.shrink()
                                    : Text(
                                        meta!,
                                        style:
                                            (metaBold
                                                    ? AppTextStyles
                                                          .labelSmallBold
                                                    : AppTextStyles.labelSmall)
                                                .copyWith(
                                                  color: cs.onSurfaceVariant,
                                                ),
                                      ),
                              ),
                              if (marks.swappedFrom case final from?)
                                CalendarSwappedMark(from: from),
                            ],
                          ),
                        if (choiceNote case final text?)
                          _ChoiceRow(
                            text: text,
                            semanticsLabel: choiceSemanticsLabel,
                            onTap: selectionMode ? null : onChoiceTap,
                          ),
                        if (changeNote case final text?)
                          Text(
                            text,
                            key: const ValueKey('calendar-change-note'),
                            style: AppTextStyles.labelSmall.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                  PositionedDirectional(
                    top: 0,
                    end: 0,
                    child: selectionMode
                        ? ButleryIcon(
                            selected
                                ? ButleryIcons.checkSquare
                                : ButleryIcons.square,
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
    );
    final payload = dragPayload;
    if (selectionMode || payload == null) return cell;
    return wrapAsDraggable(context: context, payload: payload, child: cell);
  }
}

class _ChoiceRow extends StatelessWidget {
  const _ChoiceRow({
    required this.text,
    required this.semanticsLabel,
    required this.onTap,
  });

  final String text;
  final String? semanticsLabel;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final row = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ButleryIcon(
          ButleryIcons.swapHorizontal,
          size: AppDimensions.iconSize14,
          color: cs.onSurfaceVariant,
        ),
        const SizedBox(width: AppDimensions.space4),
        Flexible(
          child: Text(
            text,
            key: const ValueKey('calendar-choice-note'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyles.labelSmall.copyWith(
              color: cs.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
    if (onTap == null) return row;
    return Semantics(
      label: semanticsLabel,
      button: true,
      container: true,
      excludeSemantics: true,
      child: PressFill(
        surface: PressSurface.base,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: AppDimensions.space8),
            child: row,
          ),
        ),
      ),
    );
  }
}
