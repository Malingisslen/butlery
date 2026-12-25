// lib/models/unified/shopping_display_name_keys.dart

/// Every cached display name a shopping list or its items persist, keyed to the
/// uid field that says whose name it is.
///
/// The GDPR export redacts by this map, so a name field added to the models has
/// to be added here.
const Map<String, String> shoppingDisplayNameKeysByUserIdKey = {
  'ownerDisplayName': 'ownerId',
  'lastActivityByDisplayName': 'lastActivityByUserId',
  'addedByDisplayName': 'addedByUserId',
  'purchasedByDisplayName': 'purchasedByUserId',
  'lastModifiedByDisplayName': 'lastModifiedByUserId',
  'assignedToDisplayName': 'assignedToUserId',
};
