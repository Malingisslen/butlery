import 'package:butlery/models/menu/meal_box.dart';

/// Another household member changed the box after the person looked at it, so
/// Ångra leaves it alone (BUT-2561, as the pantry's Återställ does).
class MealBoxChangedByOtherException implements Exception {
  const MealBoxChangedByOtherException();

  @override
  String toString() => 'MealBoxChangedByOtherException';
}

/// The signed-in user's fridge and freezer boxes (BUT-2486, part 5), their
/// own or, once merged, their household's.
abstract class MealBoxRepository {
  /// At most [limit] boxes, unordered.
  Future<List<MealBox>> list({int limit});

  /// Stores a new box and returns its id.
  Future<String> add(MealBox box);

  Future<void> setCount(String id, int count);

  /// Changes a box's count by [delta] on the server (`increment`), so two
  /// people stepping at once both count, also offline. A result outside 0-99
  /// is refused by the rules.
  Future<void> adjustCount(String id, int delta);

  /// Folds the lunch takes [eatenKeys] into [box]'s count: that food is eaten.
  Future<void> foldTakes(MealBox box, Iterable<String> eatenKeys);

  /// Folds [box]'s lunches before [today] into its count, or deletes it when
  /// it has been empty for [emptyGrace], and returns the box as it stands, or
  /// null when it is gone. A household's box is tidied in a transaction on
  /// its stored state, so two phones tidying at once take nothing off twice.
  Future<MealBox?> tidy(
    MealBox box, {
    required DateTime today,
    required Duration emptyGrace,
  });

  Future<void> delete(String id);

  /// Writes [box] back under its own id, takes included: undoes a [delete].
  /// Throws [MealBoxChangedByOtherException] in a household when another
  /// member has written the box meanwhile.
  Future<void> restore(MealBox box);

  Future<void> setStoredOn(String id, DateTime storedOn);

  /// Moves what is left of [box] into a new box at [to], stored on
  /// [storedOn], and returns its id. The boxes planned lunches take stay in
  /// [box]; with none planned, [box] is deleted. One batch.
  Future<String> move(MealBox box, MealBoxLocation to, DateTime storedOn);

  /// Undoes [move]: deletes [movedId] and writes [original] back. One batch;
  /// in a household a transaction that throws
  /// [MealBoxChangedByOtherException] when another member changed either box.
  Future<void> undoMove(MealBox original, String movedId);
}
