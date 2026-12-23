import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/viewmodels/personal_tag_viewmodel.dart';
import 'package:butlery/viewmodels/recipe_list_viewmodel.dart';
import 'package:butlery/views/mina_recept/library_filter_panel.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/list/butlery_item_row.dart';
import 'package:butlery/widgets/common/menus/sort_menu_builder.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_frame.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_header.dart';

/// The library's filters as a sheet from the bottom: the filter groups
/// scroll, "Rensa alla" and "Visa N recept" stay under them.
Future<void> showMinaReceptFilterSheet(
  BuildContext context,
  RecipeListViewModel viewModel,
) {
  final tags = context.read<PersonalTagViewModel>();
  return showButlerySheet<void>(
    context: context,
    maxHeightFraction: 0.9,
    builder: (sheetContext) =>
        ChangeNotifierProvider<PersonalTagViewModel>.value(
          value: tags,
          child: ListenableBuilder(
            listenable: viewModel,
            builder: (context, _) => _FilterSheetBody(viewModel: viewModel),
          ),
        ),
  );
}

class _FilterSheetBody extends StatelessWidget {
  const _FilterSheetBody({required this.viewModel});

  final RecipeListViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ButlerySheetHeader(
          title: l10n.commonFilter,
          trailing: viewModel.hasActiveFilters
              ? ActionButtons.textButton(
                  context,
                  label: l10n.commonClearAll,
                  onPressed: viewModel.clearAllFilters,
                )
              : null,
        ),
        Flexible(
          child: SingleChildScrollView(
            child: ButlerySheetBody(
              child: MinaReceptFilterPanel(viewModel: viewModel, show: true),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppDimensions.layoutMargin,
            AppDimensions.space8,
            AppDimensions.layoutMargin,
            AppDimensions.space16,
          ),
          child: ActionButtons.primaryButton(
            context,
            label: l10n.filterShowResults(viewModel.matchingCount),
            isExpanded: true,
            onPressed: () => Navigator.of(context).pop(),
          ),
        ),
      ],
    );
  }
}

/// The sort choices as a list in a sheet; picking one applies it and closes.
Future<void> showMinaReceptSortSheet(
  BuildContext context,
  RecipeListViewModel viewModel,
) {
  return showButlerySheet<void>(
    context: context,
    builder: (sheetContext) => ListenableBuilder(
      listenable: viewModel,
      builder: (context, _) {
        final choices = SortMenuBuilder.buildChoices(
          context: context,
          currentSort: viewModel.sortCriteria,
          sortAscending: viewModel.sortAscending,
        );
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ButlerySheetHeader(
              title: context.l10n.commonSort,
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: ButlerySheetBody.listPadding(),
                children: [
                  ButlerySheetCard(
                    margin: false,
                    rows: [
                      for (final choice in choices)
                        ButleryItemRow(
                          title: choice.label,
                          leadingIcon: choice.icon,
                          selected: choice.selected,
                          trailing: choice.trailingIcon == null
                              ? null
                              : ButleryIcon(choice.trailingIcon!),
                          onTap: () {
                            viewModel.updateSort(choice.value);
                            if (!choice.selected) {
                              Navigator.of(context).pop();
                            }
                          },
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        );
      },
    ),
  );
}
