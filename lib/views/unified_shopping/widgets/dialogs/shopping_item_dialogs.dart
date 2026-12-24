// lib/views/unified_shopping/widgets/dialogs/shopping_item_dialogs.dart

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:butlery/widgets/common/dialogs/dialog_cancel_button.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';
import 'package:butlery/widgets/shopping/added_item_notice.dart';
import 'package:butlery/widgets/shopping/shopping_add_item_sheet.dart';
import 'package:butlery/widgets/common/dialogs/butlery_dialog.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/viewmodels/unified_shopping_viewmodel.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/core/providers/application_provider.dart'
    show ServiceLocator;
import 'package:butlery/services/pantry/pantry_service.dart';
import 'package:butlery/services/parsing/ingredient_registry_service.dart';
import 'package:butlery/services/shopping/ingredient_categorizer.dart';
import 'package:butlery/services/shopping/shopping_item_suggester.dart';
import 'package:butlery/widgets/common/input/styled_input.dart';
import 'package:butlery/core/utils/swedish_decimal_input.dart';
import 'package:butlery/core/utils/validation_utils.dart';
import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';

/// Shopping item dialogs for adding and editing items
class ShoppingItemDialogs {
  /// The add sheet itself, for the personal and the shared list alike. Null
  /// when it was closed without adding.
  static Future<AddedShoppingItem?> showAddItemSheet(
    BuildContext context, {
    required String? userId,
    required List<UnifiedShoppingList> lists,
    required String? Function(String name) savedCategoryFor,
  }) => showButlerySheet<AddedShoppingItem>(
    context: context,
    builder: (context) => ShoppingAddItemSheet(
      suggester: _loadSuggester(userId, lists),
      suggestCategory: (name) => _CategorySuggester.suggest(
        name,
        savedCategory: savedCategoryFor(name),
      ),
    ),
  );

  static Future<void> showAddItemDialog(
    BuildContext context,
    UnifiedShoppingViewModel viewModel,
    Function(String) onError,
  ) async {
    // The list the sheet was opened over; another can be open when it closes.
    final listId = viewModel.activeList?.id;
    final added = await showAddItemSheet(
      context,
      userId: viewModel.currentUserId,
      lists: viewModel.lists,
      savedCategoryFor: viewModel.savedCategoryFor,
    );

    if (added != null && context.mounted) {
      final result = added.item;
      try {
        final id = await viewModel.addItemWithId(
          name: result.name,
          amount: result.amount,
          unit: result.unit,
          category: result.category,
          note: result.note,
          estimatedPrice: result.estimatedPrice,
          priority: result.priority,
          listId: listId,
        );

        if (context.mounted) {
          if (id != null) {
            // Add is class 1: 'La till "mjölk"' with Ångra for 7 s
            // (content-style-guide.md:96). Ångra
            // removes the row by the id the service returned, so it takes
            // away exactly this row, on a personal list and a shared one.
            AddedItemNotice.show(
              context,
              added,
              remove: () => viewModel.removeItem(id, listId: listId),
              putBack: (typed) => viewModel.updateItem(
                itemId: id,
                name: typed.name,
                category: typed.category,
                listId: listId,
              ),
            );
          } else {
            onError(context.l10n.shoppingCouldNotAddItem(result.name));
          }
        }
      } catch (e) {
        if (context.mounted) {
          onError(
            context.l10n.shoppingErrorAdding(
              SnackBarUtils.userFriendlyMessage(context, e),
            ),
          );
        }
      }
    }
  }

