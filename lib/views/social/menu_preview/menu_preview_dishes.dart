import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/menu/shared_week_table.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/shared_menu.dart';
import 'package:butlery/models/social/content_type.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/viewmodels/shared_content/menu_dish_credit_viewmodel.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/press_fill.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/section_heading.dart';
import 'package:butlery/widgets/common/state_widget.dart';
import 'package:butlery/widgets/menu/calendar/calendar_slot_cells.dart';
import 'package:butlery/widgets/menu/dish_credit_line.dart';
import 'package:butlery/widgets/social/report_content_dialog.dart';
import 'package:butlery/widgets/common/layout/word_fit.dart';

/// The dishes of a shared menu, grouped by category, each followed by its
/// creator's line when the creator opted in (BUT-2221). A share that carries
/// the sender's days opens on a week table.
class MenuPreviewDishes extends StatefulWidget {
  const MenuPreviewDishes({super.key, required this.sharedMenu, this.credits});

  final SharedMenu sharedMenu;

  /// Injected by tests; otherwise built from [sharedMenu].
  final MenuDishCreditViewModel? credits;

  @override
  State<MenuPreviewDishes> createState() => _MenuPreviewDishesState();
}

class _MenuPreviewDishesState extends State<MenuPreviewDishes> {
  late final MenuDishCreditViewModel _credits;

  @override
  void initState() {
    super.initState();
    _credits =
        widget.credits ?? MenuDishCreditViewModel(menu: widget.sharedMenu);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _credits.load();
    });
  }

  @override
  void dispose() {
    if (widget.credits == null) _credits.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<MenuDishCreditViewModel>.value(
      value: _credits,
      child: _MenuPreviewDishList(
        menuContent: widget.sharedMenu.menuSnapshot,
        week: SharedWeekTable.of(widget.sharedMenu),
      ),
    );
  }
}

// The rules take only ids of this shape; a dish with another id cannot be
// reported, so it gets no button.
final _reportableDishId = RegExp(r'^[A-Za-z0-9_-]{1,128}$');

bool _canReportDish(MenuDishCreditViewModel credits, Recipe dish) =>
    credits.canReport && _reportableDishId.hasMatch(dish.id);

class _MenuPreviewDishList extends StatelessWidget {
  const _MenuPreviewDishList({required this.menuContent, required this.week});

  final Map<String, List<Recipe>> menuContent;

  /// Null when the share carries no days; it is then the list alone.
  final SharedWeekTable? week;

  @override
  Widget build(BuildContext context) {
    final credits = context.watch<MenuDishCreditViewModel>();

    if (menuContent.isEmpty) {
      return SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.all(AppDimensions.space16),
          child: StateWidget.empty(
            title: context.l10n.menuNoRecipesInMenu,
            icon: ButleryIcons.utensils,
          ),
        ),
      );
    }

    // One row per dish, the category named on its first row, as the approved
    // picture lists day, dish and time. Under a week table a placed dish keeps
    // its row only for its creator's line, which is where it is reported.
    final week = this.week;
    final named = <String>{};
    final rows = <({String? category, Recipe recipe})>[
      for (final entry in menuContent.entries)
        for (final recipe in entry.value)
          if (week == null || !week.isPlaced(recipe.id))
            (
              category: named.add(entry.key) ? entry.key : null,
              recipe: recipe,
            )
          else if (credits.creditFor(recipe) != null)
            (category: null, recipe: recipe),
    ];
    final lead = week == null ? 0 : 1;
    return SliverList(
      delegate: SliverChildBuilderDelegate((context, index) {
        if (week != null && index == 0) return _WeekTable(week: week);
        final row = rows[index - lead];
        return _DishRow(
          category: row.category,
          recipe: row.recipe,
          credits: credits,
        );
      }, childCount: rows.length + lead),
    );
  }
}

/// The share on the sender's week, drawn as the week menu's calendar draws
/// it: the meals across, the days down, a dish's name in its cell.
class _WeekTable extends StatelessWidget {
  const _WeekTable({required this.week});

  final SharedWeekTable week;

