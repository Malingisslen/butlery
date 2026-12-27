import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart' show immutable;

import 'package:butlery/models/menu/entry_variant.dart';

/// The choices and swaps a recipe is served with at one place in the week.
@immutable
class ServedSwaps {
  const ServedSwaps(this.variants, {this.alreadyCooked = false});

  final List<EntryVariant> variants;

  /// Food in a box: see `SwappedRows.read`.
  final bool alreadyCooked;

  @override
  bool operator ==(Object other) =>
      other is ServedSwaps &&
      other.alreadyCooked == alreadyCooked &&
      const ListEquality<EntryVariant>().equals(other.variants, variants);

  @override
  int get hashCode => Object.hash(alreadyCooked, variants.length);
}

/// What the food must be at the party a recipe is opened for (BUT-2546), as
/// the recipe page and cooking mode carry it. Never who needs it.
class GuestNeeds {
  const GuestNeeds(
    this.keys, {
    this.variants = const [],
    this.served = const {},
  }) : isRead = true;

  /// The week could not be read, so nobody knows what the guests need, or
  /// whether there are any.
  const GuestNeeds.unread()
    : keys = const {},
      variants = const [],
      served = const {},
      isRead = false;

  /// [keys] are known, but a week the dish may also stand in could not be read,
  /// so there may be more.
  const GuestNeeds.partlyRead(
    this.keys, {
    this.variants = const [],
    this.served = const {},
  }) : isRead = false;

  /// All of [parts] for one recipe: every need, and every way it is served.
  factory GuestNeeds.joined(
    Iterable<GuestNeeds> parts, {
    required bool isRead,
  }) {
    final keys = {for (final part in parts) ...part.keys};
    final served = {
      for (final part in parts) ...[
        if (part.variants.isNotEmpty) ServedSwaps(part.variants),
        ...part.served,
      ],
    };
    return isRead
        ? GuestNeeds(keys, served: served)
        : GuestNeeds.partlyRead(keys, served: served);
  }

  /// `PartyNeeds` keys, or keys a later app stored.
  final Set<String> keys;

  /// The choices and swaps of the one dish the recipe was opened from, as the
  /// week stores them, which is what the party page judges it by.
  final List<EntryVariant> variants;

  /// For a recipe opened outside the week: how it is served wherever it has
  /// choices or swaps. The worst of them counts.
  final Set<ServedSwaps> served;

  /// Whether [keys] is all there is to know.
  final bool isRead;

  /// These needs for a recipe that has its swaps written into it.
  GuestNeeds get withoutVariants =>
      isRead ? GuestNeeds(keys) : GuestNeeds.partlyRead(keys);

  @override
  bool operator ==(Object other) =>
      other is GuestNeeds &&
      other.isRead == isRead &&
      const SetEquality<String>().equals(other.keys, keys) &&
      const ListEquality<EntryVariant>().equals(other.variants, variants) &&
      const SetEquality<ServedSwaps>().equals(other.served, served);

  @override
  int get hashCode => Object.hash(
    isRead,
    const SetEquality<String>().hash(keys),
    variants.length,
    served.length,
  );
}
