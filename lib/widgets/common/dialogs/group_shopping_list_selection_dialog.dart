// lib/widgets/common/dialogs/group_shopping_list_selection_dialog.dart

import 'package:flutter/material.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';
import 'package:butlery/widgets/common/dialogs/butlery_dialog.dart';
import 'package:butlery/widgets/common/dialogs/dialog_cancel_button.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/indicators/plate_line.dart';
import 'package:butlery/services/unified/unified_shopping_service.dart';
import 'package:butlery/widgets/common/state_widget.dart';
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
        final pending = _shoppingService.personalLists.where(
          (l) => !l.rowsLoaded,
        );
        if (pending.isNotEmpty &&
            !await _shoppingService.loadRows(pending.map((l) => l.id))) {
          throw StateError('Shopping rows unavailable');
        }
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

    final lists = _shoppingService.personalLists
        .where((l) => l.rowsLoaded)
        .toList();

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
        return ButleryPickRow(
          icon: ButleryIcons.shoppingCart,
          title: list.name,
          note: list.description,
          facts: context.l10n.dialogItemsProgress(
            list.items.where((item) => item.bought).length,
            list.items.length,
          ),
          onTap: () => Navigator.pop(context, list),
        );
      },
    );
  }
}
