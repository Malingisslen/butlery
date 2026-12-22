/// Why an import that needed AI to read its text went on without it.
///
/// Carried in the import's metadata under [metadataKey], so the screen can say
/// what stopped the reading instead of that no recipe was found. An AI that
/// read the text and found no recipe is not one of these.
enum AiNotRead {
  /// The user has not consented to AI processing. Nothing was sent.
  consentMissing,

  /// The AI quota is used up.
  quotaUsed,

  /// The AI did not answer, or is switched off.
  unavailable;

  static const metadataKey = 'aiNotRead';

  static AiNotRead? of(Map<String, dynamic>? metadata) {
    final value = metadata?[metadataKey];
    return value is AiNotRead ? value : null;
  }

  Map<String, dynamic> get asMetadata => {metadataKey: this};
}
