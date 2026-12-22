import 'dart:convert';

import 'package:butlery/core/extensions/default_value_extensions.dart';

/// What a TikTok video's public page says about the video.
class TikTokVideo {
  const TikTokVideo({required this.caption, this.authorName, this.coverUrl});

  /// Empty when the video has no text.
  final String caption;
  final String? authorName;
  final String? coverUrl;
}

/// Reads a video's text out of its public page, and says which links lead to
/// such a page.
///
/// The page carries its data as JSON in a script element. TikTok's oEmbed
/// answer has no text since October 2026.
abstract final class TikTokVideoPage {
  static final _link = RegExp(
    r'(?:https?://)?(?:[a-z0-9-]+\.)*tiktok\.com/[^\s<>"]+',
    caseSensitive: false,
  );

  static final _videoPaths = [
    RegExp(r'^/@[^/]*/(?:video|photo)/\d+'),
    RegExp(r'^/v/\d+(?:\.html)?'),
    RegExp(r'^/embed/(?:v\d+/)?\d+'),
    RegExp(r'^/t/[A-Za-z0-9]+/?'),
  ];
  static const _shortHosts = {'vm.tiktok.com', 'vt.tiktok.com'};
  static final _shortPath = RegExp(r'^/[A-Za-z0-9]+/?');

  /// The address to fetch for the video [input] links to, or null when it
  /// links to none. Always TikTok's own host over https, and without the
  /// query, which can say who shared the link.
  static Uri? addressOf(String input) {
    for (final match in _link.allMatches(input)) {
      final raw = match.group(0)!;
      // "nottiktok.com" and "a.example/?u=tiktok.com/..." are not TikTok's.
      if (match.start > 0 && _insideAddress.hasMatch(input[match.start - 1])) {
        continue;
      }
      final uri = Uri.tryParse(raw.contains('://') ? raw : 'https://$raw');
      if (uri == null) continue;
      final host = uri.host.toLowerCase();
      final paths = _shortHosts.contains(host) ? [_shortPath] : _videoPaths;
      for (final video in paths) {
        // The matched part only: a sentence can go on right after the link.
        final path = video.stringMatch(uri.path);
        if (path != null) return Uri(scheme: 'https', host: host, path: path);
      }
    }
    return null;
  }

  static final _insideAddress = RegExp(r'[\w./@=&%?#-]');

  static final _data = RegExp(
    r'<script[^>]*\bid="__UNIVERSAL_DATA_FOR_REHYDRATION__"[^>]*>(.*?)</script>',
    dotAll: true,
  );

  /// The video [html] shows, or null when the page holds none: it is removed,
  /// private, or the page is a check that the reader is a person.
  static TikTokVideo? read(String html) {
    final Object? data;
    try {
      data = json.decode((_data.firstMatch(html)?.group(1)).orEmpty());
    } on FormatException {
      return null;
    }
    final scopes = _map(_map(data)?['__DEFAULT_SCOPE__']);
    if (scopes == null) return null;
    // The scope's name differs between the phone's page and the computer's.
    for (final scope in scopes.values) {
      final video = _map(_map(_map(scope)?['itemInfo'])?['itemStruct']);
      final caption = video?['desc'];
      if (video == null || caption is! String) continue;
      return TikTokVideo(
        caption: caption.replaceAll(_lineSeparator, '\n').trim(),
        authorName: _text(_map(video['author'])?['nickname']),
        coverUrl: _text(_map(video['video'])?['cover']),
      );
    }
    return null;
  }

  static final _lineSeparator = RegExp('[\u2028\u2029]');

  static Map<String, dynamic>? _map(Object? value) =>
      value is Map<String, dynamic> ? value : null;

  static String? _text(Object? value) =>
      value is String && value.isNotEmpty ? value : null;
}
