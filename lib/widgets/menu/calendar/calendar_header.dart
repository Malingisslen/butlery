/// Week navigation header + overflow tray for the weekly-menu calendar.
///
/// Extracted from `calendar_cells.dart` (BUT-542) to keep that file under
/// the 500-line ceiling. The widgets are agnostic to the orchestrator's
/// Provider/routing concerns — nav callbacks + overflow payload are injected.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/common/buttons/butlery_close_button.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/widgets/common/chips/butlery_action_chip.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart'
    show WeeklyMenuOverflowReason;
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/feedback/partial_outcome.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/menus/butlery_menu.dart';
import 'package:butlery/widgets/menu/calendar/calendar_drag.dart';

const double _kNavIconWidth = 48;

/// A text button is wider than the icon button the estimate counts it as.
const double _kTodayExtraWidth = 48;

enum _WeekAction { select, copy, clear }

/// Measured text can come out a pixel or two narrower than it paints.
const double _kLabelSlack = AppDimensions.space8;

Widget _navIcon({
  required IconData icon,
  required Color color,
  required VoidCallback? onPressed,
  required String tooltip,
}) {
  return AppIconButton(
    icon: icon,
    color: color,
    onPressed: onPressed,
    semanticLabel: tooltip,
  );
}

class WeekNavHeader extends StatelessWidget {
  /// "Vecka 31", set bold, and the dates under it.
  final String title;
  final String range;
  final VoidCallback onPrev;
  final VoidCallback onNext;

  /// Optional "Rensa veckan" callback. When provided, a trash icon button
  /// is shown on the trailing side so the user can clear the visible week.
  final VoidCallback? onClearWeek;

  /// BUT-1043: optional "Kopiera denna vecka → nästa vecka" callback. Shown
  /// as a copy icon when the visible week has entries to copy forward.
  final VoidCallback? onCopyWeek;

  /// BUT-1043: optional "Välj flera att flytta" callback that opens
  /// multi-select mode. Shown when there are entries to select+move.
  final VoidCallback? onSelectMode;

  /// Shown only when the visible week is not the current one.
  final VoidCallback? onToday;

  const WeekNavHeader({
    super.key,
    required this.title,
    required this.range,
    required this.onPrev,
    required this.onNext,
    this.onClearWeek,
    this.onCopyWeek,
    this.onSelectMode,
    this.onToday,
  });

  /// Key of the week label.
  static const Key labelKey = ValueKey('week-nav-label');

  /// Key of the "Till i dag" button.
  static const Key todayKey = ValueKey('week-nav-today');

  /// Key of the week's overflow menu.
  static const Key weekActionsKey = ValueKey('week-nav-more');

