import 'dart:convert';

/// A TikTok video page that holds [itemStruct] under [scope], shaped as
/// `TikTokVideoPage` reads it.
String tikTokPage(
  Object? itemStruct, {
  String scope = 'webapp.reflow.video.detail',
}) {
  final data = jsonEncode({
    '__DEFAULT_SCOPE__': {
      'webapp.app-context': {'language': 'sv'},
      scope: {
        'itemInfo': {'itemStruct': itemStruct},
      },
    },
  });
  return '<html><body><script id="__UNIVERSAL_DATA_FOR_REHYDRATION__" '
      'type="application/json">$data</script></body></html>';
}

Map<String, Object?> tikTokItem({
  Object? desc = 'Mums!',
  String? nickname = 'Testkocken',
  String? cover = 'https://cdn.example/cover.jpg',
}) => {
  'desc': desc,
  'author': {'nickname': nickname},
  'video': {'cover': cover},
};
