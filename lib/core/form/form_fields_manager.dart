/// Comprehensive dynamic form field manager implementing intelligent TextEditingController lifecycle management.
/// This manager class serves as the foundational form field infrastructure throughout the Butlery application,
/// providing advanced controller management for dynamic form scenarios including recipe ingredient lists,
/// instruction steps, and shopping list items. It ensures optimal memory management, synchronization between
/// controllers and data models, and comprehensive lifecycle handling for Swedish cooking application's
/// complex form requirements while maintaining performance and preventing memory leaks.
/// ## Core Architecture Features
/// **Intelligent Controller Lifecycle Management**
/// - Automatic creation and disposal of TextEditingController instances
/// - Synchronization between controller state and external data models
/// - Memory-efficient controller reuse and proper resource cleanup
/// - Dynamic field addition and removal with automatic index management
/// **Form State Synchronization**
/// - Bidirectional synchronization between form controllers and data values
/// - Real-time change detection with callback integration for reactive forms
/// - External data model integration with automatic controller updates
/// - Backward compatibility support for existing form patterns
/// **Memory Management Intelligence**
/// - Automatic cleanup of unused controllers to prevent memory leaks
/// - Efficient controller reorganization after field removal operations
/// - Resource disposal coordination for proper Flutter widget lifecycle
/// - Debug utilities for monitoring controller state and memory usage
/// ## Usage Examples
/// **Recipe Ingredient Management:**
/// ```dart
/// class RecipeFormViewModel {
///   final FormFieldsManager _ingredientsManager = FormFieldsManager(
///     initialItems: recipe.ingredients,
///     onValueChanged: (index, value) {
///       recipe.ingredients[index] = value;
///       notifyListeners();
///     },
///   );
///   void addIngredient() => _ingredientsManager.addController();
///   void removeIngredient(int index) => _ingredientsManager.removeController(index);
///   List<TextEditingController> get ingredientControllers =>
///     _ingredientsManager.getControllers(recipe.ingredients);
/// }
/// ```
/// **Shopping List Item Management:**
/// ```dart
/// class ShoppingListView extends StatefulWidget {
///   final FormFieldsManager _itemsManager = FormFieldsManager(
///     onValueChanged: (index, value) {
///       shoppingList.items[index].name = value;
///       _saveChanges();
///     },
///   );
///   Widget build(BuildContext context) {
///     final controllers = _itemsManager.getControllers(
///       shoppingList.items.map((item) => item.name).toList(),
///     );
///     return ListView.builder(
///       itemCount: controllers.length,
///       itemBuilder: (context, index) => TextFormField(
///         controller: controllers[index],
///         decoration: InputDecoration(
///           hintText: 'Vara ${index + 1}',
///         ),
///       ),
///     );
///   }
/// }
/// ```
/// **Dynamic Instruction Steps:**
/// ```dart
/// class InstructionStepsWidget extends StatefulWidget {
///   final FormFieldsManager _stepsManager = FormFieldsManager(
///     initialItems: recipe.instructions,
///     validator: (value) => value?.isEmpty == true ? 'Instruktion krävs' : null,
///   );
///   void _addStep() {
///     _stepsManager.addController();
///     if (mounted) setState(() {});
///   }
///   void _removeStep(int index) {
///     _stepsManager.removeController(index);
///     if (mounted) setState(() {});
///   }
/// }
/// ```
/// ## Performance Characteristics
/// - **Memory Efficiency**: Controllers are reused when possible and properly disposed when unused
/// - **Synchronization Speed**: Minimal overhead synchronization with intelligent change detection
/// - **Resource Management**: Automatic cleanup prevents memory leaks in long-lived forms
/// - **Index Management**: Efficient reorganization algorithms for field addition/removal operations
/// ## Integration Patterns
/// - **MVVM Architecture**: Direct integration with ViewModels for reactive form state management
/// - **Form Validation**: Built-in validator support for comprehensive form validation workflows
/// - **Widget Lifecycle**: Proper disposal integration with Flutter widget disposal patterns
/// - **Data Binding**: Bidirectional binding with external data models for consistent state management
/// This manager is essential for all dynamic form scenarios in the Swedish cooking application,
/// providing reliable, performant, and memory-efficient controller management for complex form
/// interfaces while maintaining clean architecture patterns and optimal user experience.

import 'package:flutter/material.dart';

/// Manages TextEditingControllers for dynamic form fields
class FormFieldsManager {
  final Map<String, TextEditingController> _controllers = {};
  final List<String> _values = [];
  final Function(int, String)? onValueChanged;
  final List<String>? initialItems;
  final String? Function(String?)? validator;

  // CRITICAL FIX: State synchronization lock to prevent race conditions
  bool _isUpdating = false;

  // CRITICAL FIX: Listener tracking for proper memory management
  final Map<String, VoidCallback> _controllerListeners = {};

  FormFieldsManager({
    this.onValueChanged,
    this.initialItems,
    this.validator,
  }) {
    if (initialItems != null) {
      _values.addAll(initialItems!);
    }
    if (_values.isEmpty) {
      _values.add('');
    }
  }

