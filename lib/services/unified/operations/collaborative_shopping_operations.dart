import 'package:butlery/models/unified/unified_shopping_item.dart'; // ShoppingCategory + UnifiedShoppingItem
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/services/unified/operations/collaborative_shopping/list_lifecycle_operations.dart';
import 'package:butlery/services/unified/operations/collaborative_shopping/list_member_operations.dart';
import 'package:butlery/services/unified/operations/collaborative_shopping/list_item_operations.dart';
import 'package:butlery/services/unified/operations/collaborative_shopping/list_activity_operations.dart';

/// Facade for collaborative shopping operations, delegates to focused modules following Single Responsibility Principle.
class CollaborativeShoppingOperations {
  late final ListLifecycleOperations lifecycle;
  late final ListMemberOperations members;
  late final ListItemOperations items;
  late final ListActivityOperations activity;

  CollaborativeShoppingOperations({
    required ListLifecycleOperations lifecycleOps,
    required ListMemberOperations memberOps,
    required ListItemOperations itemOps,
    required ListActivityOperations activityOps,
  }) {
    lifecycle = lifecycleOps;
    members = memberOps;
    items = itemOps;
    activity = activityOps;
  }

  // Lifecycle delegation
  Future<CreatedSharedList> createListAndInvite({
    required String name,
    String? description,
    required List<String> memberIds,
    List<UnifiedShoppingItem>? items,
    List<String>? categoryIds,
    bool allowGuestEditing = true,
    bool autoRemoveCompleted = false,
  }) => lifecycle.createListAndInvite(
    name: name,
    description: description,
    memberIds: memberIds,
    items: items,
    categoryIds: categoryIds,
    allowGuestEditing: allowGuestEditing,
    autoRemoveCompleted: autoRemoveCompleted,
  );

  List<UnifiedShoppingList> getAllLists() => lifecycle.getAllLists();
  UnifiedShoppingList? getListById(String id) => lifecycle.getListById(id);
  List<UnifiedShoppingList> getOwnedLists() => lifecycle.getOwnedLists();
  List<UnifiedShoppingList> getSharedWithMe() => lifecycle.getSharedWithMe();
  Future<ListConversionResult> convertPersonalToCollaborative({
    required String personalListId,
    required List<String> memberIds,
    String? description,
  }) => lifecycle.convertPersonalToCollaborative(
    personalListId: personalListId,
    memberIds: memberIds,
    description: description,
  );
  Future<ListConversionResult> convertCollaborativeToPersonal(
    String collaborativeListId,
  ) => lifecycle.convertCollaborativeToPersonal(collaborativeListId);

  // Member delegation
  Future<bool> removeMember({
    required String listId,
    required String userId,
  }) => members.removeMember(listId: listId, userId: userId);
  Future<bool> updateMemberPermission({
    required String listId,
    required String userId,
    required SharedListPermission permission,
    required UnifiedShoppingList viewedBase,
  }) => members.updateMemberPermission(
    listId: listId,
    userId: userId,
    permission: permission,
    viewedBase: viewedBase,
  );
  Map<String, SharedListPermission> getListMembers(String listId) =>
      members.getListMembers(listId);
  Future<bool> leaveList(String listId) => members.leaveList(listId);
  bool canManageMembers(String listId) => members.canManageMembers(listId);

  // Item delegation
  Future<bool> addItem({
    required String listId,
    required String name,
    required double amount,
    String unit = '',
    String category = ShoppingCategory.other,
    String? note,
    double? estimatedPrice,
    int priority = 3,
  }) => items.addItem(
    listId: listId,
    name: name,
    amount: amount,
    unit: unit,
    category: category,
    note: note,
    estimatedPrice: estimatedPrice,
    priority: priority,
  );
  Future<bool> toggleItemBought({
    required String listId,
    required String itemId,
  }) => items.toggleItemBought(listId: listId, itemId: itemId);
  Future<bool> removeItem({
    required String listId,
    required String itemId,
  }) => items.removeItem(listId: listId, itemId: itemId);
  Future<bool> restoreItems({
    required String listId,
    required List<UnifiedShoppingItem> items,
  }) => this.items.restoreItems(listId: listId, items: items);

  // Activity delegation
  List<Map<String, dynamic>> getRecentActivity(String listId) =>
      activity.getRecentActivity(listId);
  Map<String, dynamic> getListStats(String listId) =>
      activity.getListStats(listId);
  bool canEdit(String listId) => activity.canEdit(listId);
  bool canView(String listId) => activity.canView(listId);
  bool canDelete(String listId) => activity.canDelete(listId);
  SharedListPermission? getUserPermission(String listId) =>
      activity.getUserPermission(listId);
  int getNotificationCount() => activity.getNotificationCount();
  Future<bool> markListAsSeen(String listId) => activity.markListAsSeen(listId);
}
