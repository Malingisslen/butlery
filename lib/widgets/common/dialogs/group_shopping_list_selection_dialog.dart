// lib/widgets/common/dialogs/group_shopping_list_selection_dialog.dart

import 'package:flutter/material.dart';
import 'package:butlery/widgets/common/layout/word_fit.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';
import 'package:butlery/widgets/common/dialogs/butlery_dialog.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';
import 'package:butlery/widgets/common/dialogs/dialog_cancel_button.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/indicators/plate_line.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/services/unified/unified_shopping_service.dart';
import 'package:butlery/widgets/common/state_widget.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/logger.dart';

/// Dialog for selecting a shopping list to share with a group.
/// Initializes the shopping service and handles loading/error/empty states.
class GroupShoppingListSelectionDialog extends StatefulWidget {
  final String groupName;

  const GroupShoppingListSelectionDialog({
    super.key,
    required this.groupName,
  });

  @override
  State<GroupShoppingListSelectionDialog> createState() =>
      _GroupShoppingListSelectionDialogState();
}

class _GroupShoppingListSelectionDialogState
    extends State<GroupShoppingListSelectionDialog> {
  late final UnifiedShoppingService _shoppingService;
  bool _isLoading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _shoppingService = ServiceLocator.get<UnifiedShoppingService>();
    _initializeShoppingService();
  }

  Future<void> _initializeShoppingService() async {
    if (!mounted) return;

    try {
      if (!_shoppingService.isInitialized) {
        AppLogger.debug(
          '[ShoppingListDialog] Initializing shopping service...',
        );
        await _shoppingService.initialize();
      } else {
        AppLogger.debug(
          '[ShoppingListDialog] Service already initialized, refreshing...',
        );
        await _shoppingService.loadLists();
      }

      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    } catch (e) {
      AppLogger.error('[ShoppingListDialog] Initialization failed', e);
      if (mounted) {
        setState(() {
          _isLoading = false;
          _error = context.l10n.errorCouldNotLoad('inköpslistor');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return ButleryDialog(
      title: context.l10n.dialogShareShoppingListWith(widget.groupName),
      scrollable: false,
      content: SizedBox(
        width: double.maxFinite,
        height: MediaQuery.of(context).size.height * 0.5,
        child: _buildContent(),
      ),
      actions: const [DialogCancelButton()],
    );
  }

  Widget _buildContent() {
    if (_isLoading) {
      // The plate line with its text.
      return Center(
        child: PlateLineMessage(message: context.l10n.loadingShoppingLists),
      );
    }

    if (_error != null) {
      return StateWidget.error(
        message: _error!,
        actionLabel: context.l10n.commonRetry,
        onAction: () {
          setState(() {
            _isLoading = true;
            _error = null;
          });
          _initializeShoppingService();
        },
      );
    }

    final lists = _shoppingService.personalLists;

    if (lists.isEmpty) {
      return StateWidget.empty(
        title: context.l10n.dialogNoShoppingLists,
        subtitle: context.l10n.dialogNoShoppingListsToShare,
        icon: ButleryIcons.shoppingCart,
      );
    }

    return ButleryPickListCard(
      itemCount: lists.length,
      itemBuilder: (context, index) {
        final list = lists[index];
        return _ShoppingListItem(
          list: list,
          onTap: () => Navigator.pop(context, list),
        );
      },
    );
  }
}

/// Shopping list item widget
class _ShoppingListItem extends StatelessWidget {
  final UnifiedShoppingList list;
  final VoidCallback onTap;

  const _ShoppingListItem({
    required this.list,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final completedCount = list.items.where((item) => item.bought).length;
    final totalCount = list.items.length;

    return ListTile(
      // The card under the rows is the surface.
      tileColor: Colors.transparent,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: AppDimensions.space16,
        vertical: AppDimensions.space12,
      ),
      // The words come before the thumbnail where the row is tight.
      leading: dropsRowThumbnail(context)
          ? null
          : Builder(
              builder: (context) {
                final cs = Theme.of(context).colorScheme;
                return Container(
                  width: AppDimensions.iconSizeXl,
                  height: AppDimensions.iconSizeXl,
                  decoration: BoxDecoration(
                    color: cs.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(
                      AppDimensions.radiusControl,
                    ),
                  ),
                  child: ButleryIcon(
                    ButleryIcons.shoppingCart,
                    color: cs.onSurface,
                    size: AppDimensions.iconSizeM,
                  ),
                );
              },
            ),
      title: WholeWordText(
        list.name,
        style: AppTextStyles.titleMedium,
        maxLines: isLargeText(context) ? 2 : 1,
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (list.description != null && list.description!.isNotEmpty)
            Text(
              list.description!,
              style: AppTextStyles.bodySmall,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          const SizedBox(height: AppDimensions.space4),
          Text(
            context.l10n.dialogItemsProgress(completedCount, totalCount),
            style: AppTextStyles.labelMedium.copyWith(
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
        ],
      ),
      trailing: const ButleryChevron(),
      onTap: onTap,
    );
  }
}