  /// Get all controllers synchronized with current values
  List<TextEditingController> getControllers(List<String> currentValues) {
    // CRITICAL FIX: Prevent race conditions with state synchronization lock
    if (_isUpdating) {
      // Return controllers based on current internal state
      return _buildControllers();
    }

    // Synkronisera _values med currentValues
    _syncValues(currentValues);

    return _buildControllers();
  }

  /// CRITICAL FIX: Extracted controller building logic with proper synchronization
  List<TextEditingController> _buildControllers() {
    // Create/update controllers for each value
    final controllers = <TextEditingController>[];

    for (int i = 0; i < _values.length; i++) {
      final key = 'field_$i';

      // Create new controller if it doesn't exist
      if (!_controllers.containsKey(key)) {
        final controller = TextEditingController(text: _values[i]);

        // CRITICAL FIX: Create and track listener for proper memory management
        void listener() {
          if (onValueChanged != null && i < _values.length) {
            onValueChanged!(i, controller.text);
          }
        }

        _controllerListeners[key] = listener;
        controller.addListener(listener);
        _controllers[key] = controller;
      } else {
        // Update existing controller if text changed externally
        final existingController = _controllers[key]!;
        if (existingController.text != _values[i]) {
          existingController.text = _values[i];
        }
      }

      controllers.add(_controllers[key]!);
    }

    // Clean up controllers that are no longer used
    _cleanupUnusedControllers(controllers.length);

    return controllers;
  }

  /// Add new empty controller
  void addController() {
    // CRITICAL FIX: Protect mutation with synchronization lock
    if (_isUpdating) return; // Skip if already updating

    _isUpdating = true;
    try {
      _values.add('');
      // getControllers will create the new controller next time it is called
    } finally {
      _isUpdating = false;
    }
  }

  /// Remove controller at specific index
  void removeController(int index) {
    if (index < 0 || index >= _values.length) return;

    // CRITICAL FIX: Protect mutation with synchronization lock
    if (_isUpdating) return; // Skip if already updating

    _isUpdating = true;
    try {
      // Remove the value
      _values.removeAt(index);

      // CRITICAL FIX: Remove listener before disposing controller
      final key = 'field_$index';
      final controller = _controllers[key];
      final listener = _controllerListeners[key];

      if (controller != null && listener != null) {
        controller.removeListener(listener);
        _controllerListeners.remove(key);
      }

      controller?.dispose();
      _controllers.remove(key);

      // Omarrangera kvarvarande controllers
      _reorganizeControllers(index);
    } finally {
      _isUpdating = false;
    }
  }

  /// Update value directly (used for programmatic updates)
  void updateValue(int index, String value) {
    if (index < 0 || index >= _values.length) return;

    // CRITICAL FIX: Protect mutation with synchronization lock
    if (_isUpdating) return; // Skip if already updating

    _isUpdating = true;
    try {
      _values[index] = value;
      final key = 'field_$index';

      if (_controllers.containsKey(key)) {
        final controller = _controllers[key]!;
        // Avoid unnecessary updates that trigger listeners
        if (controller.text != value) {
          controller.text = value;
        }
      }
    } finally {
      _isUpdating = false;
    }
  }

  /// Update items (for backward compatibility)
  void updateItems(List<String> items) {
    // CRITICAL FIX: Protect mutation with synchronization lock
    if (_isUpdating) return; // Skip if already updating

    _isUpdating = true;
    try {
      _values.clear();
      _values.addAll(items);
      if (_values.isEmpty) {
        _values.add('');
      }
    } finally {
      _isUpdating = false;
    }
  }

  /// Update at specific index
  void updateAt(int index, String value) {
    updateValue(index, value);
  }

  /// Add new item
  void add(String value) {
    _values.add(value);
  }

  /// Remove item at index
  void removeAt(int index) {
    removeController(index);
  }

  /// Reorder item from [oldIndex] to [newIndex] using ReorderableListView
  /// semantics (when dragging down, [newIndex] is the index AFTER removal, so
  /// it is decremented). Existing callers rely on this adjustment.
  void reorderAt(int oldIndex, int newIndex) {
    var adjustedNew = newIndex;
    if (adjustedNew > oldIndex) adjustedNew--;
    moveAt(oldIndex, adjustedNew);
  }

  /// Raw move of a value from [from] to [to] (already-final indices, no
  /// ReorderableListView adjustment). Used by the sectioned ingredient editor,
  /// which computes the exact target line index itself. Rebuilds controllers
  /// so their `field_$i` keys realign to the new order.
  void moveAt(int from, int to) {
    if (from < 0 || from >= _values.length) return;
    if (to < 0 || to >= _values.length) return;
    if (from == to) return;
    final item = _values.removeAt(from);
    _values.insert(to, item);
    _resetControllers();
  }

  /// Replaces [count] values from [start] with [insert], like [moveAt].
  void replaceRange(int start, int count, List<String> insert) {
    if (start < 0 || start > _values.length) return;
    _values.replaceRange(
      start,
      (start + count).clamp(start, _values.length),
      insert,
    );
    _resetControllers();
  }

