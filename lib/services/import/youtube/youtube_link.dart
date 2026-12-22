/// The one answer to "is this a YouTube link, and to which video?".
///
/// The server's `isYoutubeSource` (functions/src/llm/llm-sample-capture.ts)
/// knows the same hosts: a link accepted here but not there would leave a
/// stored AI sample of the video's text.
abstract final class YouTubeLink {
  static const _hosts = ['youtube.com', 'youtube-nocookie.com', 'youtu.be'];
  static const _idFolders = {'shorts', 'embed', 'live', 'v', 'e'};
  static final _id = RegExp(r'^[A-Za-z0-9_-]{11}$');

  /// Whether [input] is one link to any page on YouTube, a channel included.
  /// Text that merely holds such a link is not.
  static bool isYouTube(String input) => _uriOf(input) != null;

  /// The id of the video [input] links to, or null.
  static String? videoIdOf(String input) {
    final uri = _uriOf(input);
    if (uri == null) return null;
    final path = [
      for (final s in uri.pathSegments)
        if (s.isNotEmpty) s,
    ];
    final String? id;
    if (path.isEmpty) {
      id = null;
    } else if (_hostOf(uri) == 'youtu.be') {
      id = path.first;
    } else if (path.first.toLowerCase() == 'watch') {
      id = _queryId(uri);
    } else {
      id = path.length > 1 && _idFolders.contains(path.first.toLowerCase())
          ? path[1]
          : null;
    }
    return id != null && _id.hasMatch(id) ? id : null;
  }

  /// The address kept as the recipe's source, whatever form was shared.
  static String watchUrl(String videoId) =>
      'https://www.youtube.com/watch?v=$videoId';

  static Uri? _uriOf(String input) {
    final text = input.trim();
    if (text.isEmpty || text.contains(RegExp(r'\s'))) return null;
    final uri = Uri.tryParse(text.contains('://') ? text : 'https://$text');
    if (uri == null || (uri.scheme != 'https' && uri.scheme != 'http')) {
      return null;
    }
    final host = _hostOf(uri);
    return _hosts.any((h) => host == h || host.endsWith('.$h')) ? uri : null;
  }

  static String _hostOf(Uri uri) {
    final host = uri.host.toLowerCase().replaceFirst(RegExp(r'\.$'), '');
    return host == 'www.youtu.be' ? 'youtu.be' : host;
  }

  static String? _queryId(Uri uri) {
    try {
      return uri.queryParameters['v'];
    } on FormatException {
      return null;
    } on ArgumentError {
      return null;
    }
  }
}
