// lib/viewmodels/recipe_list/recipe_selection_manager.dart

import 'package:butlery/viewmodels/selection_mode_mixin.dart';
import 'package:flutter/foundation.dart';

/// Manages multi-select state for recipe list bulk operations.
class RecipeSelectionManager extends ChangeNotifier with SelectionModeMixin {
  @override
  void selectAll(Iterable<String> visibleIds) => tickAll(visibleIds);
}