  // As the calendar's day column: it follows the text scale up to 1.6.
  static double _dayColumnWidth(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.6);
    return AppDimensions.dayColumnBaseWidth * scale;
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: AppDimensions.responsiveContentPadding(
        context,
      ).add(const EdgeInsets.symmetric(vertical: AppDimensions.space12)),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final dayColumn = _dayColumnWidth(context);
          final cellWidth =
              (constraints.maxWidth -
                  dayColumn -
                  AppDimensions.space4 * MealSlot.values.length) /
              MealSlot.values.length;
          return CalendarCellWidth(
            width: cellWidth,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _header(context, dayColumn),
                for (final day in DayOfWeek.values)
                  Padding(
                    padding: const EdgeInsets.only(
                      bottom: AppDimensions.space4,
                    ),
                    child: IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: AppDimensions.space4,
                        children: [
                          SizedBox(
                            width: dayColumn,
                            child: _dayLabel(context, day),
                          ),
                          for (final slot in MealSlot.values)
                            Expanded(child: _cell(context, day, slot)),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _header(BuildContext context, double dayColumn) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppDimensions.space4),
      child: Row(
        children: [
          SizedBox(width: dayColumn + AppDimensions.space4),
          for (final slot in MealSlot.values)
            Expanded(
              child: Padding(
                padding: const EdgeInsetsDirectional.only(
                  start: AppDimensions.space8,
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: SectionHeading(slot.displayLabel),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _dayLabel(BuildContext context, DayOfWeek day) {
    final style = AppTextStyles.overline.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
      letterSpacing: 1,
    );
    return Padding(
      padding: const EdgeInsets.only(top: AppDimensions.space8),
      child: Text(day.displayLabel.toUpperCase(), style: style),
    );
  }

  Widget _cell(BuildContext context, DayOfWeek day, MealSlot slot) {
    final dishes = week.at(day, slot);
    if (dishes.isEmpty) {
      return const SizedBox(height: kCalendarCellMinHeight);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppDimensions.space4,
      children: [
        for (final dish in dishes)
          CalendarDishCell(
            title: dish.title,
            marks: const CalendarCellMarks(),
            semanticsLabel: context.l10n.a11yMenuPlanRecipeOpen,
            onTap: () =>
                Navigator.pushNamed(context, '/receptDetalj', arguments: dish),
          ),
      ],
    );
  }
}

class _DishRow extends StatelessWidget {
  const _DishRow({
    required this.category,
    required this.recipe,
    required this.credits,
  });

  final String? category;
  final Recipe recipe;
  final MenuDishCreditViewModel credits;

  static const double _categoryWidth = 72;

  // The day sits in its own column beside the dish. At large text the column
  // would take half the width and break the day's name, so it goes above.
  Widget _line(BuildContext context, ColorScheme cs, int? minutes) {
    final day = category == null
        ? null
        : Text(
            category!,
            style: AppTextStyles.labelMediumBold.copyWith(
              color: cs.onSurfaceVariant,
            ),
          );
    final dish = Padding(
      padding: const EdgeInsets.symmetric(vertical: AppDimensions.space8),
      child: Text(
        recipe.title,
        style: AppTextStyles.labelLargeBold.copyWith(color: cs.onSurface),
      ),
    );
    final time = minutes == null
        ? null
        : Text(
            '$minutes ${context.l10n.unitMinutesShort}',
            style: AppTextStyles.labelMedium.copyWith(
              color: cs.onSurfaceVariant,
            ),
          );
    if (isLargeText(context)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (day != null)
            Padding(
              padding: const EdgeInsets.only(top: AppDimensions.space8),
              child: day,
            ),
          Row(
            children: [
              Expanded(child: dish),
              if (time != null) ...[
                const SizedBox(width: AppDimensions.space8),
                time,
              ],
            ],
          ),
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        SizedBox(width: _categoryWidth, child: day),
        Expanded(child: dish),
        if (time != null) ...[
          const SizedBox(width: AppDimensions.space8),
          time,
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final minutes = recipe.timeMinutes;
    final credit = credits.creditFor(recipe);
    return Padding(
      padding: AppDimensions.responsiveContentPadding(context),
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: cs.outlineVariant)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              button: true,
              child: Material(
                type: MaterialType.transparency,
                child: PressFill(
                  surface: PressSurface.base,
                  child: InkWell(
                    onTap: () => Navigator.pushNamed(
                      context,
                      '/receptDetalj',
                      arguments: recipe,
                    ),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        minHeight: AppDimensions.minTouchTarget,
                      ),
                      child: _line(context, cs, minutes),
                    ),
                  ),
                ),
              ),
            ),
            if (credit != null)
              Padding(
                padding: EdgeInsetsDirectional.only(
                  start: isLargeText(context) ? 0 : _categoryWidth,
                  bottom: AppDimensions.space4,
                ),
                child: DishCreditLine(
                  userId: credit.userId,
                  displayName: credit.displayName,
                  onReport: _canReportDish(credits, recipe) && !credit.isViewer
                      ? () => ReportContentDialog.show(
                          context: context,
                          contentType: ContentType.menuDish,
                          contentId: credits.menuId,
                          contentOwnerId: credits.sharerId,
                          dishId: recipe.id,
                        )
                      : null,
                  onNotMine: _canReportDish(credits, recipe) && credit.isViewer
                      ? () async {
                          final filed = await ReportContentDialog.showNotMyDish(
                            context: context,
                            menuId: credits.menuId,
                            sharerId: credits.sharerId,
                            dishId: recipe.id,
                          );
                          if (filed) credits.withdrawOwnCredit(recipe.id);
                        }
                      : null,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
