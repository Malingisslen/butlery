import 'package:collection/collection.dart';

import 'package:butlery/models/menu/entry_variant.dart';

/// What the food must be at the party a recipe is opened for (BUT-2546), as
/// the recipe page and cooking mode carry it. Never who needs it.
class GuestNeeds {
  const GuestNeeds(this.keys, {this.variants = const []}) : isRead = true;

  /// The week could not be read, so nobody knows what the guests need, or
  /// whether there are any.
  const GuestNeeds.unread()
    : keys = const {},
      variants = const [],
      isRead = false;

  /// [keys] are known, but a week the dish may also stand in could not be read,
  /// so there may be more.
  const GuestNeeds.partlyRead(this.keys, {this.variants = const []})
    : isRead = false;

  /// `PartyNeeds` keys, or keys a later app stored.
  final Set<String> keys;

  /// The dish's choices and swaps as the week stores them, which is what the
  /// party page judges it by.
  final List<EntryVariant> variants;

  /// Whether [keys] is all there is to know.
  final bool isRead;

  /// These needs for a recipe that has [variants] written into it.
  GuestNeeds get withoutVariants =>
      isRead ? GuestNeeds(keys) : GuestNeeds.partlyRead(keys);

  @override
  bool operator ==(Object other) =>
      other is GuestNeeds &&
      other.isRead == isRead &&
      const SetEquality<String>().equals(other.keys, keys) &&
      const ListEquality<EntryVariant>().equals(other.variants, variants);

  @override
  int get hashCode => Object.hash(
    isRead,
    const SetEquality<String>().hash(keys),
    variants.length,
  );
}
