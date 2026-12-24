// lib/widgets/shopping/shopping_add_item_sheet.dart
//
// "Lägg till vara" as a sheet from below (Malin 2026-12-08): the same fields
// as the dialog it replaced, with amount and unit on one row, the category
// filled in from the name and marked as a suggestion, and the note behind a
// link. While the name is typed, items are suggested with the reason why
// (V-141, V-164).

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/swedish_decimal_input.dart';
import 'package:butlery/core/utils/validation_utils.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/services/shopping/shopping_item_suggester.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/input/styled_input.dart';
import 'package:butlery/widgets/shopping/added_item_notice.dart';
import 'package:butlery/widgets/shopping/shopping_suggestion_list.dart';

class ShoppingAddItemSheet extends StatefulWidget {
  const ShoppingAddItemSheet({
    super.key,
    required this.suggestCategory,
    this.suggester,
  });

  /// Read when the sheet opens; nothing is suggested until it has arrived.
  final Future<ShoppingItemSuggester>? suggester;

  /// The category the app would put [name] in, or null when it has no idea.
  final String? Function(String name) suggestCategory;

  @override
  State<ShoppingAddItemSheet> createState() => _ShoppingAddItemSheetState();
}

class _ShoppingAddItemSheetState extends State<ShoppingAddItemSheet> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _amountController = TextEditingController(text: '1');
  final _unitController = TextEditingController();
  final _categoryController = TextEditingController();
  final _noteController = TextEditingController();

  /// True while the category in the field is the app's own suggestion; typing
  /// in the category field makes it the user's and stops the suggesting.
  bool _suggested = false;
  bool _settingCategory = false;
  bool _noteOpen = false;
  ShoppingItemSuggester _suggester = ShoppingItemSuggester.empty;
  List<ShoppingSuggestion> _suggestions = const [];

  /// The text [_suggestions] answer, for the bold letters.
  String _query = '';

  @override
  void initState() {
    super.initState();
    unawaited(_loadSuggester());
    _nameController.addListener(_refreshNames);
    _nameController.addListener(_suggestCategory);
    _categoryController.addListener(_onCategoryEdited);
  }

  Future<void> _loadSuggester() async {
    final loaded = await widget.suggester;
    if (loaded == null || !mounted) return;
    _suggester = loaded;
    _refreshNames();
  }

  void _refreshNames() {
    if (!mounted) return;
    final query = _nameController.text;
    final suggestions = _suggester.suggest(query);
    if (listEquals(suggestions, _suggestions) &&
        (suggestions.isEmpty || query == _query)) {
      return;
    }
    setState(() {
      _suggestions = suggestions;
      _query = query;
    });
  }

  void _pickName(String name) {
    _nameController.text = name;
    _nameController.selection = TextSelection.collapsed(offset: name.length);
  }

  @override
  void dispose() {
    _nameController.removeListener(_refreshNames);
    _nameController.removeListener(_suggestCategory);
    _categoryController.removeListener(_onCategoryEdited);
    _nameController.dispose();
    _amountController.dispose();
    _unitController.dispose();
    _categoryController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  bool get _categoryIsUsers =>
      !_suggested && _categoryController.text.isNotEmpty;

  void _onCategoryEdited() {
    if (_settingCategory) return;
    if (_suggested) setState(() => _suggested = false);
  }

  void _suggestCategory() {
    if (_categoryIsUsers) return;
    final name = _nameController.text.toLowerCase().trim();
    if (name.isEmpty) return;
    final suggestion = widget.suggestCategory(name);
    if (suggestion == null || _categoryController.text == suggestion) return;
    _settingCategory = true;
    _categoryController.text = suggestion;
    _settingCategory = false;
    setState(() => _suggested = true);
  }

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    final category = _categoryController.text.trim();
    final note = _noteController.text.trim();
    // basic() omits the note, so it is layered on: otherwise what the user
    // typed would be dropped on add.
    final typed = UnifiedShoppingItem.basic(
      name: _nameController.text.trim(),
      amount: parseSwedishDecimal(_amountController.text) ?? 1.0,
      unit: _unitController.text.trim(),
      category: category.isEmpty ? ShoppingCategory.other : category,
    ).copyWith(note: note.isEmpty ? null : note);
    final name = _suggester.correct(typed.name);
    if (name == null) {
      Navigator.pop<AddedShoppingItem>(context, (item: typed, typed: null));
      return;
    }
    final suggested = _categoryIsUsers ? null : widget.suggestCategory(name);
    Navigator.pop<AddedShoppingItem>(context, (
      item: typed.copyWith(name: name, category: suggested),
      typed: typed,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppDimensions.space16),
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(l10n.shoppingAddItem, style: AppTextStyles.titleLarge),
                const SizedBox(height: AppDimensions.space16),
                StyledInput(
                  controller: _nameController,
                  label: l10n.shoppingItemName,
                  hint: l10n.shoppingItemNameHint,
                  autofocus: true,
                  validator: ValidationUtils.validateShoppingItemName,
                ),
                if (_suggestions.isNotEmpty)
                  ShoppingSuggestionList(
                    key: const ValueKey('shopping-add-suggestions'),
                    suggestions: _suggestions,
                    typed: _query,
                    onPick: _pickName,
                  ),
                const SizedBox(height: AppDimensions.space8),
                Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: StyledInput(
                        controller: _amountController,
                        label: l10n.shoppingAmount,
                        hint: '1',
                        // decimal asks the OS for a keyboard that has a
                        // separator key; the formatter decides what may land.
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
                        controller: _unitController,
                        label: l10n.shoppingUnit,
                        hint: l10n.shoppingUnitHint,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppDimensions.space8),
                StyledInput(
                  controller: _categoryController,
                  label: l10n.shoppingCategory,
                  hint: l10n.shoppingCategoryHint,
                ),
                if (_suggested)
                  Padding(
                    padding: const EdgeInsets.only(top: AppDimensions.space4),
                    child: Text(
                      l10n.shoppingCategorySuggested,
                      style: AppTextStyles.bodySmall.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ),
                const SizedBox(height: AppDimensions.space8),
                if (_noteOpen)
                  StyledInput(
                    controller: _noteController,
                    label: l10n.shoppingNoteOptional,
                    hint: l10n.shoppingNoteHint,
                    autofocus: true,
                  )
                else
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: ButleryTextButton(
                      key: const ValueKey('shopping-add-note'),
                      label: l10n.shoppingAddNote,
                      icon: ButleryIcons.plus,
                      onPressed: () => setState(() => _noteOpen = true),
                    ),
                  ),
                const SizedBox(height: AppDimensions.space16),
                ActionButtons.primaryButton(
                  context,
                  key: const ValueKey('shopping-add-item-save'),
                  label: l10n.commonAdd,
                  onPressed: _save,
                  isExpanded: true,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
