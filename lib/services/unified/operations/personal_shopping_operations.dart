import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/utils/text/quantity_parser.dart';
import 'package:butlery/core/l10n/app_locale.dart';
import 'package:butlery/l10n/app_localizations_en.dart';
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:clock/clock.dart';

/// Personal shopping operations interface providing individual shopping list management.
/// Handles personal list CRUD, item management, recipe integration, import/export, and analytics.
/// Delegates to typed callbacks while maintaining clean separation from collaborative features.
class PersonalShoppingOperations {
  final List<UnifiedShoppingList> Function() _getPersonalLists;
  final UnifiedShoppingList? Function() _getActiveList;
  final String? Function() _getActiveListId;
  final Future<String?> Function(
    String name, {
    List<UnifiedShoppingItem>? items,
  })
  _createPersonalList;
  final Future<bool> Function(String listId, String newName) _renameList;
  final Future<bool> Function(String listId) _deleteList;
  final Future<bool> Function(String listId) _setActiveList;
  final Future<bool> Function({
    required String name,
    double? amount,
    String? unit,
    String? category,
    String? note,
    double? estimatedPrice,
    int? priority,
    String? recipeId,
    String? recipeName,
  })
  _addItemToActiveList;
  final Future<bool> Function(UnifiedShoppingList list) _updateList;
  final Future<bool> Function(String itemId) _toggleItemBought;
  final Future<bool> Function(String itemId) _removeItemFromActiveList;
  final Future<bool> Function() _clearBoughtItems;
  final Future<bool> Function() _uncheckAllItems;

  PersonalShoppingOperations({
    required List<UnifiedShoppingList> Function() getPersonalLists,
    required UnifiedShoppingList? Function() getActiveList,
    required String? Function() getActiveListId,
    required Future<String?> Function(
      String name, {
      List<UnifiedShoppingItem>? items,
    })
    createPersonalList,
    required Future<bool> Function(String listId, String newName) renameList,
    required Future<bool> Function(String listId) deleteList,
    required Future<bool> Function(String listId) setActiveList,
    required Future<bool> Function({
      required String name,
      double? amount,
      String? unit,
      String? category,
      String? note,
      double? estimatedPrice,
      int? priority,
      String? recipeId,
      String? recipeName,
    })
    addItemToActiveList,
    required Future<bool> Function(UnifiedShoppingList list) updateList,
    required Future<bool> Function(String itemId) toggleItemBought,
    required Future<bool> Function(String itemId) removeItemFromActiveList,
    required Future<bool> Function() clearBoughtItems,
    required Future<bool> Function() uncheckAllItems,
  }) : _getPersonalLists = getPersonalLists,
       _getActiveList = getActiveList,
       _getActiveListId = getActiveListId,
       _createPersonalList = createPersonalList,
       _renameList = renameList,
       _deleteList = deleteList,
       _setActiveList = setActiveList,
       _addItemToActiveList = addItemToActiveList,
       _updateList = updateList,
       _toggleItemBought = toggleItemBought,
       _removeItemFromActiveList = removeItemFromActiveList,
       _clearBoughtItems = clearBoughtItems,
       _uncheckAllItems = uncheckAllItems;

  /// Non-finite amounts coerce to the same `1.0` every other invalid input
  /// in this file falls back to, and say so — a silent coercion leaves no
  /// trace at all.
  ///
  /// BUT-2067 moved the coercion and its warning into
  /// [QuantityParser.finiteQuantityOr1]. This wrapper stays because [source]
  /// is nullable here and is not in the shared helper.
  ///
  /// Takes a non-nullable [value] on purpose. "No number here" is a
  /// different case with a different answer, and it belongs to the caller;
  /// routing it through this helper would give it the silent branch the
  /// warning exists to remove.
  static double _finiteAmountOr1(double value, String? source) =>
      QuantityParser.finiteQuantityOr1(
        value,
        'personal_shopping_operations "$source"',
      );

  Future<String?> createList(
    String name, {
    List<UnifiedShoppingItem>? items,
  }) async {
    return await _createPersonalList(name, items: items);
  }

  List<UnifiedShoppingList> getAllLists() {
    return _getPersonalLists();
  }

  UnifiedShoppingList? getListById(String id) {
    try {
      return _getPersonalLists().firstWhere((list) => list.id == id);
    } catch (e) {
      return null;
    }
  }

  Future<bool> renameList(String listId, String newName) async {
    final list = getListById(listId);
    if (list == null) {
      AppLogger.error('Cannot rename: Personal list not found');
      return false;
    }

    return await _renameList(listId, newName);
  }

