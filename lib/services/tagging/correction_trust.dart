import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import 'package:butlery/models/recipe/recipe_ownership.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tri_state.dart';

/// Who reads the recipes on this device, and which of other people's "free
/// from" they have said yes to.
abstract interface class CorrectionReader {
  /// The signed-in user, or null.
  String? get viewerId;

  /// The [CorrectionTrust.fingerprint] stored when the viewer confirmed
  /// [allergenKey] on [recipeId], or null.
  String? confirmedFingerprint(String recipeId, String allergenKey);
}

/// Whose allergen corrections count for the person reading (BUT-2607, Malin
/// 2026-12-22 "Först när de bekräftat"): one's own, and those one has
/// confirmed. Read by `AllergenVerdict`, so no verdict decides this itself.
///
/// Static because the verdict is a pure function called from filters, menus
/// and widgets that hold only the recipe. Without a [reader] nothing but
/// CONTAINS counts.
abstract final class CorrectionTrust {
  static CorrectionReader? _reader;

  static final _Changes _changes = _Changes();

  /// Fires when a verdict may have changed though no recipe did.
  static Listenable get changes => _changes;

  // The service that sets this lives in the DI container; tests set their own.
  // ignore: use_setters_to_change_properties
  static void readAs(CorrectionReader? reader) {
    _reader = reader;
    notifyChanged();
  }

  static void notifyChanged() => _changes.fire();

  static String? get viewerId => _reader?.viewerId;

  /// Whether the viewer owns [recipe]. Both names it carries must agree.
  static bool viewerOwns(Recipe recipe) {
    final viewer = viewerId;
    return viewer != null &&
        viewer.isNotEmpty &&
        recipe.createdBy == viewer &&
        recipe.ownerUid == viewer;
  }

  /// Whether the viewer made the correction of [allergenKey]. Only a recipe's
  /// owner can write corrections on it, and each one they make is dated.
  static bool madeByViewer(Recipe recipe, String allergenKey) =>
      viewerOwns(recipe) &&
      (recipe.tagOverrides?.allergenEditedAt.containsKey(allergenKey) ?? false);

  /// Whether the viewer has confirmed the correction of [allergenKey] as it
  /// stands now.
  static bool confirmedByViewer(Recipe recipe, String allergenKey) {
    final stored = _reader?.confirmedFingerprint(recipe.id, allergenKey);
    return stored != null && stored == fingerprint(recipe, allergenKey);
  }

  static bool allergenCounts(Recipe recipe, String allergenKey) =>
      madeByViewer(recipe, allergenKey) ||
      confirmedByViewer(recipe, allergenKey);

  /// What a confirmation answered: the correction, when it was made, the
  /// ingredient lines, and whether the app itself finds the allergen. A
  /// change to any of them makes the stored answer lapse.
  static String fingerprint(Recipe recipe, String allergenKey) {
    final overrides = recipe.tagOverrides;
    final answered = jsonEncode([
      allergenKey,
      overrides?.allergenOverrides[allergenKey]?.name,
      overrides?.allergenEditedAt[allergenKey]?.millisecondsSinceEpoch,
      recipe.tagResult?.getAllergenStatus(allergenKey) == TriState.contains,
      recipe.ingredients,
    ]);
    return sha256.convert(utf8.encode(answered)).toString().substring(0, 32);
  }
}

class _Changes extends ChangeNotifier {
  void fire() => notifyListeners();
}
