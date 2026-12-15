// lib/views/social/shared_with_me/shared_content_lists.dart

import 'package:flutter/material.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/models/shared_menu.dart';
import 'package:butlery/models/shared_recipe.dart';
import 'package:butlery/models/shared_shopping_list.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/viewmodels/shared_content/shared_content_coordinator_viewmodel.dart';
import 'package:butlery/views/social/shared_with_me/shared_content_tabs.dart';
import 'package:butlery/views/social/shared_with_me/shared_menu_card.dart';
import 'package:butlery/views/social/shared_with_me/shared_recipe_card.dart';
import 'package:butlery/views/social/shared_with_me/shared_shopping_list_card.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/stored_display_name.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/indicators/plate_line.dart';
import 'package:butlery/widgets/common/layout/butlery_page_body.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';

/// One sender's shared things, kept together under their name.
class SharedGroup {
  const SharedGroup({required this.senderId, required this.rows});

  final String senderId;
  final List<Widget> rows;
}

/// The rows of the selected tab, grouped per sender. Senders come in the order
/// of their newest share, and each group keeps the view models' newest-first
/// order.
class SharedContentLists {
  static List<SharedGroup> groupsFor(
    SharedContentCoordinatorViewModel viewModel,
    SharedContentFilter filter,
  ) {
    final byId = <String, List<Widget>>{};
    void add(String senderId, Widget row) =>
        byId.putIfAbsent(senderId, () => []).add(row);
    switch (filter) {
      case SharedContentFilter.recipes:
        for (final SharedRecipe r
            in viewModel.recipeViewModel.filteredContent) {
          add(
            r.sharedByUserId,
            Builder(
              key: ValueKey('recipe_${r.id}'),
              builder: (context) => SharedRecipeCard.build(
                context,
                viewModel,
                r,
                byFriend: true,
                framed: false,
              ),
            ),
          );
        }
      case SharedContentFilter.menus:
        for (final SharedMenu m in viewModel.menuViewModel.filteredContent) {
          add(
            m.sharedByUserId,
            Builder(
              key: ValueKey('menu_${m.id}'),
              builder: (context) => SharedMenuCard.build(context, viewModel, m),
            ),
          );
        }
      case SharedContentFilter.shoppingLists:
        for (final SharedShoppingList s
            in viewModel.shoppingViewModel.filteredContent) {
          add(
            s.sharedByUserId,
            Builder(
              key: ValueKey('list_${s.id}'),
              builder: (context) =>
                  SharedShoppingListCard.build(context, viewModel, s),
            ),
          );
        }
    }
    return [
      for (final e in byId.entries) SharedGroup(senderId: e.key, rows: e.value),
    ];
  }

  /// The sender's name as stored on their newest share of this kind.
  static String senderName(
    BuildContext context,
    SharedContentCoordinatorViewModel viewModel,
    SharedContentFilter filter,
    String senderId,
  ) {
    final String stored = switch (filter) {
      SharedContentFilter.recipes =>
        viewModel.recipeViewModel.filteredContent
            .firstWhere((r) => r.sharedByUserId == senderId)
            .sharedByDisplayName,
      SharedContentFilter.menus =>
        viewModel.menuViewModel.filteredContent
            .firstWhere((m) => m.sharedByUserId == senderId)
            .sharedByDisplayName,
      SharedContentFilter.shoppingLists =>
        viewModel.shoppingViewModel.filteredContent
            .firstWhere((s) => s.sharedByUserId == senderId)
            .sharedByDisplayName,
    };
    return storedNameOr(stored, context.l10n.displayUnknownUser);
  }

  static bool hasMore(
    SharedContentCoordinatorViewModel viewModel,
    SharedContentFilter filter,
  ) => switch (filter) {
    SharedContentFilter.recipes => viewModel.recipeViewModel.hasMoreContent,
    SharedContentFilter.menus => viewModel.menuViewModel.hasMoreContent,
    SharedContentFilter.shoppingLists =>
      viewModel.shoppingViewModel.hasMoreContent,
  };

  static bool isLoadingMore(
    SharedContentCoordinatorViewModel viewModel,
    SharedContentFilter filter,
  ) => switch (filter) {
    SharedContentFilter.recipes => viewModel.recipeViewModel.isLoadingMore,
    SharedContentFilter.menus => viewModel.menuViewModel.isLoadingMore,
    SharedContentFilter.shoppingLists =>
      viewModel.shoppingViewModel.isLoadingMore,
  };

  static void loadMore(
    SharedContentCoordinatorViewModel viewModel,
    SharedContentFilter filter,
  ) {
    switch (filter) {
      case SharedContentFilter.recipes:
        viewModel.recipeViewModel.loadMoreContent();
      case SharedContentFilter.menus:
        viewModel.menuViewModel.loadMoreContent();
      case SharedContentFilter.shoppingLists:
        viewModel.shoppingViewModel.loadMoreContent();
    }
  }

  static Widget build(
    BuildContext context,
    SharedContentCoordinatorViewModel viewModel,
    SharedContentFilter filter,
    List<SharedGroup> groups,
  ) {
    return RefreshIndicator(
      onRefresh: viewModel.refreshAllContent,
      child: ListView(
        padding: ButleryPageBody.margin(context, bottom: AppDimensions.space32),
        children: [
          for (final group in groups)
            ButleryListSection(
              title: senderName(context, viewModel, filter, group.senderId),
              rows: group.rows,
            ),
          if (hasMore(viewModel, filter))
            _buildLoadMoreButton(
              context,
              isLoading: isLoadingMore(viewModel, filter),
              onPressed: () => loadMore(viewModel, filter),
            ),
        ],
      ),
    );
  }

  static Widget _buildLoadMoreButton(
    BuildContext context, {
    required bool isLoading,
    required VoidCallback onPressed,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppDimensions.space8),
      child: Center(
        // Loading the next page: the plate line with what is fetched.
        child: isLoading
            ? PlateLineMessage(message: context.l10n.loadingGeneric)
            : ActionButtons.primaryButton(
                context,
                label: context.l10n.commonShowMore,
                icon: ButleryIcons.chevronDown,
                onPressed: onPressed,
              ),
      ),
    );
  }
}