  /// Key of the second row that holds the week actions when they do not fit
  /// beside the label.
  static const Key actionsRowKey = ValueKey('week-nav-actions-row');

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final titleStyle = AppTextStyles.labelLargeBold.copyWith(
      color: cs.onSurface,
    );
    final rangeStyle = AppTextStyles.labelMedium.copyWith(
      color: cs.onSurfaceVariant,
    );
    // What is done seldom shares one overflow menu, as in the root bar, so
    // the label keeps its room.
    final actions = <Widget>[
      if (onToday != null)
        ButleryTextButton(
          key: todayKey,
          label: context.l10n.weeklyMenuToTodayAction,
          onPressed: onToday,
        ),
      if (onSelectMode != null || onCopyWeek != null || onClearWeek != null)
        ButleryMenu<_WeekAction>(
          key: weekActionsKey,
          semanticLabel: context.l10n.rootBarMoreActions,
          onSelected: (action) => switch (action) {
            _WeekAction.select => onSelectMode?.call(),
            _WeekAction.copy => onCopyWeek?.call(),
            _WeekAction.clear => onClearWeek?.call(),
          },
          choices: [
            if (onSelectMode != null)
              ButleryMenuChoice<_WeekAction>(
                value: _WeekAction.select,
                icon: ButleryIcons.listCheck,
                label: context.l10n.weeklyMenuSelectAction,
              ),
            if (onCopyWeek != null)
              ButleryMenuChoice<_WeekAction>(
                value: _WeekAction.copy,
                icon: ButleryIcons.copy,
                label: context.l10n.weeklyMenuCopyToNextAction,
              ),
            if (onClearWeek != null)
              ButleryMenuChoice<_WeekAction>(
                value: _WeekAction.clear,
                icon: ButleryIcons.trash2,
                label: context.l10n.weeklyMenuClearWeekAction,
                danger: true,
                dividerBefore: true,
              ),
          ],
        ),
    ];
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: cs.outlineVariant)),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          // The drawing puts the week actions on the label's row. On a narrow
          // phone or with large text that leaves the label too little room, so
          // the actions then move to a second row and the label keeps the
          // width between the chevrons.
          double widthOf(String text, TextStyle style) {
            final painter = TextPainter(
              text: TextSpan(
                text: text,
                style: DefaultTextStyle.of(context).style.merge(style),
              ),
              textDirection: Directionality.of(context),
              textScaler: MediaQuery.textScalerOf(context),
              maxLines: 1,
            )..layout();
            final width = painter.width;
            painter.dispose();
            return width;
          }

          final labelWidth = math.max(
            widthOf(title, titleStyle),
            widthOf(range, rangeStyle),
          );
          // The text button grows with the text size, so its width is
          // measured; the constant is the least it is counted as.
          final todayExtra = onToday == null
              ? 0.0
              : math.max(
                  _kTodayExtraWidth,
                  widthOf(context.l10n.weeklyMenuToTodayAction, titleStyle) +
                      2 * AppDimensions.space16 +
                      _kLabelSlack -
                      _kNavIconWidth,
                );
          final roomInline =
              constraints.maxWidth -
              (2 + actions.length) * _kNavIconWidth -
              todayExtra;
          final inline = roomInline >= labelWidth + _kLabelSlack;

          final label = Column(
            key: labelKey,
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(title, style: titleStyle),
              Text(range, style: rangeStyle),
            ],
          );
          final navRow = Row(
            children: [
              _navIcon(
                icon: ButleryIcons.chevronLeft,
                color: cs.onSurface,
                onPressed: onPrev,
                tooltip: context.l10n.weeklyMenuPrevWeek,
              ),
              // A Flexible beside the Spacer would split the free width
              // evenly and wrap "Vecka 42", so inline the label takes the
              // width it measures.
              if (inline)
                SizedBox(width: labelWidth + _kLabelSlack, child: label)
              else
                Flexible(child: label),
              _navIcon(
                icon: ButleryIcons.chevronRight,
                color: cs.onSurface,
                onPressed: onNext,
                tooltip: context.l10n.weeklyMenuNextWeek,
              ),
              if (inline) ...[const Spacer(), ...actions],
            ],
          );
          if (inline || actions.isEmpty) return navRow;
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              navRow,
              Row(
                key: actionsRowKey,
                mainAxisAlignment: MainAxisAlignment.end,
                children: actions,
              ),
            ],
          );
        },
      ),
    );
  }
}

/// BUT-1043: action bar shown while multi-select mode is active. Renders the
/// live selection count plus "Flytta" and a cancel affordance. Stateless —
/// the orchestrator owns the move-picker flow and cancel callback.
class SelectionActionBar extends StatelessWidget {
  final int selectedCount;
  final VoidCallback onMove;
  final VoidCallback onCancel;

  const SelectionActionBar({
    super.key,
    required this.selectedCount,
    required this.onMove,
    required this.onCancel,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppDimensions.space16,
        vertical: AppDimensions.space8,
      ),
      decoration: BoxDecoration(
        color: cs.primaryContainer,
        border: Border(
          bottom: BorderSide(
            color: cs.onSurface,
            width: AppDimensions.borderWidthEmphasis,
          ),
        ),
      ),
      child: Row(
        children: [
          ButleryCloseButton(
            semanticLabel: context.l10n.commonCancel,
            color: cs.onPrimaryContainer,
            onPressed: onCancel,
          ),
          Expanded(
            child: Text(
              context.l10n.weeklyMenuSelectionCount(selectedCount),
              style: AppTextStyles.titleSmall.copyWith(
                color: cs.onPrimaryContainer,
              ),
            ),
          ),
          ButleryTextButton(
            label: context.l10n.weeklyMenuMoveSelectionAction,
            icon: ButleryIcons.move,
            onPressed: selectedCount > 0 ? onMove : null,
          ),
        ],
      ),
    );
  }
}