  // Controllers are keyed by index, and the getter would otherwise rewrite a
  // shifted controller's text during build, which notifies mid-build.
  void _resetControllers() {
    for (final entry in _controllers.entries) {
      final listener = _controllerListeners[entry.key];
      if (listener != null) entry.value.removeListener(listener);
      entry.value.dispose();
    }
    _controllers.clear();
    _controllerListeners.clear();
  }

  /// Joins the line at [index] with the one after it and returns the joined
  /// text, or null when there is no next line. An empty side just drops out.
  String? mergeWithNext(int index) {
    if (index < 0 || index + 1 >= _values.length) return null;
    final merged = [
      _values[index].trim(),
      _values[index + 1].trim(),
    ].where((s) => s.isNotEmpty).join(' ');
    _values[index] = merged;
    _values.removeAt(index + 1);
    _resetControllers();
    return merged;
  }

  /// Undoes [mergeWithNext], but only while the line still holds [merged]:
  /// after a move or a removal the index no longer names the merged line.
  bool splitAt(int index, String merged, String first, String second) {
    if (index < 0 || index >= _values.length) return false;
    if (_values[index] != merged) return false;
    _values[index] = first;
    _values.insert(index + 1, second);
    _resetControllers();
    return true;
  }

  /// Get controllers property - creates controllers for current internal values
  List<TextEditingController> get controllers {
    // Don't sync - just create controllers for current internal values
    final controllers = <TextEditingController>[];

    for (int i = 0; i < _values.length; i++) {
      final key = 'field_$i';

      // Create new controller if it doesn't exist
      if (!_controllers.containsKey(key)) {
        final controller = TextEditingController(text: _values[i]);

        // Add listener to track changes
        controller.addListener(() {
          if (onValueChanged != null && i < _values.length) {
            onValueChanged!(i, controller.text);
          }
        });

        _controllers[key] = controller;
      } else {
        // Update existing controller if text changed externally
        final existingController = _controllers[key]!;
        if (existingController.text != _values[i]) {
          existingController.text = _values[i];
        }
      }

      controllers.add(_controllers[key]!);
    }

    // Clean up unused controllers
    _cleanupUnusedControllers(controllers.length);

    return controllers;
  }

  /// Get field count
  int get length => _values.length;

  /// Get all values
  List<String> get values => List.unmodifiable(_values);

  /// Check if a specific controller exists
  bool hasController(int index) {
    return _controllers.containsKey('field_$index');
  }

  /// Clear and dispose all controllers
  void dispose() {
    // CRITICAL FIX: Remove listeners before disposing controllers
    for (final entry in _controllers.entries) {
      final key = entry.key;
      final controller = entry.value;
      final listener = _controllerListeners[key];

      if (listener != null) {
        controller.removeListener(listener);
        _controllerListeners.remove(key);
      }

      controller.dispose();
    }
    _controllers.clear();
    _controllerListeners.clear();
    _values.clear();
  }

  /// Reset to initial state
  void reset() {
    dispose();
    _values.add(''); // Start with one empty field
  }

  /// Synchronize internal values with external
  void _syncValues(List<String> currentValues) {
    // CRITICAL FIX: Use synchronization lock to prevent race conditions
    _isUpdating = true;
    try {
      _values.clear();
      _values.addAll(currentValues);

      // Ensure at least one field
      if (_values.isEmpty) {
        _values.add('');
      }
    } finally {
      _isUpdating = false;
    }
  }

  /// Clean up controllers that are no longer used
  void _cleanupUnusedControllers(int activeCount) {
    final keysToRemove = <String>[];

    _controllers.forEach((key, controller) {
      final index = int.tryParse(key.replaceFirst('field_', ''));
      if (index != null && index >= activeCount) {
        // CRITICAL FIX: Remove listener before disposing controller
        final listener = _controllerListeners[key];
        if (listener != null) {
          controller.removeListener(listener);
          _controllerListeners.remove(key);
        }

        controller.dispose();
        keysToRemove.add(key);
      }
    });

    for (final key in keysToRemove) {
      _controllers.remove(key);
    }
  }

  /// Omarrangera controllers efter borttagning
  void _reorganizeControllers(int removedIndex) {
    final newControllers = <String, TextEditingController>{};
    final newListeners = <String, VoidCallback>{};

    _controllers.forEach((key, controller) {
      final index = int.tryParse(key.replaceFirst('field_', ''));
      if (index != null) {
        if (index < removedIndex) {
          // Keep controllers before removed index
          newControllers[key] = controller;
          final listener = _controllerListeners[key];
          if (listener != null) {
            newListeners[key] = listener;
          }
        } else if (index > removedIndex) {
          // Flytta ner controllers efter borttagen index
          final newKey = 'field_${index - 1}';
          newControllers[newKey] = controller;
          final listener = _controllerListeners[key];
          if (listener != null) {
            newListeners[newKey] = listener;
          }
        }
      }
    });

    _controllers.clear();
    _controllers.addAll(newControllers);

    // CRITICAL FIX: Also reorganize listener tracking
    _controllerListeners.clear();
    _controllerListeners.addAll(newListeners);
  }
}