  Future<bool> deleteList(String listId) async {
    final list = getListById(listId);
    if (list == null) {
      AppLogger.error('Cannot delete: Personal list not found');
      return false;
    }

    if (list.isCollaborative) {
      AppLogger.error(
        'Cannot delete collaborative list through personal operations',
      );
      return false;
    }

    return await _deleteList(listId);
  }

  Future<bool> setActiveList(String listId) async {
    final list = getListById(listId);
    if (list == null) {
      AppLogger.error('Cannot set active: Personal list not found');
      return false;
    }

    return await _setActiveList(listId);
  }

  UnifiedShoppingList? getActiveList() {
    final activeList = _getActiveList();
    return activeList?.isPersonal == true ? activeList : null;
  }

  Future<bool> addItem({
    String? listId,
    required String name,
    required double amount,
    String unit = '',
    String? category,
    String? note,
    double? estimatedPrice,
    int priority = 3,
  }) async {
    final resolvedCategory = category ?? ShoppingCategory.other;
    if (listId != null) {
      final list = getListById(listId);
      if (list == null) {
        AppLogger.error('Cannot add item: Personal list not found');
        return false;
      }

      // Temporarily set as active for adding item
      final previousActiveId = _getActiveListId();
      await _setActiveList(listId);

      final result = await _addItemToActiveList(
        name: name,
        amount: amount,
        unit: unit,
        category: resolvedCategory,
        note: note,
        estimatedPrice: estimatedPrice,
        priority: priority,
      );

      // Restore previous active list
      if (previousActiveId != null) {
        await _setActiveList(previousActiveId);
      }

      return result;
    }

    // Add to currently active list
    return await _addItemToActiveList(
      name: name,
      amount: amount,
      unit: unit,
      category: resolvedCategory,
      note: note,
      estimatedPrice: estimatedPrice,
      priority: priority,
    );
  }

  Future<bool> updateItem({
    required String listId,
    required String itemId,
    String? name,
    double? amount,
    String? unit,
    String? category,
    String? note,
    double? estimatedPrice,
    int? priority,
  }) async {
    final list = getListById(listId);
    if (list == null) {
      AppLogger.error('Cannot update item: Personal list not found');
      return false;
    }

    UnifiedShoppingItem? item;
    try {
      item = list.items.firstWhere((item) => item.id == itemId);
    } catch (e) {
      AppLogger.error('Cannot update item: Item not found');
      return false;
    }

    // Create updated item
    final updatedItem = UnifiedShoppingItem(
      id: item.id,
      name: name ?? item.name,
      amount: amount ?? item.amount,
      unit: unit ?? item.unit,
      category: category ?? item.category,
      // BUT-1892: the same three-way as the shared-list module — null leaves
      // the note alone, and an empty string erases it.
      note: note == null ? item.note : (note.isEmpty ? null : note),
      estimatedPrice: estimatedPrice ?? item.estimatedPrice,
      priority: priority ?? item.priority,
      bought: item.bought,
      purchasedAt: item.purchasedAt,
      purchasedByUserId: item.purchasedByUserId,
      purchasedByDisplayName: item.purchasedByDisplayName,
      addedByUserId: item.addedByUserId,
      addedByDisplayName: item.addedByDisplayName,
      addedAt: item.addedAt,
      lastModifiedByUserId: item.lastModifiedByUserId,
      lastModifiedByDisplayName: item.lastModifiedByDisplayName,
      lastModifiedAt: item.lastModifiedAt,
      previous: item.previous,
      // A renamed row may be another product, so it falls back to its name.
      ingredientId: name == null || name == item.name
          ? item.ingredientId
          : null,
      origins: item.origins,
      pantryMark: item.pantryMark,
    );

    // Update the list
    final newItems = list.items
        .map((i) => i.id == itemId ? updatedItem : i)
        .toList();
    final updatedList = list.copyWith(items: newItems);

    return await _updateList(updatedList);
  }

  Future<bool> toggleItemBought(String itemId) async {
    final activeList = getActiveList();
    if (activeList == null) {
      AppLogger.error('No active personal list');
      return false;
    }

    return await _toggleItemBought(itemId);
  }

  Future<bool> removeItem(String itemId) async {
    final activeList = getActiveList();
    if (activeList == null) {
      AppLogger.error('No active personal list');
      return false;
    }

    return await _removeItemFromActiveList(itemId);
  }

  Future<bool> clearBoughtItems({String? listId}) async {
    if (listId != null) {
      final list = getListById(listId);
      if (list == null) {
        AppLogger.error('Cannot clear bought items: Personal list not found');
        return false;
      }

      // Temporarily set as active for clearing
      final previousActiveId = _getActiveListId();
      await _setActiveList(listId);

      final result = await _clearBoughtItems();

      // Restore previous active list
      if (previousActiveId != null) {
        await _setActiveList(previousActiveId);
      }

      return result;
    }

    return await _clearBoughtItems();
  }

