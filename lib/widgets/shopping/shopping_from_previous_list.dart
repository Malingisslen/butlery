// lib/widgets/shopping/shopping_from_previous_list.dart
//
// "Från en tidigare lista" on an empty list: pick another of the user's lists
// and put a fresh, unticked copy of its rows on the open one. It replaces the
// saved templates, so there is nothing to save first.

import 'package:flutter/material.dart';

import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/services/unified/unified_shopping_service.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/unified_shopping_viewmodel.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';

/// The lists worth copying from: every other list that has rows, the one
/// touched last first.
List<UnifiedShoppingList> previousListCandidates(
  List<UnifiedShoppingList> lists,
  String? activeListId,
) {
  return [
    for (final list in lists)
      if (list.id != activeListId && list.items.isNotEmpty) list,
  ]..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
}

/// A new row per row of [source]: fresh id, unticked, with what the user wrote
/// (name, amount, unit, category, note).
List<UnifiedShoppingItem> freshCopyOf(UnifiedShoppingList source) {
  return [
    for (final item in source.items)
      UnifiedShoppingItem(
        name: item.name,
        amount: item.amount,
        unit: item.unit,
        category: item.category,
        note: item.note,
        ingredientId: item.ingredientId,
      ),
  ];
}

Future<void> copyPreviousListToEmptyList(
  BuildContext context,
  UnifiedShoppingViewModel viewModel,
) async {
  // Held while the sheet is open: this is the list the rows are for.
  final list = viewModel.activeList;
  if (list == null || !viewModel.canEditActiveList) {
    SnackBarUtils.showFailure(
      context,
      what: context.l10n.shoppingNoEditPermission,
    );
    return;
  }
  final pending = viewModel.lists.where((l) => !l.rowsLoaded);
  if (pending.isNotEmpty) {
    final ready = await ServiceLocator.get<UnifiedShoppingService>().loadRows(
      pending.map((l) => l.id),
    );
    if (!context.mounted) return;
    if (!ready) {
      SnackBarUtils.showFailure(
        context,
        what: context.l10n.shoppingCouldNotLoadLists,
      );
      return;
    }
  }
  final candidates = previousListCandidates(
    viewModel.lists,
    list.id,
  );
  final source = await showButlerySheet<UnifiedShoppingList>(
    context: context,
    builder: (_) => _PreviousListSheet(lists: candidates),
  );
  if (source == null || !context.mounted) return;

  final items = freshCopyOf(source);
  final ok = await ServiceLocator.get<UnifiedShoppingService>().addItemsBatchTo(
    list.id,
    items,
    source: 'previous_list',
  );
  if (!context.mounted) return;
  if (ok) {
    SnackBarUtils.showSuccess(
      context,
      context.l10n.shoppingItemsAddedToListSnack(
        items.length,
        list.name,
      ),
    );
  } else {
    SnackBarUtils.showFailure(
      context,
      what: context.l10n.shoppingCouldNotAddIngredients,
    );
  }
}

class _PreviousListSheet extends StatelessWidget {
  const _PreviousListSheet({required this.lists});

  final List<UnifiedShoppingList> lists;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.85,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.all(AppDimensions.space16),
              child: Text(
                l10n.shoppingFromPreviousListTitle,
                style: AppTextStyles.titleLarge,
              ),
            ),
            if (lists.isEmpty)
              Padding(
                padding: const EdgeInsets.all(AppDimensions.space16),
                child: Text(l10n.shoppingFromPreviousListEmpty),
              )
            else
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppDimensions.space16,
                  ),
                  children: [
                    ButlerySheetCard(
                      margin: false,
                      rows: [
                        for (final list in lists)
                          ButleryListRow(
                            key: ValueKey('previous-list-${list.id}'),
                            label: list.name,
                            subtitle: l10n.shoppingPreviousListItemCount(
                              list.items.length,
                            ),
                            onTap: () => Navigator.of(context).pop(list),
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
