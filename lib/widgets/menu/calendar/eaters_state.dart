/// What "Vilka äter?" holds while it is open, and the choice it ends on.
///
/// A person away on a trip that day (hushållet del 5b) is shown as
/// "Bortrest" and counts for nobody, but the sheet never stores the trip:
/// their stored tick is kept exactly as it was, so a save leaves them in the
/// stored presence when they were in it and never puts them in the away list
/// because of the trip.
library;

import 'package:flutter/foundation.dart';

import 'package:butlery/models/menu/slot_count_map.dart';

/// What the sheet ended on. [memberIds] is null when the whole household is
/// ticked (the "everyone" default); [count] is null when it equals the ticks.
class EatersChoice {
  const EatersChoice({
    required this.memberIds,
    required this.awayIds,
    required this.count,
    this.wholeDay = false,
    this.openRecipe = false,
    this.openParty = false,
    this.changed = true,
  });

  final List<String>? memberIds;
  final List<String> awayIds;
  final int? count;
  final bool wholeDay;
  final bool openRecipe;

  /// Closed by "Gör till bjudning" or "Bjudning" (BUT-2546). [changed] is
  /// false when there is then nothing to save first.
  final bool openParty;
  final bool changed;

  EatersChoice forParty({required bool changed}) => EatersChoice(
    memberIds: memberIds,
    awayIds: awayIds,
    count: count,
    wholeDay: wholeDay,
    openParty: true,
    changed: changed,
  );

  /// How many eat: the count, else the ticked members.
  int eaters(int rosterSize) => count ?? memberIds?.length ?? rosterSize;

  bool sameAs(EatersChoice other) =>
      count == other.count &&
      wholeDay == other.wholeDay &&
      (memberIds?.join(',') ?? '*') == (other.memberIds?.join(',') ?? '*');
}

class EatersState extends ChangeNotifier {
  /// [ticked] is the stored selection, travellers included as stored;
  /// [travellers] are the roster members away on a trip at this meal.
  EatersState({
    required this.allIds,
    required this.ticked,
    required int? count,
    Set<String> travellers = const {},
  }) : travellers = travellers.intersection(allIds.toSet()) {
    _count = count == present ? null : count;
  }

  final List<String> allIds;

  /// The stored ticks; a traveller's stays as it was stored.
  final Set<String> ticked;
  final Set<String> travellers;
  int? _count;

  /// Who eats: the ticked members not away on a trip.
  Set<String> get eating => ticked.difference(travellers);

  int get present => eating.length;
  int get eaters => _count ?? present;
  int get guests => eaters > present ? eaters - present : 0;

  void setEaters(int value) {
    final v = value.clamp(kMinEaterCount, kMaxEaterCount);
    _count = v == present ? null : v;
    notifyListeners();
  }

  void toggle(String id) {
    if (travellers.contains(id)) return;
    final explicit = _count;
    if (ticked.contains(id)) {
      if (present <= 1) return;
      ticked.remove(id);
      if (explicit != null) _count = explicit - 1;
    } else {
      ticked.add(id);
      if (explicit != null) _count = explicit + 1;
    }
    final c = _count;
    if (c != null) {
      final v = c.clamp(kMinEaterCount, kMaxEaterCount);
      _count = v == present ? null : v;
    }
    notifyListeners();
  }

  /// "Everyone" is every member ticked as stored, so with a traveller who
  /// was stored as home it is every member who is not travelling.
  EatersChoice choice({bool wholeDay = false}) {
    final everyone = ticked.length == allIds.length;
    return EatersChoice(
      memberIds: everyone
          ? null
          : [
              for (final id in allIds)
                if (ticked.contains(id)) id,
            ],
      awayIds: everyone
          ? const []
          : [
              for (final id in allIds)
                if (!ticked.contains(id)) id,
            ],
      count: _count,
      wholeDay: wholeDay,
    );
  }
}