  Future<bool> uncheckAllItems({String? listId}) async {
    if (listId != null) {
      final list = getListById(listId);
      if (list == null) {
        AppLogger.error('Cannot uncheck items: Personal list not found');
        return false;
      }

      // Temporarily set as active for unchecking
      final previousActiveId = _getActiveListId();
      await _setActiveList(listId);

      final result = await _uncheckAllItems();

      // Restore previous active list
      if (previousActiveId != null) {
        await _setActiveList(previousActiveId);
      }

      return result;
    }

    return await _uncheckAllItems();
  }

  Map<String, dynamic> getListStats(String listId) {
    final list = getListById(listId);
    if (list == null) return {};

    final totalItems = list.items.length;
    final boughtItems = list.items.where((item) => item.bought).length;
    final remainingItems = totalItems - boughtItems;

    final estimatedTotal = list.items
        .where((item) => item.estimatedPrice != null)
        .fold(0.0, (sum, item) => sum + (item.estimatedPrice! * item.amount));

    final categoryBreakdown = <String, int>{};
    for (final item in list.items) {
      categoryBreakdown[item.category] =
          (categoryBreakdown[item.category] ?? 0) + 1;
    }

    return {
      'listId': listId,
      'listName': list.name,
      'totalItems': totalItems,
      'boughtItems': boughtItems,
      'remainingItems': remainingItems,
      'completionPercentage': totalItems > 0
          ? (boughtItems / totalItems * 100).round()
          : 0,
      'estimatedTotal': estimatedTotal,
      'categoryBreakdown': categoryBreakdown,
      'lastUpdated': list.updatedAt,
    };
  }

  Map<String, List<UnifiedShoppingItem>> getItemsByCategory(String listId) {
    final list = getListById(listId);
    if (list == null) return {};

    final categoryMap = <String, List<UnifiedShoppingItem>>{};

    for (final item in list.items) {
      final category = item.category.isEmpty
          ? ShoppingCategory.other
          : item.category;
      if (!categoryMap.containsKey(category)) {
        categoryMap[category] = [];
      }
      categoryMap[category]!.add(item);
    }

    // Sort items within each category by priority and name
    categoryMap.forEach((category, items) {
      items.sort((a, b) {
        final priorityCompare = a.priority.compareTo(b.priority);
        return priorityCompare != 0
            ? priorityCompare
            : a.name.compareTo(b.name);
      });
    });

    return categoryMap;
  }

  String exportListAsText(String listId) {
    final list = getListById(listId);
    if (list == null) return AppLocale.current.shoppingListNotFound;

    final buffer = StringBuffer();
    buffer.writeln(list.name);
    buffer.writeln('=' * list.name.length);
    buffer.writeln();

    final activeItems = list.items.where((item) => !item.bought).toList();
    final boughtItems = list.items.where((item) => item.bought).toList();

    if (activeItems.isNotEmpty) {
      buffer.writeln(AppLocale.current.shoppingRemainingToBuy);
      for (final item in activeItems) {
        buffer.writeln('☐ ${item.displayText}');
      }
      buffer.writeln();
    }

    if (boughtItems.isNotEmpty) {
      buffer.writeln(AppLocale.current.shoppingAlreadyBought);
      for (final item in boughtItems) {
        buffer.writeln('☑ ${item.displayText}');
      }
    }

    buffer.writeln();
    buffer.writeln(
      '${AppLocale.current.shoppingCreatedLabel} ${list.createdAt.toString().split(' ')[0]}',
    );
    buffer.writeln(
      '${AppLocale.current.shoppingUpdatedLabel} ${list.updatedAt.toString().split(' ')[0]}',
    );

    return buffer.toString();
  }

  Map<String, dynamic> exportListAsData(String listId) {
    final list = getListById(listId);
    if (list == null) return {'error': AppLocale.current.shoppingListNotFound};

    return {
      'format': 'personal_shopping_list',
      'exportDate': clock.now().toIso8601String(),
      'list': {
        'id': list.id,
        'name': list.name,
        'description': list.description,
        'createdAt': list.createdAt.toIso8601String(),
        'updatedAt': list.updatedAt.toIso8601String(),
        'items': list.items
            .map(
              (item) => {
                'id': item.id,
                'name': item.name,
                'amount': item.amount,
                'unit': item.unit,
                'category': item.category,
                'note': item.note,
                'estimatedPrice': item.estimatedPrice,
                'priority': item.priority,
                'bought': item.bought,
                'purchasedAt': item.purchasedAt?.toIso8601String(),
              },
            )
            .toList(),
      },
      'statistics': getListStats(listId),
    };
  }

