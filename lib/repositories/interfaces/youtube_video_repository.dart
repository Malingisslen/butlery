/// What the server answered when asked for a video's text.
enum YouTubeVideoStatus {
  ok,

  /// The video does not exist, or is private.
  notFound,

  /// The day's fetches are used up, for everyone.
  quota,

  /// YouTube or the server cannot answer, or the fetch is switched off.
  unavailable,

  /// The call never got an answer; the phone may be offline.
  noAnswer,

  /// This user has asked too often.
  rateLimited,

  /// The guest has used its imports.
  guestLimit,
}

/// The title and description of one video. They are read into a recipe and
/// then let go: YouTube's terms do not allow them to be kept, so neither may
/// be stored or logged.
class YouTubeVideoText {
  const YouTubeVideoText({
    required this.status,
    this.title = '',
    this.description = '',
  });

  final YouTubeVideoStatus status;
  final String title;
  final String description;
}

abstract interface class YouTubeVideoRepository {
  /// The text of the video [videoId]. Never throws for an answer the server
  /// gave; [YouTubeVideoText.status] says what happened.
  ///
  /// [guestImportId] is required from a guest, and has to be the id the rest
  /// of the same import uses, since the fetch takes one of the guest's
  /// imports.
  Future<YouTubeVideoText> fetchVideoText(
    String videoId, {
    String? guestImportId,
  });
}