/// P5-U23: the tray of recipes that did not fit
///
/// It is a partial outcome of a bulk placement, so it takes the shared I-29
/// form ([PartialOutcome]: surface.raised with a warning edge
/// ). It
/// - counts in recipes: "2 av 5 rätter placerade";
/// - says why the rest did not fit and that it stays
///   until placed ("ett arbetsförråd, inte en notis");
/// - names each recipe as written, never re-cased
/// - shows each recipe as a chip; a tap opens that dish's sheet (Brickan C,
///   Malin 2026-12-07), where next week is offered per dish;
/// - comes back quietly after a restart and can be emptied with "Släng
///   resten" (Q5-01 = A, produktbeslut 2026-09-24), which the caller follows
///   with a 7 s Ångra.
///
/// The chips stay draggable into the week with a long press (OverflowPayload).
/// Holding a suggestion the user places by hand ([placing]), it says that
/// a tap on a lit place puts a dish there.
class OverflowTray extends StatelessWidget {
  final List<Recipe> overflow;

  /// How many of [totalCount] have a place.
  final int placedCount;

  /// How many recipes the placement was given.
  final int totalCount;

  /// Why the rest did not fit. Null for a tray whose reason is unknown.
  final WeeklyMenuOverflowReason? reason;

  /// The week dish a replacement just put in the tray; the text then says
  /// that instead of the reason.
  final String? displacedTitle;

  /// A tap on a chip. Null leaves the chips drag-only.
  final ValueChanged<Recipe>? onTapDish;

  /// "Släng resten" (Q5-01). Null hides it.
  final VoidCallback? onDiscard;

  /// "Jag placerar själv" (Malin 2026-12-07): the calendar lights the free
  /// places the dishes fit.
  final bool placing;

  const OverflowTray({
    super.key,
    required this.overflow,
    required this.placedCount,
    required this.totalCount,
    this.reason,
    this.displacedTitle,
    this.onTapDish,
    this.onDiscard,
    this.placing = false,
  });

  /// Key of the "Släng resten" action.
  static const Key discardKey = ValueKey('overflow-tray-discard');

  /// Key of the chip for the recipe with [recipeId].
  static Key chipKey(String recipeId) => ValueKey('overflow-chip-$recipeId');

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final why = reason;
    final displaced = displacedTitle;
    final message = [
      if (displaced != null)
        l.weeklyMenuOverflowDisplaced(displaced)
      else ...[
        if (why != null)
          l.weeklyMenuOverflowReason(
            IsoWeekUtils.isoWeekNumber(why.weekStart),
          ),
        if (why != null && why.pastDaysSkipped) l.weeklyMenuOverflowPastDays,
        if (why != null && why.allergenBlocked) l.weeklyMenuOverflowAllergen,
        placing ? l.weeklyMenuPlaceSelfHint : l.weeklyMenuOverflowKeep,
      ],
      if (onTapDish != null) l.weeklyMenuOverflowTapHint,
    ].join(' ');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppDimensions.space8),
      child: PartialOutcome(
        title: l.weeklyMenuOverflowPlacedCount(placedCount, totalCount),
        message: message,
        actions: [
          // Interpretation: the drawing (#vmbdelvis) has no discard action;
          // the label is the decided "Släng resten".
          if (onDiscard != null)
            ButleryTextButton(
              key: discardKey,
              label: l.weeklyMenuOverflowDiscardAction,
              onPressed: onDiscard,
            ),
        ],
        child: Wrap(
          spacing: AppDimensions.space4,
          runSpacing: AppDimensions.space4,
          children: [
            for (final recipe in overflow)
              wrapAsDraggable(
                context: context,
                payload: OverflowPayload(recipe),
                child: ButleryActionChip(
                  key: chipKey(recipe.id),
                  label: recipe.title,
                  onPressed: onTapDish == null
                      ? null
                      : () => onTapDish!(recipe),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
