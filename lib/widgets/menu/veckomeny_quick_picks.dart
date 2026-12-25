import 'package:clock/clock.dart';
import 'package:flutter/material.dart';

import 'package:butlery/models/menu/weekly_menu_plan.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/menu/menu_wish.dart';
import 'package:butlery/services/menu/usual_week.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/viewmodels/menu/week_fill_rest.dart';
import 'package:butlery/widgets/common/chips/butlery_filter_chip.dart';
import 'package:butlery/widgets/common/section_heading.dart';

/// What a ready-made wish puts in the prompt field. The fill is only valid
/// while the field still holds exactly [text]; the view enforces that.
@immutable
class MenuWishFill {
  const MenuWishFill({
    required this.text,
    required this.pantryFocus,
    required this.sourceId,
  });

  /// Parser input, so it stays Swedish whatever the UI language.
  final String text;
  final bool pantryFocus;

  /// Which chip made the fill, so that chip can show as selected.
  final String sourceId;

  @override
  bool operator ==(Object other) =>
      other is MenuWishFill &&
      other.text == text &&
      other.pantryFocus == pantryFocus &&
      other.sourceId == sourceId;

  @override
  int get hashCode => Object.hash(text, pantryFocus, sourceId);
}

/// Ready-made wishes on an empty week: a tap fills the prompt field and
/// leaves generating to the user, so the wish can be edited first. The rules
/// run over the user's own tagged recipes, with no AI call.
class VeckomenyQuickPicks extends StatelessWidget {
  const VeckomenyQuickPicks({
    super.key,
    required this.onPick,
    this.activeSourceId,
    this.lastWish,
    this.savedWishes = const [],
    this.onOpenAll,
    this.dinnerDays,
    this.dinnerCount,
  });

  static const String fastSourceId = 'builtin-fast';
  static const String safeSourceId = 'builtin-safe';
  static const String thriftSourceId = 'builtin-thrift';
  static const String pantrySourceId = 'builtin-pantry';
  static const String lastSourceId = 'last';

  static String savedSourceId(MenuWish wish) => 'wish:${wish.id}';

  final ValueChanged<MenuWishFill> onPick;

  /// The chip whose fill is still in the field, shown as selected.
  final String? activeSourceId;

  final LastMenuWish? lastWish;
  final List<MenuWish> savedWishes;

  /// Null leaves the "Alla …" chip out.
  final VoidCallback? onOpenAll;

  /// The usual week's middag days (meny-inkop 3d); null means every day.
  final Set<DayOfWeek>? dinnerDays;

  /// The middagar still open in the week on screen; "Snabb vecka" asks for
  /// that many. Null counts what is left of this week.
  final int? dinnerCount;

  /// One dinner for each middag day left of the ISO week, today included;
  /// with none left, one for each day left, which the suggestion then cuts
  /// to the usual week.
  @visibleForTesting
  static int dinnersLeftThisWeek([DateTime? now, Set<DayOfWeek>? dinnerDays]) {
    final today = (now ?? clock.now()).weekday;
    return UsualWeek.dinnersLeft(
      dinnerDays == null
          ? const {1, 2, 3, 4, 5, 6, 7}
          : {for (final d in dinnerDays) d.isoWeekday},
      todayWeekday: today,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final dinners = dinnerCount ?? dinnersLeftThisWeek(null, dinnerDays);
    final prompt = WeekFillRest.defaultWish(dinners);
    final fills = [
      (
        label: l10n.menuQuickFastTitle,
        fill: MenuWishFill(
          text: '$prompt snabba',
          pantryFocus: false,
          sourceId: fastSourceId,
        ),
      ),
      (
        label: l10n.menuQuickSafeTitle,
        fill: MenuWishFill(
          text: '$prompt säkra kort',
          pantryFocus: false,
          sourceId: safeSourceId,
        ),
      ),
      (
        label: l10n.menuQuickThriftTitle,
        fill: MenuWishFill(
          text: WeekFillRest.cheapWish(dinners),
          pantryFocus: false,
          sourceId: thriftSourceId,
        ),
      ),
      (
        label: l10n.menuQuickPantryTitle,
        fill: MenuWishFill(
          text: prompt,
          pantryFocus: true,
          sourceId: pantrySourceId,
        ),
      ),
      if (lastWish case final last?)
        (
          label: l10n.menuWishLastTitle,
          fill: MenuWishFill(
            text: last.text,
            pantryFocus: last.pantryFocus,
            sourceId: lastSourceId,
          ),
        ),
      for (final wish in savedWishes)
        (
          label: wish.name,
          fill: MenuWishFill(
            text: wish.text,
            pantryFocus: false,
            sourceId: savedSourceId(wish),
          ),
        ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeading(l10n.menuQuickPicksTitle),
        // One row that scrolls: the cut-off last chip says it goes on.
        SingleChildScrollView(
          key: const ValueKey('wish-chips-scroll'),
          scrollDirection: Axis.horizontal,
          child: Row(
            spacing: AppDimensions.space8,
            children: [
              for (final pick in fills)
                ButleryFilterChip(
                  key: ValueKey('wish-chip-${pick.fill.sourceId}'),
                  label: pick.label,
                  selected: activeSourceId == pick.fill.sourceId,
                  onSelected: (_) => onPick(pick.fill),
                ),
              if (onOpenAll != null)
                ButleryFilterChip(
                  key: const ValueKey('wish-chip-all'),
                  label: l10n.menuWishAllChip,
                  selected: false,
                  onSelected: (_) => onOpenAll!(),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
