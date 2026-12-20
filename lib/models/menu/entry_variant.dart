/// A dish's chosen alternative on one recipe line, kept on a person's own week
/// (BUT-2483, veckomenyn Del 4b).
library;

/// At most this many variants are stored on one week; `firestore.rules`
/// (`weekVariantsBounded`) checks each of them by index.
const int kMaxWeekVariants = 12;

/// The cap on a household week (`householdWeekVariantsOk`): twelve checked
/// rows on that week's update rule exceeded Firestore's 1000-expression limit
/// in the emulator.
const int kMaxHouseholdWeekVariants = 8;

/// The same cut `LineAlternative` makes to a stored alternative's name.
const int kMaxVariantChosenLength = 60;

/// `LineChoices.hashOf` is 16 hex characters.
const int kVariantLineHashLength = 16;

/// Highest line index a variant may point at.
const int kMaxVariantIngredientIndex = 499;

const int kMaxVariantReasonKeyLength = 40;

/// Bound on `entryId` and `personId`.
const int kMaxVariantIdLength = 128;

/// [choice] picks one alternative a recipe line offers ("smör eller
/// margarin"); [swap] replaces an ingredient (BUT-2488, not written yet).
enum EntryVariantKind { choice, swap }

class EntryVariant {
  /// The line's index in `recipe.core.ingredients`.
  final int ingredientIndex;

  /// `LineChoices.hashOf` of the line when the choice was made. A line whose
  /// text has changed since no longer carries this variant.
  final String lineHash;

  /// The alternative's name as the recipe's `lineChoices` stores it.
  final String chosen;

  final EntryVariantKind kind;

  /// The allergen or diet key the choice was made for; null when the person
  /// chose it themselves.
  final String? reasonKey;

  /// Set by the app rather than by the person.
  final bool auto;

  /// The household member the variant is for; null for the whole dish.
  final String? personId;

  const EntryVariant({
    required this.ingredientIndex,
    required this.lineHash,
    required this.chosen,
    this.kind = EntryVariantKind.choice,
    this.reasonKey,
    this.auto = false,
    this.personId,
  });

  /// Whether this variant fits every bound `firestore.rules` checks.
  bool get isWithinBounds =>
      ingredientIndex >= 0 &&
      ingredientIndex <= kMaxVariantIngredientIndex &&
      lineHash.length == kVariantLineHashLength &&
      chosen.isNotEmpty &&
      chosen.length <= kMaxVariantChosenLength &&
      (reasonKey == null ||
          (reasonKey!.isNotEmpty &&
              reasonKey!.length <= kMaxVariantReasonKeyLength)) &&
      (personId == null ||
          (personId!.isNotEmpty && personId!.length <= kMaxVariantIdLength));

  /// The stored row; [entryId] ties it to its dish on the week.
  Map<String, dynamic> toFirestore(String entryId) => {
    'entryId': entryId,
    'ingredientIndex': ingredientIndex,
    'lineHash': lineHash,
    'chosen': chosen,
    'kind': kind.name,
    'reasonKey': reasonKey,
    'auto': auto,
    'personId': personId,
  };

  static const _keys = {
    'entryId',
    'ingredientIndex',
    'lineHash',
    'chosen',
    'kind',
    'reasonKey',
    'auto',
    'personId',
  };

  /// The row's dish id and variant, or null for a row that does not have
  /// exactly the stored shape within its bounds. Every key must be present.
  static ({String entryId, EntryVariant variant})? fromFirestore(Object? raw) {
    if (raw is! Map ||
        raw.length != _keys.length ||
        !raw.keys.every(_keys.contains)) {
      return null;
    }
    final entryId = raw['entryId'];
    final index = raw['ingredientIndex'];
    final hash = raw['lineHash'];
    final chosen = raw['chosen'];
    final kind = EntryVariantKind.values.asNameMap()[raw['kind']];
    final reasonKey = raw['reasonKey'];
    final auto = raw['auto'];
    final personId = raw['personId'];
    if (entryId is! String ||
        entryId.isEmpty ||
        entryId.length > kMaxVariantIdLength ||
        index is! int ||
        hash is! String ||
        chosen is! String ||
        kind == null ||
        (reasonKey != null && reasonKey is! String) ||
        auto is! bool ||
        (personId != null && personId is! String)) {
      return null;
    }
    final variant = EntryVariant(
      ingredientIndex: index,
      lineHash: hash,
      chosen: chosen,
      kind: kind,
      reasonKey: reasonKey as String?,
      auto: auto,
      personId: personId as String?,
    );
    return variant.isWithinBounds ? (entryId: entryId, variant: variant) : null;
  }

  @override
  bool operator ==(Object other) =>
      other is EntryVariant &&
      other.ingredientIndex == ingredientIndex &&
      other.lineHash == lineHash &&
      other.chosen == chosen &&
      other.kind == kind &&
      other.reasonKey == reasonKey &&
      other.auto == auto &&
      other.personId == personId;

  @override
  int get hashCode => Object.hash(
    ingredientIndex,
    lineHash,
    chosen,
    kind,
    reasonKey,
    auto,
    personId,
  );
}
