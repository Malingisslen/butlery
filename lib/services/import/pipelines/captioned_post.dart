/// A post as its public page shows it.
class CaptionedPost {
  const CaptionedPost({
    required this.caption,
    this.address,
    this.authorName,
    this.coverUrl,
  });

  /// Empty when the post has no text.
  final String caption;

  /// The address the page gives itself, when the link was another one.
  final Uri? address;
  final String? authorName;
  final String? coverUrl;
}
