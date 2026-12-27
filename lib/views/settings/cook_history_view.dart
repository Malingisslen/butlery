import 'dart:async';

import 'package:flutter/material.dart';
import 'package:butlery/core/utils/contextual_time_formatter.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import 'package:butlery/widgets/common/list/card_row.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/menu/guest_needs.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/cook_history_viewmodel.dart';
import 'package:butlery/views/more/more_area_scaffold.dart';
import 'package:butlery/views/recipe_detail/handlers/cooked_finish_flow.dart';
import 'package:butlery/views/recipe_detail/recipe_guest_lookup.dart';
import 'package:butlery/widgets/common/butlery_link.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/widgets/common/chips/butlery_filter_chip.dart';
import 'package:butlery/widgets/common/indicators/plate_line.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';
import 'package:butlery/widgets/common/list/butlery_item_row.dart';
import 'package:butlery/widgets/common/recipe_thumbnail.dart';
import 'package:butlery/widgets/common/state_widget.dart';

/// Mer › Lagade recept: every cook, newest first, with the recipes cooked
/// most often on top.
class CookHistoryView extends StatefulWidget {
  const CookHistoryView({super.key});

  @override
  State<CookHistoryView> createState() => _CookHistoryViewState();
}

class _CookHistoryViewState extends State<CookHistoryView> {
  late final CookHistoryViewModel _vm;

  @override
  void initState() {
    super.initState();
    _vm = CookHistoryViewModel()..load();
  }

  @override
  void dispose() {
    _vm.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<CookHistoryViewModel>.value(
      value: _vm,
      child: const _CookHistoryContent(),
    );
  }
}

class _CookHistoryContent extends StatefulWidget {
  const _CookHistoryContent();

  @override
  State<_CookHistoryContent> createState() => _CookHistoryContentState();
}

class _CookHistoryContentState extends State<_CookHistoryContent> {
  /// The row whose "Laga igen" is reading the week, while it does.
  Key? _opening;

  /// Cooks [recipe] with the warnings its guests need (V-257). The context is
  /// this page's, not the row's: a row can go away while Ångra is still on
  /// screen.
  Future<void> _cookAgain(Key row, Recipe recipe) async {
    if (_opening != null) return;
    final vm = context.read<CookHistoryViewModel>();
    setState(() => _opening = row);
    final GuestNeeds? needs;
    try {
      needs = await guestNeedsFromWeek(recipe);
    } finally {
      if (mounted) setState(() => _opening = null);
    }
    if (!mounted) return;
    await CookedFinishFlow.cook(
      context,
      recipe,
      variants: null,
      guestNeeds: needs,
      onCooksChanged: vm.refresh,
    );
  }

  _CookRow _row(
    Key key, {
    required Recipe? recipe,
    required String title,
    required String subtitle,
  }) => _CookRow(
    key: key,
    recipe: recipe,
    title: title,
    subtitle: subtitle,
    opening: _opening == key,
    onCookAgain: (recipe) => unawaited(_cookAgain(key, recipe)),
  );

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final vm = context.watch<CookHistoryViewModel>();

    if (vm.isLoading) {
      return MoreAreaScaffold(
        title: l10n.cookHistoryTitle,
        sections: [StateWidget.loading(message: l10n.loadingRecipes)],
      );
    }
    if (vm.hasFailed && vm.entries.isEmpty) {
      return MoreAreaScaffold(
        title: l10n.cookHistoryTitle,
        sections: [
          StateWidget.error(
            message: l10n.cookHistoryLoadError,
            actionLabel: l10n.cookHistoryRetry,
            onAction: vm.load,
          ),
        ],
      );
    }

    final entries = vm.entries;
    final frequent = vm.frequent;
    final locale = l10n.localeName;
    String shortDate(DateTime date) =>
        ContextualTimeFormatter.shortDate(date, localeName: locale);
    final monthFormat = DateFormat.yMMMM(locale);

    // The list arrives newest first, so one pass groups it by month.
    final months = <String, List<CookHistoryEntry>>{};
    for (final e in entries) {
      months.putIfAbsent(monthFormat.format(e.event.cookedAt), () => []).add(e);
    }

