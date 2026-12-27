/// A dish's chosen alternative on one recipe line, kept on a person's own week
/// (BUT-2483, veckomenyn Del 4b).
library;

import 'package:collection/collection.dart' show DeepCollectionEquality;

/// At most this many variants are stored on one week; `firestore.rules`
/// (`weekVariantsBounded`) checks each of them by index.
const int kMaxWeekVariants = 12;

/// The cap on a household week (`householdWeekVariantsOk`): thirteen checked
/// rows on that week's update rule exceeded Firestore's 1000-expression limit
/// in the emulator.
const int kMaxHouseholdWeekVariants = 10;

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
/// margarin"); [swap] replaces a whole row (BUT-2488).
/// [portionSwap] is a swap for the portions of whoever eats the dish and has
/// the need in `reasonKey`; the rest is cooked as written (BUT-2488 del 5).
/// [unreadable] is a row from a later app version: it changes the dish in a
/// way this version cannot read, so nothing here may say what the dish is
/// free of, and the row goes back as it was stored ([EntryVariant.raw]).
enum EntryVariantKind { choice, swap, portionSwap, unreadable }

/// Who a [EntryVariantKind.portionSwap] is cooked for at one meal, worked out
/// on the phone each time the dish is shown: `self` is the signed-in person,
/// `names` those whose name may be shown, `unnamed` how many more there are.
/// `portions` of `total` get the swap. `group` tells those who eat with other
/// swaps apart when the rest is the same, as for two people with no name. `nth`
/// is 1, and counts on for each further group with nobody to name, so that its
/// rows can say "en annan i hushållet"; it says nothing of who they are.
typedef PortionShare = ({
  int group,
  bool self,
  List<String> names,
  int unnamed,
  int nth,
  int portions,
  int total,
});

class EntryVariant {
  /// The line's index in `recipe.core.ingredients`.
  final int ingredientIndex;

  /// `LineChoices.hashOf` of the line when the choice was made. A line whose
  /// text has changed since no longer carries this variant.
  final String lineHash;

  /// For a choice, the alternative's name as the recipe's `lineChoices`
  /// stores it; for a swap, the whole row as it is cooked ("2 dl havregrädde").
  final String chosen;

  final EntryVariantKind kind;

  /// The allergen or diet key the choice was made for; null when the person
  /// chose it themselves.
  final String? reasonKey;

  /// Set by the app rather than by the person.
  final bool auto;

  /// The household member the variant is for; null for the whole dish.
  final String? personId;

  /// The stored row of an [EntryVariantKind.unreadable] variant; null for
  /// every other.
  final Map<String, dynamic>? raw;

  /// Set only on the copies handed to a view or the shopping list, never on
  /// the week itself, and never stored: who eats what is nobody else's to read
  /// off the dish.
  final PortionShare? share;

  const EntryVariant({
    required this.ingredientIndex,
    required this.lineHash,
    required this.chosen,
    this.kind = EntryVariantKind.choice,
    this.reasonKey,
    this.auto = false,
    this.personId,
    this.share,
  }) : raw = null;

  /// A row this version cannot read, kept as it is stored.
  const EntryVariant.unreadable(Map<String, dynamic> this.raw)
    : ingredientIndex = 0,
      lineHash = '',
      chosen = '',
      kind = EntryVariantKind.unreadable,
      reasonKey = null,
      auto = false,
      personId = null,
      share = null;

  bool get isChoice => kind == EntryVariantKind.choice;

  bool get isPortionSwap => kind == EntryVariantKind.portionSwap;

  /// This row for the portions in [share].
  EntryVariant sharedBy(PortionShare share) => EntryVariant(
    ingredientIndex: ingredientIndex,
    lineHash: lineHash,
    chosen: chosen,
    kind: kind,
    reasonKey: reasonKey,
    auto: auto,
    personId: personId,
    share: share,
  );

  /// This row as if the whole dish were cooked with it.
  EntryVariant get onWholeDish => EntryVariant(
    ingredientIndex: ingredientIndex,
    lineHash: lineHash,
    chosen: chosen,
    kind: EntryVariantKind.swap,
    auto: auto,
  );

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
    ...?raw,
    'entryId': entryId,
    if (raw == null) ..._fields,
  };

  Map<String, dynamic> get _fields => {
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

  /// The row's dish id and variant. A row without exactly the stored shape
  /// within its bounds is [EntryVariantKind.unreadable]. Null for a row that
  /// names no dish, and for a malformed choice: a dish judged without its
  /// choice reads as the recipe does, which is never safer than it is.
  static ({String entryId, EntryVariant variant})? fromFirestore(Object? raw) {
    final read = _read(raw);
    if (read != null) return read;
    if (raw is! Map || raw['kind'] == EntryVariantKind.choice.name) return null;
    final entryId = raw['entryId'];
    if (entryId is! String || entryId.isEmpty) return null;
    return (
      entryId: entryId,
      variant: EntryVariant.unreadable({
        for (final e in raw.entries) '${e.key}': e.value,
      }),
    );
  }

  static ({String entryId, EntryVariant variant})? _read(Object? raw) {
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
        kind == EntryVariantKind.unreadable ||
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
    if (variant.isPortionSwap && (reasonKey == null || personId != null)) {
      return null;
    }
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
      other.personId == personId &&
      _sameShare(other.share, share) &&
      const DeepCollectionEquality().equals(other.raw, raw);

  static bool _sameShare(PortionShare? a, PortionShare? b) =>
      a?.self == b?.self &&
      a?.unnamed == b?.unnamed &&
      a?.nth == b?.nth &&
      a?.portions == b?.portions &&
      a?.total == b?.total &&
      const DeepCollectionEquality().equals(a?.names, b?.names);

  @override
  int get hashCode => Object.hash(
    ingredientIndex,
    lineHash,
    chosen,
    kind,
    reasonKey,
    auto,
    personId,
    const DeepCollectionEquality().hash(raw),
  );
}
