/// What makes a recipe an invited one (BUT-2660): whose it is, and which of
/// this user's reading copies it was read from.
class RecipeInvitation {
  const RecipeInvitation({
    required this.copyId,
    required this.ownerId,
    required this.ownerDisplayName,
    this.acceptedAt,
  });

  /// The document in the user's own `invited_recipes`.
  final String copyId;

  final String ownerId;

  /// The owner's public name, kept in step by the server.
  final String ownerDisplayName;

  final DateTime? acceptedAt;
}
