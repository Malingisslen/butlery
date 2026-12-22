/// Reads a recipe from the text under an Instagram post, which comes from the
/// post's public page ([InstagramPostPage]).
library;

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/l10n/app_locale.dart';
import 'package:butlery/models/recipe/source_artefact.dart';
import 'package:butlery/services/import/pipelines/captioned_post.dart';
import 'package:butlery/services/import/pipelines/instagram_post_page.dart';
import 'package:butlery/services/import/pipelines/post_caption_pipeline.dart';

class InstagramPipeline extends PostCaptionPipeline {
  /// [fetchPage] gives the post's page as a browser shows it, or null.
  /// [enabled] off, no page is fetched and the user is asked for a screenshot.
  ///
  /// Links in the text are not followed: the privacy policy says that only of
  /// YouTube and TikTok.
  InstagramPipeline({
    required super.llmService,
    required Future<String?> Function(String url) fetchPage,
    super.rules,
    bool Function() enabled = _always,
  }) : _fetchPage = fetchPage,
       _enabled = enabled;

  final Future<String?> Function(String url) _fetchPage;
  final bool Function() _enabled;

  static bool _always() => true;

  @override
  String get strategyName => 'instagram';

  @override
  String get platformName => 'Instagram';

  @override
  SourceArtefactType get artefactType => SourceArtefactType.instagramCaption;

  @override
  String get addressKey => 'postUrl';

  @override
  String get description =>
      'Importera recept från Instagram-inlägg genom att extrahera bildtexten';

  @override
  String get inputExample => 'https://www.instagram.com/p/ABC123/';

  @override
  ({String unread, String noRecipe, String notFound, String quota})
  get messages => (
    unread: AppLocale.current.importErrorCouldNotReachPage,
    noRecipe: AppLocale.current.importErrorNoRecipeFound,
    notFound: AppLocale.current.importErrorNoRecipeFound,
    quota: AppLocale.current.importErrorAiQuotaExhausted,
  );

  @override
  Uri? addressOf(String input) => InstagramPostPage.addressOf(input);

  @override
  Future<CaptionedPost?> fetchPost(Uri address) async {
    if (!_enabled()) return null;
    final html = await _fetchPage('$address');
    if (html == null) return null;
    return CaptionedPost(
      caption: InstagramPostPage.captionOf(html).orEmpty(),
      // The code in a "share" link is the sharer's own.
      address: InstagramPostPage.ownAddressOf(html),
    );
  }

  @override
  String? titleOf(String caption) {
    final firstLine = caption.split('\n').first.trim();
    if (firstLine.length > 5 && firstLine.length < 100) return firstLine;
    return null;
  }
}
