// lib/services/unified/modules/shopping_list_management_module.dart

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/repositories/interfaces/shopping_repository.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/core/utils/logger.dart';

/// Shopping list management module for all list CRUD operations.
class ShoppingListManagementModule {
  final ShoppingRepository repository;
  final List<UnifiedShoppingList> lists;
  final String? Function() getActiveListId;
  final void Function(String?) setActiveListId;
  final void Function() notifyListeners;
  final String? Function() getCurrentUserId;
  final String? Function() getCurrentUserDisplayName;
  final Future<void> Function() saveActiveListId;
  final Future<bool> Function(String id)? ensureRows;

  ShoppingListManagementModule({
    required this.repository,
    required this.lists,
    required this.getActiveListId,
    required this.setActiveListId,
    required this.notifyListeners,
    required this.getCurrentUserId,
    required this.getCurrentUserDisplayName,
    required this.saveActiveListId,
    this.ensureRows,
  });

  Future<String?> createPersonalList(
    String name, {
    List<dynamic>? items,
  }) async {
    try {
      // Create UnifiedShoppingList object
      final newList = UnifiedShoppingList(
        name: name,
        ownerId: getCurrentUserId().orEmpty(),
        // Stamp empty, never a placeholder: this string is persisted, and
        // every display site already guards `isNotEmpty` (BUT-1697).
        ownerDisplayName: getCurrentUserDisplayName().orEmpty(),
        items: (items ?? [])
            .map(
              (item) => item is UnifiedShoppingItem
                  ? item
                  : UnifiedShoppingItem(
                      name: item.toString(),
                      amount: 1,
                    ),
            )
            .toList(),
        type: ListType.personal,
      );

      // Save to repository
      final savedList = await repository.create(newList);

      _addUnlessPresent(savedList);
      await openListIfNoneOpen(savedList.id);
      notifyListeners();

      return savedList.id;
    } catch (e) {
      // BUT-1784: swallowed without a trace, this was the one create path in
      // the module that left nothing behind — a permission denial, an offline
      // refusal and a malformed name all came back as an identical `null`, and
      // the dialog reported success over every one of them.
      AppLogger.error('Failed to create personal list', e);
      return null;
    }
  }

  /// The live stream can deliver a new list before its create has returned, and
  /// a second row for it stood in the list picker (BUT-2643).
  void _addUnlessPresent(UnifiedShoppingList list) {
    if (!lists.any((l) => l.id == list.id)) lists.add(list);
  }

  /// With no list open the shopping tab shows its empty state and offers no way
  /// to the lists that exist, so a list arriving then is opened (BUT-2687). A
  /// list already open is left alone.
  Future<void> openListIfNoneOpen(String listId) async {
    if (getActiveListId() != null) return;
    setActiveListId(listId);
    try {
      await saveActiveListId();
    } catch (e) {
      // The list itself is stored; an unsaved choice only costs the next start.
      AppLogger.warning('Could not save the open list: $e');
    }
  }

  /// Creates a collaborative list with only the owner seated. Nobody is put on
  /// a list by someone else (BUT-2089): the rules refuse a create that seats a
  /// second key, so friends are invited afterwards and join by accepting.
  Future<String?> createCollaborativeList({
    required String name,
    String? description,
    List<UnifiedShoppingItem>? items,
    List<String>? categoryIds,
    bool allowGuestEditing = true,
    bool autoRemoveCompleted = false,
  }) async {
    try {
      final currentUserId = getCurrentUserId();
      // Deliberately NOT part of the authentication guard: the display name is
      // resolved from the user PROFILE, which may not have loaded yet, and
      // refusing to create the list over a missing label would be a worse
      // failure than an unnamed owner (BUT-1697).
      final currentUserDisplayName = getCurrentUserDisplayName();

      if (currentUserId == null) {
        AppLogger.error(
          'Cannot create collaborative list: User not authenticated',
        );
        return null;
      }

      final newList = UnifiedShoppingList(
        name: name,
        ownerId: currentUserId,
        ownerDisplayName: currentUserDisplayName.orEmpty(),
        description: description,
        items: items ?? [],
        type: ListType.collaborative,
        memberPermissions: {currentUserId: SharedListPermission.admin},
        allowGuestEditing: allowGuestEditing,
        autoRemoveCompleted: autoRemoveCompleted,
        lastActivityByUserId: currentUserId,
        lastActivityByDisplayName: currentUserDisplayName.orEmpty(),
      );

      // Save to Firebase repository
      final savedList = await repository.create(newList);

      _addUnlessPresent(savedList);
      await openListIfNoneOpen(savedList.id);
      notifyListeners();

      AppLogger.success('Created collaborative list: ${savedList.name}');
      return savedList.id;
    } catch (e) {
      AppLogger.error('Failed to create collaborative list: $e');
      return null;
    }
  }