  Future<bool> importItemsFromText({
    required String listId,
    required String text,
    bool clearExisting = false,
  }) async {
    final list = getListById(listId);
    if (list == null) {
      AppLogger.error('Cannot import items: Personal list not found');
      return false;
    }

    try {
      final lines = text
          .split('\n')
          .map((line) => line.trim())
          .where((line) => line.isNotEmpty)
          .toList();

      final itemsToAdd = <UnifiedShoppingItem>[];

      // Lists exported before the pictograms were dropped; written as escapes
      // so the source itself stays free of them (B-44).
      const legacyHeaderLeads = ['\u{1F4CB}', '\u{1F4DD}', '\u2705'];
      // An export made in the other app language must read as headers too.
      final exportLabels = [
        AppLocale.current,
        AppLocalizationsSv(),
        AppLocalizationsEn(),
      ];
      final sectionHeaders = {
        for (final l in exportLabels) ...[
          l.shoppingRemainingToBuy,
          l.shoppingAlreadyBought,
        ],
      };
      final footerLabels = [
        for (final l in exportLabels) ...[
          l.shoppingCreatedLabel,
          l.shoppingUpdatedLabel,
        ],
      ];

      for (var i = 0; i < lines.length; i++) {
        final line = lines[i];
        // The title is the line above its '=' underline.
        final isTitle =
            i + 1 < lines.length && RegExp(r'^=+$').hasMatch(lines[i + 1]);
        if (line.startsWith('=') ||
            isTitle ||
            sectionHeaders.contains(line) ||
            footerLabels.any(line.startsWith) ||
            legacyHeaderLeads.any(line.startsWith)) {
          continue;
        }

        // Parse item line
        String itemName = line.replaceAll(RegExp(r'^[☐☑✓✗-]\s*'), '').trim();
        if (itemName.isEmpty) continue;

        // Try to parse amount and unit
        double amount = 1.0;
        String unit = '';

        final amountMatch = RegExp(
          r'(\d+(?:\.\d+)?)\s*(\w+)?\s*(.+)',
        ).firstMatch(itemName);
        if (amountMatch != null) {
          // The capture group is unbounded digits, so `double.tryParse` can
          // answer Infinity — which reaches the edit dialog as the word
          // "Infinity", a value `parseSwedishDecimal` then refuses to read
          // back (BUT-1943, the same dead end one producer over).
          final parsed = double.tryParse(amountMatch.group(1) ?? '1.0');
          amount = parsed == null
              ? 1.0
              : _finiteAmountOr1(parsed, amountMatch.group(1));
          unit = amountMatch.group(2).orEmpty();
          itemName = amountMatch.group(3) ?? itemName;
        }

        final item = UnifiedShoppingItem.basic(
          name: itemName,
          amount: amount,
          unit: unit,
          category: AppLocale.current.shoppingCategoryImported,
        );

        itemsToAdd.add(item);
      }

      // Update the list
      List<UnifiedShoppingItem> newItems;
      if (clearExisting) {
        newItems = itemsToAdd;
      } else {
        newItems = [...list.items, ...itemsToAdd];
      }

      final updatedList = list.copyWith(items: newItems);
      await _updateList(updatedList);

      AppLogger.success('Imported ${itemsToAdd.length} items to ${list.name}');
      return true;
    } catch (e) {
      AppLogger.error('Failed to import items from text', e);
      return false;
    }
  }

  Future<String?> createListFromRecipe({
    required String recipeName,
    required List<String> ingredients,
    double servingMultiplier = 1.0,
  }) async {
    try {
      final items = ingredients.map((ingredient) {
        // Basic parsing of ingredient text
        final parts = ingredient.split(' ');
        double amount = 1.0;
        String unit = '';
        String name = ingredient;

        if (parts.isNotEmpty) {
          final firstPart = parts[0];
          final parsedAmount = double.tryParse(firstPart);
          if (parsedAmount != null) {
            // The PRODUCT is what lands in the field, so it is the product
            // that has to be finite: a finite amount times a large
            // multiplier overflows on its own. Checking the product also
            // covers the parsed value, and covers what site 1 cannot reach —
            // `firstPart` is raw ingredient text, and `double.tryParse`
            // accepts the literal tokens `Infinity` and `NaN`.
            final scaled = parsedAmount * servingMultiplier;
            amount = _finiteAmountOr1(scaled, firstPart);
            if (parts.length > 1) {
              unit = parts[1];
              name = parts.skip(2).join(' ');
            }
          }
        }

        return UnifiedShoppingItem.basic(
          name: name,
          amount: amount,
          unit: unit,
          category: AppLocale.current.shoppingCategoryRecipe,
        );
      }).toList();

      return await createList(
        AppLocale.current.shoppingPurchaseForRecipe(recipeName),
        items: items,
      );
    } catch (e) {
      AppLogger.error('Failed to create list from recipe', e);
      return null;
    }
  }
}