    return MoreAreaScaffold(
      title: l10n.cookHistoryTitle,
      sections: [
        Padding(
          padding: const EdgeInsets.only(top: AppDimensions.space8),
          child: Wrap(
            spacing: AppDimensions.space8,
            runSpacing: AppDimensions.space8,
            children: [
              for (final f in CookHistoryFilter.values)
                ButleryFilterChip(
                  label: _filterLabel(l10n, f),
                  selected: vm.filter == f,
                  onSelected: (_) => vm.setFilter(f),
                ),
            ],
          ),
        ),
        if (vm.entries.isEmpty && vm.filter == CookHistoryFilter.all)
          StateWidget.empty(
            title: l10n.cookHistoryEmptyTitle,
            subtitle: l10n.cookHistoryEmptyBody,
          )
        else ...[
          if (frequent.isNotEmpty && vm.filter == CookHistoryFilter.all)
            ButleryListSection(
              title: l10n.cookHistoryFrequent,
              rows: [
                for (final r in frequent)
                  _row(
                    ValueKey('cook-frequent-${r.id}'),
                    recipe: r,
                    title: r.title,
                    subtitle: l10n.cookHistoryFrequentSubtitle(
                      r.cookCount,
                      r.lastCookedAt == null ? '' : shortDate(r.lastCookedAt!),
                    ),
                  ),
              ],
            ),
          for (final month in months.entries)
            ButleryListSection(
              title: month.key,
              rows: [
                for (final e in month.value)
                  _row(
                    ValueKey('cook-event-${e.event.id}'),
                    recipe: e.recipe,
                    title: e.title ?? l10n.cookHistoryUnknownRecipe,
                    subtitle: _subtitle(l10n, e, shortDate),
                  ),
              ],
            ),
          if (vm.hasMore)
            Padding(
              padding: const EdgeInsets.symmetric(
                vertical: AppDimensions.space16,
              ),
              child: ActionButtons.outlinedButton(
                context,
                label: l10n.cookHistoryLoadMore,
                onPressed: vm.isLoadingMore ? null : vm.loadMore,
                isExpanded: true,
              ),
            ),
        ],
      ],
    );
  }

  static String _filterLabel(AppLocalizations l10n, CookHistoryFilter f) {
    switch (f) {
      case CookHistoryFilter.all:
        return l10n.cookHistoryFilterAll;
      case CookHistoryFilter.favorites:
        return l10n.cookHistoryFilterFavorites;
      case CookHistoryFilter.lastMonth:
        return l10n.cookHistoryFilterMonth;
    }
  }

  static String _rating(num rating, String locale) =>
      NumberFormat('0.#', locale).format(rating);

  static String _subtitle(
    AppLocalizations l10n,
    CookHistoryEntry e,
    String Function(DateTime) date,
  ) {
    final rating = e.rating;
    final head = rating == null
        ? date(e.event.cookedAt)
        : l10n.cookHistoryEventRated(
            date(e.event.cookedAt),
            _rating(rating, l10n.localeName),
          );
    final note = e.event.note;
    return note == null ? head : '$head\n${l10n.cookHistoryNote(note)}';
  }
}

/// One cook or one often-cooked recipe: picture, name and the line under it,
/// with "Laga igen" at the end while the recipe still exists.
class _CookRow extends StatelessWidget with ButleryFullBleedRow {
  const _CookRow({
    required this.recipe,
    required this.title,
    required this.subtitle,
    required this.opening,
    required this.onCookAgain,
    super.key,
  });

  final Recipe? recipe;
  final String title;
  final String subtitle;

  /// Whether "Laga igen" was tapped and is on its way to cooking mode.
  final bool opening;
  final void Function(Recipe recipe) onCookAgain;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final recipe = this.recipe;
    return ButleryItemRow(
      padded: false,
      leading: RecipeThumbnail(
        imageUrls: recipe?.imageUrls ?? const [],
        size: AppDimensions.minTouchTarget,
      ),
      title: title,
      subtitle: subtitle,
      muted: recipe == null,
      stackTrailingAtLargeText: true,
      trailing: recipe == null
          ? null
          : _cookAgainLink(
              context,
              l10n.cookHistoryCookAgainFor(title),
              recipe,
            ),
    );
  }

  Widget _cookAgainLink(BuildContext context, String name, Recipe recipe) {
    final link = ButleryLink(
      key: const ValueKey('cookAgainButton'),
      semanticLabel: name,
      onTap: () => onCookAgain(recipe),
      child: Text(
        context.l10n.cookHistoryCookAgain,
        style: AppTextStyles.bodyBold.copyWith(
          color: context.modeColors.textLink,
        ),
      ),
    );
    return BusyButtonSemantics(
      busy: opening,
      name: name,
      child: Stack(
        children: [
          link,
          if (opening)
            PositionedDirectional(
              start: 0,
              end: 0,
              bottom: 0,
              child: ButtonPlateLine(
                onFill: false,
                color: context.modeColors.textLink,
              ),
            ),
        ],
      ),
    );
  }
}
