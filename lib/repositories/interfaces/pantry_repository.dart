import 'package:butlery/models/pantry/pantry_checkoff_receipt.dart';
import 'package:butlery/models/pantry/pantry_item.dart';

/// A session-scoped preview for menu scoring and recipes. Full live reads
/// remain available for shopping and refreshes.
abstract interface class PantryPreview implements PantryRepository {
  Stream<List<PantryItem>> watchPreview(String userId);
  void refreshPantry();
}

/// Repository interface for the user's pantry ("skafferi") subcollection.
///
/// All methods are user-scoped; the [userId] parameter is explicit so that
/// callers (services, GDPR exports) can operate on arbitrary
/// users without going through auth state.
abstract class PantryRepository {
  /// Persists a new item and returns the generated document ID.
  Future<String> add(String userId, PantryItem item);

  /// Writes only [changes] to the item, plus who changed it and when
  /// (`updatedBy`, `updatedAt`). Per field, the latest change wins
  /// so a change to one field never overwrites
  /// another field changed on another device. [changes] comes from
  /// [PantryItem.changesFrom] or [PantryItem.editableFields]; an empty map
  /// writes nothing.
  ///
  /// With [before], the same update also replaces `previous` with what
  /// [before] stored for the changed fields, for Återställ (BUT-2140).
  /// Without it, `previous` is left as it is.
  ///
  /// With [requireOwnLastChange], a row someone else changed last is left
  /// alone and [PantryRowChangedByOtherException] is thrown: Återställ in a
  /// household's pantry must not undo another member's change (del 4).
  Future<void> updateFields(
    String userId,
    String itemId,
    Map<String, Object> changes, {
    PantryItem? before,
    bool requireOwnLastChange = false,
  });

  /// Changes the item's quantity by [delta], sent as a relative change
  /// ("Bocka av 2 av 6 skickas som delta: -2"), so two
  /// devices that each take 2 end with 4 less, not 2.
  Future<void> adjustQuantity(String userId, String itemId, double delta);

  Future<void> remove(String userId, String itemId);

  /// Writes several rows as one, all or none: each row's changes by its id,
  /// plus who changed it and when.
  Future<void> updateRows(
    String userId,
    Map<String, Map<String, Object>> changesById,
  );

  /// Removes [items] as one, all or none, and returns the rows it removed as
  /// they were stored. One bought or confirmed after [items] were read stays,
  /// and one already gone is left out.
  Future<List<PantryItem>> removeRows(String userId, List<PantryItem> items);

  /// Undoes [rows] as one, all or none (BUT-2491). Refused with
  /// [PantryRowChangedByOtherException] when a changed row is gone, when a
  /// removed row is there again, and, in a household's pantry, when someone
  /// else wrote a row last.
  Future<void> takeBack(String userId, List<PantryRowChange> rows);

  /// Whether [userId]'s pantry right now is a household's.
  Future<bool> isHousehold(String userId);

  Future<List<PantryItem>> getAll(String userId);

  Stream<List<PantryItem>> watchAll(String userId);

  /// [watchAll] with whether each snapshot came from the device's cache, so a
  /// caller that must not miss a row added on another device can wait for the
  /// server's copy. Also emits when only that flag changes.
  Stream<PantrySnapshot> watchAllWithSource(String userId);

  /// Export every pantry item for [userId] for GDPR Article 20.
  /// Returns raw `{id, data}` shapes. Ownership is structural (subcollection
  /// under `users/{userId}`); the implementation must still verify the
  /// authenticated caller IS [userId].
  Future<List<Map<String, dynamic>>> exportAllByUser(
    String userId, {
    int maxDocuments = 1000,
  });
}

/// One delivery of the pantry listener: the rows, and whether they came from
/// the device's cache rather than the server.
typedef PantrySnapshot = ({List<PantryItem> items, bool fromCache});

/// See [PantryRepository.updateFields].
class PantryRowChangedByOtherException implements Exception {
  const PantryRowChangedByOtherException();

  @override
  String toString() => 'PantryRowChangedByOtherException';
}