  /// The registry and the lists are in memory; the pantry is read once and, if that fails,
  /// left out: a missing suggestion never stops an add.
  static Future<ShoppingItemSuggester> _loadSuggester(
    String? userId,
    List<UnifiedShoppingList> lists,
  ) async {
    final registry = ServiceLocator.tryGet<IngredientRegistryService>();
    final registryNames = registry?.allIngredients ?? const <String>{};
    var pantryNames = const <String>[];
    final pantry = ServiceLocator.tryGet<PantryService>();
    if (pantry != null && userId != null) {
      try {
        final items = await pantry.getAll(userId);
        pantryNames = [for (final item in items) item.ingredientName];
      } on Object {
        // Suggestions from the pantry are a convenience.
      }
    }
    return ShoppingItemSuggester(
      pantryNames: pantryNames,
      boughtItems: [
        for (final list in lists)
          for (final item in list.items)
            if (item.bought) (name: item.name, at: item.purchasedAt),
      ],
      listNames: [
        for (final list in lists)
          for (final item in list.items) item.name,
      ],
      registryNames: registryNames,
    );
  }

  /// Editing is class 3: no receipt on success, so
  /// only a failure is reported, through [onError].
  static Future<void> showEditItemDialog(
    BuildContext context,
    UnifiedShoppingItem item,
    UnifiedShoppingViewModel viewModel,
    Function(String) onError,
  ) async {
    final listId = viewModel.activeList?.id;
    final result = await showButleryDialog<UnifiedShoppingItem>(
      context: context,
      builder: (context) => _EditItemDialog(item: item, viewModel: viewModel),
    );

    if (result != null && context.mounted) {
      try {
        final success = await viewModel.updateItem(
          itemId: item.id,
          name: result.name,
          quantity: result.amount,
          unit: result.unit,
          category: result.category,
          // Every layer under `updateItem` reads a null `notes` as "leave this
          // field alone" (`UnifiedShoppingService.updateItemIn` ->
          // `ShoppingItemManagementModule`, and the personal-list operation
          // beside it), so a cleared note has to travel as an empty string or
          // the old text is written straight back. Readers already treat an
          // empty note as no note — the item tile renders it only on
          // `note?.isNotEmpty == true` — and reopening this dialog shows an
          // empty field either way (BUT-1874).
          notes: result.note.orEmpty(),
          estimatedPrice: result.estimatedPrice,
          priority: result.priority,
          listId: listId,
        );

        // update{namn, mängd, enhet, kategori} is class 3: no friction on
        // success. The row changes on screen, and that
        // is the confirmation. Failures are still said.
        if (!success && context.mounted) {
          onError(context.l10n.shoppingCouldNotUpdateItem(result.name));
        }
      } catch (e) {
        if (context.mounted) {
          onError(
            context.l10n.shoppingErrorUpdating(
              SnackBarUtils.userFriendlyMessage(context, e),
            ),
          );
        }
      }
    }
  }
}

class _EditItemDialog extends StatefulWidget {
  final UnifiedShoppingItem item;
  final UnifiedShoppingViewModel viewModel;

  const _EditItemDialog({required this.item, required this.viewModel});

  @override
  State<_EditItemDialog> createState() => _EditItemDialogState();
}

