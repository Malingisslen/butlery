// lib/widgets/common/dialogs/share_selection/shopping_list_selection_dialog.dart

import 'package:flutter/material.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';
import 'package:butlery/widgets/common/dialogs/butlery_dialog.dart';
import 'package:butlery/widgets/common/dialogs/dialog_cancel_button.dart';
import 'package:butlery/widgets/common/list/butlery_radio_row.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/services/unified/unified_shopping_service.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/widgets/common/state_widget.dart';

/// Single-select dialog to choose one of the user's shopping lists to share in
/// a chat. Returns the chosen [UnifiedShoppingList] via `Navigator.pop`, or
/// null on cancel. Lazily loads the lists if the shopping service isn't warm.
class ShoppingListSelectionDialog extends StatefulWidget {
  const ShoppingListSelectionDialog({super.key});

  @override
  State<ShoppingListSelectionDialog> createState() =>
      _ShoppingListSelectionDialogState();
}

class _ShoppingListSelectionDialogState
    extends State<ShoppingListSelectionDialog> {
  late final UnifiedShoppingService _shoppingService;
  bool _isLoading = true;
  List<UnifiedShoppingList> _lists = const [];
  UnifiedShoppingList? _selected;

  @override
  void initState() {
    super.initState();
    _shoppingService = ServiceLocator.get<UnifiedShoppingService>();
    _loadLists();
  }

  Future<void> _loadLists() async {
    try {
      if (!_shoppingService.hasLists) {
        await _shoppingService.loadLists();
      }
      final pending = _shoppingService.lists.where((l) => !l.rowsLoaded);
      if (pending.isNotEmpty) {
        await _shoppingService.loadRows(pending.map((l) => l.id));
      }
    } catch (e) {
      AppLogger.error('Failed to load shopping lists for share dialog', e);
    }
    if (!mounted) return;
    setState(() {
      _lists = _shoppingService.lists.where((list) => list.rowsLoaded).toList();
      _selected = _lists.isNotEmpty ? _lists.first : null;
      _isLoading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return ButleryDialog(
      title: context.l10n.chatSelectShoppingList,
      content: SizedBox(width: double.maxFinite, child: _buildContent(context)),
      actions: [
        const DialogCancelButton(),
        if (_selected != null)
          ButleryDialogPrimary(
            label: context.l10n.commonShare,
            onPressed: () => Navigator.pop(context, _selected),
          ),
      ],
    );
  }

  Widget _buildContent(BuildContext context) {
    if (_isLoading) {
      return Padding(
        padding: const EdgeInsets.all(AppDimensions.space12),
        child: StateWidget.loading(message: context.l10n.loadingShoppingLists),
      );
    }

    if (_lists.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(AppDimensions.space12),
        child: Text(
          context.l10n.chatNoShoppingLists,
          textAlign: TextAlign.center,
        ),
      );
    }

    // A list is chosen by its id, never by its row or its name (identity
    // rule).
    return RadioGroup<String>(
      groupValue: _selected?.id,
      onChanged: (id) {
        if (id == null || !mounted) return;
        for (final list in _lists) {
          if (list.id == id) {
            setState(() => _selected = list);
            return;
          }
        }
      },
      child: ButlerySheetCard(
        margin: false,
        rows: _lists
            .map(
              (list) => ButleryRadioRow<String>(
                key: ValueKey('share-shopping-list-${list.id}'),
                value: list.id,
                title: list.name,
                subtitle: context.l10n.shoppingItemCount(list.itemCount),
              ),
            )
            .toList(),
      ),
    );
  }
}
