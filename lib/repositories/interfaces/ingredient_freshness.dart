/// How new the ingredient registry this app reads is, for the taggings that
/// are built on it (BUT-2710). Apart from `IngredientRepository`, since only
/// the shared registry has it.
abstract interface class IngredientFreshness {
  /// The newest server time among the ingredients in memory, loading them
  /// first. Null when they did not come from the server, so a tagging made
  /// from them never counts as newer than another.
  Future<DateTime?> readAt();

  /// Reads the changes from the server now. When it answers, every change up
  /// to [time] is in memory and [readAt] is at least [time], also when the
  /// ingredient that changed is gone since.
  Future<bool> refreshTo(DateTime time);

  /// Called when the ingredients in memory have changed.
  void addCacheInvalidationListener(void Function() listener);

  void removeCacheInvalidationListener(void Function() listener);
}