  Future<bool> updateList(UnifiedShoppingList list) async {
    try {
      final previous = lists.where((l) => l.id == list.id).firstOrNull;
      if (!list.rowsLoaded || previous?.rowsLoaded == false) return false;

      // Update in Firebase
      await repository.update(list);
      if (list.type != ListType.collaborative) {
        await _persistPersonalItems(previous, list);
      }

      // Update local state
      final listIndex = lists.indexWhere((l) => l.id == list.id);
      if (listIndex >= 0) {
        lists[listIndex] = list;
        notifyListeners();
      }

      AppLogger.success('Updated list: ${list.name}');
      return true;
    } catch (e) {
      AppLogger.error('Failed to update list', e);
      return false;
    }
  }

  /// A personal list's items live in its `items` subcollection, which is what
  /// the next launch reads; `update` writes only the parent document
  /// (BUT-1723). The change is taken against the copy in memory, never the
  /// stored rows, so a stale caller cannot delete a row it never saw, and a
  /// row passed through unchanged costs no write.
  Future<void> _persistPersonalItems(
    UnifiedShoppingList? previous,
    UnifiedShoppingList list,
  ) async {
    final before = <String, UnifiedShoppingItem>{
      for (final item in previous?.items ?? const <UnifiedShoppingItem>[])
        item.id: item,
    };
    final changed = list.items
        .where((item) => !identical(before[item.id], item))
        .toList();
    final keptIds = {for (final item in list.items) item.id};
    final removedIds = before.keys
        .where((id) => !keptIds.contains(id))
        .toList();

    if (changed.isNotEmpty) {
      await repository.addItemsBatch(list.id, changed);
    }
    if (removedIds.isNotEmpty) {
      await repository.removeItemsBatch(list.id, removedIds);
    }
  }

  /// BUT-2140: the week menu's merge into the personal list [listId]. The
  /// local copy is replaced with the repository's result, which is built on
  /// the server's rows, so rows another device added show up here. Rethrows,
  /// so the caller can tell a failed merge from one that wrote nothing.
  Future<PersonalMergeResult> applyPersonalMerge(
    String listId,
    PersonalMergeRequest request,
  ) async {
    final base = lists.firstWhere((l) => l.id == listId);
    final result = await repository.applyPersonalMerge(base, request);
    _replaceLocal(result.list);
    return result;
  }

  /// BUT-2140: Ångra for [applyPersonalMerge]. Rethrows, as it does.
  Future<void> undoPersonalMerge(
    String listId,
    List<String> addedIds,
    List<UnifiedShoppingItem> restore,
  ) async {
    final base = lists.firstWhere((l) => l.id == listId);
    final undone = await repository.undoPersonalMerge(
      base,
      addedIds: addedIds,
      restore: restore,
    );
    _replaceLocal(undone);
  }

  /// Re-finds the list after the await: the collaborative snapshot handler
  /// rebuilds the same `lists` instance during the round-trip.
  void _replaceLocal(UnifiedShoppingList list) {
    final index = lists.indexWhere((l) => l.id == list.id);
    if (index >= 0) {
      lists[index] = list;
      notifyListeners();
    }
  }

  /// BUT-1726: persist a membership change on a collaborative list.
  ///
  /// [base] is the copy the change was computed from — see
  /// [ShoppingRepository.updateCollaborativeListMembership]. Rethrows rather
  /// than swallowing: the caller has to be able to tell "removed" from "the
  /// list moved under you", and local state must NOT be updated when the write
  /// was refused. That mismatch is the whole defect this replaced — the member
  /// disappeared from the screen while the server still had them.
  Future<UnifiedShoppingList> updateListMembership(
    UnifiedShoppingList updated,
    UnifiedShoppingList base,
  ) async {
    final saved = await repository.updateCollaborativeListMembership(
      updated,
      base,
      intent: MembershipWriteIntent.ordinary,
    );

    final listIndex = lists.indexWhere((l) => l.id == saved.id);
    if (listIndex >= 0) {
      lists[listIndex] = saved;
      notifyListeners();
    }

    AppLogger.success('Updated membership on list: ${saved.name}');
    return saved;
  }

  /// BUT-1718: the signed-in user removes their own key from [base]'s members.
  ///
  /// Local state is handled the way [deleteList] does it, not the way
  /// [updateListMembership] does: after a departure the list is GONE from this
  /// user's view — the collaborative stream filters on
  /// `memberPermissions.<uid>` — so leaving the stale copy in [lists] would
  /// keep a list on screen that the server has already stopped serving, and
  /// whose next snapshot is a permission denial.
  Future<void> leaveList(
    UnifiedShoppingList updated,
    UnifiedShoppingList base,
  ) async {
    await repository.updateCollaborativeListMembership(
      updated,
      base,
      intent: MembershipWriteIntent.selfRemoval,
    );

    // Re-find after the await: the collaborative snapshot handler rebuilds the
    // same `lists` instance during the round-trip, so an index captured before
    // it can point at a different list by now.
    final leftIndex = lists.indexWhere((l) => l.id == base.id);
    if (leftIndex >= 0) {
      lists.removeAt(leftIndex);
    }

    await openAnotherListIfOpen(base.id);

    notifyListeners();
    AppLogger.success('Left shared list: ${base.name}');
  }

