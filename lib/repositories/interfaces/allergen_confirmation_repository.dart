/// The "free from" corrections of other people that a user has confirmed:
/// recipe id, then allergen key, then what they said yes to
/// (`CorrectionTrust.fingerprint`).
typedef AllergenConfirmations = Map<String, Map<String, String>>;

/// Owner-only storage of [AllergenConfirmations] (BUT-2607).
abstract interface class AllergenConfirmationRepository {
  /// The signed-in [userId]'s confirmations, live, unsent ones included.
  Stream<AllergenConfirmations> watch(String userId);

  /// Stores [fingerprint] as [userId]'s yes, or takes the yes back when it is
  /// null. Without a connection the write is left queued on the device.
  Future<void> set({
    required String userId,
    required String recipeId,
    required String allergenKey,
    required String? fingerprint,
  });
}
