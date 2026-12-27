import 'dart:async';

import 'package:flutter/material.dart';

import 'package:butlery/widgets/menu/next_week/next_week_messages.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/menu/next_week_service.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/buttons/butlery_close_button.dart';
import 'package:butlery/widgets/common/buttons/hero_button.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/layout/butlery_page.dart';
import 'package:butlery/widgets/common/list/butlery_item_row.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';
import 'package:butlery/widgets/common/layout/butlery_divider.dart';
import 'package:butlery/widgets/common/search_filter_widget.dart';
import 'package:butlery/widgets/common/search_note_row.dart';
import 'package:butlery/widgets/common/search_unclear_text.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';
import 'package:butlery/widgets/common/state_widget.dart';

/// "Önskat till nästa vecka" without a household: the person's own recipes
/// asked for next week, without hearts or names (BUT-2541). From memory.
class NextWeekPage extends StatefulWidget {
  const NextWeekPage({
    required this.service,
    this.plannedRecipeIds = const {},
    super.key,
  });

  final NextWeekService service;

  /// The dishes already in the week, which the sheet does not offer.
  final Set<String> plannedRecipeIds;

  @override
  State<NextWeekPage> createState() => _NextWeekPageState();
}

class _NextWeekPageState extends State<NextWeekPage> {
  Future<void> _remove(Recipe recipe) async {
    final result = await widget.service.unmark(recipe);
    if (!mounted) return;
    setState(() {});
    if (result != NextWeekUndo.undone) {
      SnackBarUtils.showFailure(
        context,
        what: result == NextWeekUndo.offline
            ? context.l10n.nextWeekOffline
            : context.l10n.nextWeekFailed,
      );
    }
  }

  Future<void> _add() async {
    final picked = await showButlerySheet<Recipe>(
      context: context,
      maxHeightFraction: 0.9,
      builder: (_) => _OwnRecipeSheet(
        service: widget.service,
        plannedRecipeIds: widget.plannedRecipeIds,
      ),
    );
    if (picked == null || !mounted) return;
    final mark = await widget.service.mark(picked);
    if (!mounted) return;
    setState(() {});
    if (!mark.stands) showNextWeekMarkFailure(context, mark);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final marked = widget.service.ownMarked();
    return ButleryPage.undersida(
      title: l10n.dishWishesTitle,
      backTo: l10n.menuWeek,
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(AppDimensions.space16),
          child: FormButton(
            key: const ValueKey('next-week-add'),
            label: l10n.dishWishesWishButton,
            icon: ButleryIcons.navWeek,
            expand: true,
            onPressed: () => unawaited(_add()),
          ),
        ),
      ),
      body: Padding(
        padding: AppDimensions.responsiveContentPadding(context),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.nextWeekPageExplanation,
              style: AppTextStyles.bodyMedium.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppDimensions.space8),
            Expanded(
              child: marked.isEmpty
                  ? StateWidget.empty(
                      icon: ButleryIcons.navWeek,
                      title: l10n.dishWishesEmpty,
                    )
                  : ListView(
                      children: [
                        ButleryListSection(
                          rows: [
                            for (final recipe in marked)
                              ButleryItemRow(
                                key: ValueKey('next-week-${recipe.id}'),
                                title: recipe.title,
                                trailing: ButleryCloseButton(
                                  semanticLabel: l10n.nextWeekRemove(
                                    recipe.title,
                                  ),
                                  onPressed: () => unawaited(_remove(recipe)),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OwnRecipeSheet extends StatefulWidget {
  const _OwnRecipeSheet({
    required this.service,
    required this.plannedRecipeIds,
  });

  final NextWeekService service;
  final Set<String> plannedRecipeIds;

  @override
  State<_OwnRecipeSheet> createState() => _OwnRecipeSheetState();
}

class _OwnRecipeSheetState extends State<_OwnRecipeSheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final padding = AppDimensions.responsiveContentPadding(context);
    final offered = widget.service.ownOffered(
      plannedRecipeIds: widget.plannedRecipeIds,
      query: _query,
    );
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: padding,
            child: Text(
              l10n.dishWishesWishButton,
              style: AppTextStyles.titleLarge,
            ),
          ),
          SearchFilterWidget.searchOnly(
            searchQuery: _query,
            onSearchChanged: (q) => setState(() => _query = q),
            searchHint: l10n.dishWishSheetSearchHint,
            padding: padding,
          ),
          SearchNoteRow(_query),
          Flexible(
            child: offered.isEmpty
                ? Padding(
                    padding: padding,
                    child: Text(
                      searchUnclearText(context, _query) ??
                          l10n.dishWishSheetNoRecipes,
                      style: AppTextStyles.bodyMedium,
                    ),
                  )
                : ButlerySheetListCard(
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: offered.length,
                      separatorBuilder: (_, _) =>
                          const ButleryDivider(spacing: 1),
                      itemBuilder: (context, i) => ButleryItemRow(
                        key: ValueKey('next-week-offer-${offered[i].id}'),
                        title: offered[i].title,
                        onTap: () => Navigator.of(context).pop(offered[i]),
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