  Future<bool> deleteList(String listId) async {
    try {
      // Find the list to delete
      final listIndex = lists.indexWhere((list) => list.id == listId);
      if (listIndex == -1) {
        return false;
      }

      // Delete from Firebase
      await repository.delete(listId);

      // Re-find after the await: the collaborative snapshot handler rebuilds the
      // same `lists` instance during the round-trip, so the index captured
      // above can point at a different list by now. A stale `removeAt` would drop a list
      // that still exists and leave the deleted one on screen — or throw
      // RangeError if the collaborative set shrank.
      final deletedIndex = lists.indexWhere((list) => list.id == listId);
      if (deletedIndex >= 0) {
        lists.removeAt(deletedIndex);
      }

      await openAnotherListIfOpen(listId);

      // Notify UI to update
      notifyListeners();

      return true;
    } catch (e) {
      return false;
    }
  }

  /// BUT-2643: when [goneListId] was the open list, opens the first list left,
  /// the choice a cold start makes. With no list open the shopping tab shows
  /// its empty state and offers no way to the lists that remain.
  Future<void> openAnotherListIfOpen(String goneListId) async {
    if (getActiveListId() != goneListId) return;
    final next = lists.where((l) => l.id != goneListId).firstOrNull;
    if (next != null && !next.rowsLoaded) {
      final ready = await ensureRows?.call(next.id);
      if (getActiveListId() != goneListId) return;
      if (ready != true) {
        setActiveListId(null);
        return;
      }
    }
    setActiveListId(next?.id);
    if (next == null) return;
    try {
      await saveActiveListId();
    } catch (e) {
      // The list is already gone; an unsaved choice only costs the next start.
      AppLogger.warning('Could not save the open list: $e');
    }
  }

  /// Rename a shopping list with real Firebase integration
  Future<bool> renameList(String listId, String newName) async {
    try {
      // Find the list to rename
      final listIndex = lists.indexWhere((list) => list.id == listId);
      if (listIndex == -1) {
        return false;
      }

      if (!lists[listIndex].rowsLoaded &&
          await ensureRows?.call(listId) != true) {
        return false;
      }
      final oldList = lists.firstWhere((list) => list.id == listId);

      // Update in Firebase
      await repository.update(oldList.copyWith(name: newName));

      // Re-find after the await: the collaborative snapshot handler rebuilds the
      // same `lists` instance during the round-trip, so the index captured
      // above can point at a different list by now. Writing `oldList` into a
      // drifted slot would overwrite another list with a copy of this one.
      final renamedIndex = lists.indexWhere((list) => list.id == listId);
      if (renamedIndex >= 0) {
        lists[renamedIndex] = lists[renamedIndex].copyWith(name: newName);
      }
      notifyListeners();

      return true;
    } catch (e) {
      return false;
    }
  }

  int _selection = 0;
  Future<bool> setActiveList(String listId) async {
    final selection = ++_selection;
    try {
      // Find the list to set as active
      final listExists = lists.any((list) => list.id == listId);
      if (listExists) {
        final list = lists.firstWhere((list) => list.id == listId);
        if (!list.rowsLoaded && await ensureRows?.call(listId) != true) {
          return false;
        }
        if (selection != _selection) return false;
        setActiveListId(listId);

        // Persist the active list ID to cache
        await saveActiveListId();

        notifyListeners();
        return true;
      }
      return false;
    } catch (e) {
      return false;
    }
  }

  String exportListAsText(String listId) {
    final matches = lists.where((l) => l.id == listId);
    if (matches.isEmpty) return '';
    final list = matches.first;
    if (!list.rowsLoaded) return '';

    final buffer = StringBuffer();
    buffer.writeln('Inköpslista: ${list.name}');
    buffer.writeln('');

    // Group items by category
    final categorized = <String, List<UnifiedShoppingItem>>{};
    for (final item in list.items) {
      final category = item.category.isEmpty
          ? ShoppingCategory.other
          : item.category;
      categorized.putIfAbsent(category, () => []).add(item);
    }

    // Sort categories alphabetically for stable output
    final sortedCategories = categorized.keys.toList()..sort();

    for (final category in sortedCategories) {
      buffer.writeln(category);
      for (final item in categorized[category]!) {
        final check = item.bought ? '☑' : '☐';
        buffer.writeln('$check ${item.displayText}');
      }
      buffer.writeln('');
    }

    return buffer.toString().trimRight();
  }
}
