/// Why Spara cannot save yet.
enum RecipeSaveBlockerKind {
  title,
  titleTooShort,
  titleTooLong,
  titleNotAllowed,
  descriptionTooLong,
  descriptionNotAllowed,
  ingredients,
  instructions,
  ingredientTooLong,
  ingredientNotAllowed,
  stepTooLong,
  stepNotAllowed,

  /// A check on the form's own bookkeeping failed; nothing the user typed is
  /// wrong, so the hint asks them to reopen the recipe.
  internal,
}

/// One thing that stops a save, with the row it is on when it has one.
class RecipeSaveBlocker {
  final RecipeSaveBlockerKind kind;

  /// The row's index among the ingredient lines or the steps.
  final int? index;

  const RecipeSaveBlocker._(this.kind, [this.index]);

  static const title = RecipeSaveBlocker._(RecipeSaveBlockerKind.title);
  static const titleTooShort = RecipeSaveBlocker._(
    RecipeSaveBlockerKind.titleTooShort,
  );
  static const titleTooLong = RecipeSaveBlocker._(
    RecipeSaveBlockerKind.titleTooLong,
  );
  static const titleNotAllowed = RecipeSaveBlocker._(
    RecipeSaveBlockerKind.titleNotAllowed,
  );
  static const descriptionTooLong = RecipeSaveBlocker._(
    RecipeSaveBlockerKind.descriptionTooLong,
  );
  static const descriptionNotAllowed = RecipeSaveBlocker._(
    RecipeSaveBlockerKind.descriptionNotAllowed,
  );
  static const ingredients = RecipeSaveBlocker._(
    RecipeSaveBlockerKind.ingredients,
  );
  static const instructions = RecipeSaveBlocker._(
    RecipeSaveBlockerKind.instructions,
  );
  static const internal = RecipeSaveBlocker._(RecipeSaveBlockerKind.internal);

  const RecipeSaveBlocker.ingredientTooLong(int index)
    : this._(RecipeSaveBlockerKind.ingredientTooLong, index);
  const RecipeSaveBlocker.ingredientNotAllowed(int index)
    : this._(RecipeSaveBlockerKind.ingredientNotAllowed, index);
  const RecipeSaveBlocker.stepTooLong(int index)
    : this._(RecipeSaveBlockerKind.stepTooLong, index);
  const RecipeSaveBlocker.stepNotAllowed(int index)
    : this._(RecipeSaveBlockerKind.stepNotAllowed, index);

  /// Whether the blocker sits on one ingredient line or step.
  bool get isRow => index != null;

  /// Whether the row is a step rather than an ingredient line.
  bool get isStep =>
      kind == RecipeSaveBlockerKind.instructions ||
      kind == RecipeSaveBlockerKind.stepTooLong ||
      kind == RecipeSaveBlockerKind.stepNotAllowed;

  @override
  bool operator ==(Object other) =>
      other is RecipeSaveBlocker && other.kind == kind && other.index == index;

  @override
  int get hashCode => Object.hash(kind, index);

  @override
  String toString() =>
      'RecipeSaveBlocker.${kind.name}${index == null ? '' : '($index)'}';
}