class _EditItemDialogState extends State<_EditItemDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _amountController;
  late final TextEditingController _unitController;
  late final TextEditingController _categoryController;
  late final TextEditingController _noteController;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.item.name);
    // The field is seeded in the same spelling the formatter enforces while
    // typing, so reopening an edited item does not show a period the user can
    // no longer type.
    _amountController = TextEditingController(
      text: widget.item.amount == 0
          ? ''
          : formatSwedishDecimal(widget.item.amount),
    );
    _unitController = TextEditingController(text: widget.item.unit);
    _categoryController = TextEditingController(text: widget.item.category);
    _noteController = TextEditingController(text: widget.item.note.orEmpty());
  }

  @override
  void dispose() {
    _nameController.dispose();
    _amountController.dispose();
    _unitController.dispose();
    _categoryController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ButleryDialog(
      title: context.l10n.shoppingEditItem,
      content: _ShoppingItemForm(
        formKey: _formKey,
        nameController: _nameController,
        amountController: _amountController,
        unitController: _unitController,
        categoryController: _categoryController,
        noteController: _noteController,
      ),
      actions: [
        const DialogCancelButton(),
        ButleryDialogPrimary(
          label: context.l10n.commonSave,
          onPressed: _onSave,
        ),
      ],
    );
  }

  void _onSave() {
    if (_formKey.currentState!.validate()) {
      final note = _noteController.text.trim();
      final item = widget.item.copyWith(
        name: _nameController.text.trim(),
        amount:
            parseSwedishDecimal(_amountController.text) ?? widget.item.amount,
        unit: _unitController.text.trim(),
        category: _categoryController.text.trim().isEmpty
            ? ShoppingCategory.other
            : _categoryController.text.trim(),
        note: note.isEmpty ? null : note,
        // A null `note` alone cannot express "the user emptied the field" —
        // copyWith reads it as "leave unchanged", so an erased note came back
        // on the next save. Emptying the field is a real edit and needs its own
        // signal (BUT-1874).
        clearNote: note.isEmpty,
        priority: widget.item.priority,
      );

      Navigator.pop(context, item);
    }
  }
}

/// Category auto-suggestion for the item-name field, delegating to the
/// maintained engine in `lib/services/shopping/ingredient_categorizer.dart`
/// (BUT-1890). The same engine builds the shopping list from the weekly menu.
///
/// `categorize` returns [ShoppingCategory.other] for no match, never null,
/// and the caller relies on null to leave the field alone — so `other` is
/// mapped back to null here rather than stamped into every unknown item.
class _CategorySuggester {
  /// A category the user once moved this item to wins over the engine's
  /// guess (BUT-2137).
  static String? suggest(String itemName, {String? savedCategory}) {
    if (savedCategory != null) return savedCategory;
    final category = IngredientCategorizer.categorize(itemName);
    return category == ShoppingCategory.other ? null : category;
  }
}

class _ShoppingItemForm extends StatelessWidget {
  final GlobalKey<FormState> formKey;
  final TextEditingController nameController;
  final TextEditingController amountController;
  final TextEditingController unitController;
  final TextEditingController categoryController;
  final TextEditingController noteController;

  const _ShoppingItemForm({
    required this.formKey,
    required this.nameController,
    required this.amountController,
    required this.unitController,
    required this.categoryController,
    required this.noteController,
  });

  @override
  Widget build(BuildContext context) {
    return Form(
      key: formKey,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          StyledInput(
            controller: nameController,
            label: context.l10n.shoppingItemName,
            hint: context.l10n.shoppingItemNameHint,
            validator: (value) =>
                ValidationUtils.validateShoppingItemName(value),
          ),
          const SizedBox(height: AppDimensions.space8),
          Row(
            children: [
              Expanded(
                flex: 2,
                child: StyledInput(
                  controller: amountController,
                  label: context.l10n.shoppingAmount,
                  hint: '1',
                  // decimal: true asks the OS for a keyboard that HAS a
                  // separator key; the formatter decides what may land in the
                  // field. Both are needed - a numeric pad without the key
                  // makes the formatter unreachable on a phone, and the
                  // keyboard alone would let "1,5,5" through.
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: const [SwedishDecimalInputFormatter()],
                ),
              ),
              const SizedBox(width: AppDimensions.space8),
              Expanded(
                flex: 3,
                child: StyledInput(
                  controller: unitController,
                  label: context.l10n.shoppingUnit,
                  hint: context.l10n.shoppingUnitHint,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppDimensions.space8),
          StyledInput(
            controller: categoryController,
            label: context.l10n.shoppingCategory,
            hint: context.l10n.shoppingCategoryHint,
          ),
          const SizedBox(height: AppDimensions.space8),
          StyledInput(
            controller: noteController,
            label: context.l10n.shoppingNoteOptional,
            hint: context.l10n.shoppingNoteHint,
          ),
        ],
      ),
    );
  }
}
