// lib/widgets/shopping/shopping_row_menu.dart
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/widgets/common/menus/butlery_menu.dart';

/// One entry of [ShoppingRowMenu].
class ShoppingRowAction {
  const ShoppingRowAction({
    required this.label,
    required this.icon,
    required this.onSelected,
  });

  final String label;
  final IconData icon;
  final VoidCallback onSelected;
}

/// The row's ⋮ menu: what the old row showed as three icon buttons.
class ShoppingRowMenu extends StatelessWidget {
  const ShoppingRowMenu({
    required this.itemName,
    required this.actions,
    super.key,
  });

  final String itemName;
  final List<ShoppingRowAction> actions;

  @override
  Widget build(BuildContext context) {
    return ButleryMenu<int>(
      iconColor: Theme.of(context).colorScheme.onSurfaceVariant,
      semanticLabel: context.l10n.a11yShoppingItemMoreOptions(itemName),
      onSelected: (i) => actions[i].onSelected(),
      choices: [
        for (final (i, action) in actions.indexed)
          ButleryMenuChoice<int>(
            value: i,
            label: action.label,
            icon: action.icon,
          ),
      ],
    );
  }
}
