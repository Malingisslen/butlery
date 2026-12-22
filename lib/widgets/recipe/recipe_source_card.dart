// lib/widgets/recipe/recipe_source_card.dart
//
// Where a web-imported recipe came from, who wrote it, and the way back to
// the page.
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/borrowed_image.dart';
import 'package:butlery/core/utils/external_link.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/services/import/youtube/youtube_link.dart';
import 'package:butlery/widgets/import/youtube_logo_link.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/widgets/common/cards/styled_card.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';

class RecipeSourceCard extends StatelessWidget {
  const RecipeSourceCard({
    super.key,
    required this.sourceUrl,
    this.sourceAuthor,
  });

  /// Must pass `isSafeExternalUrl`; the caller draws plain text otherwise.
  final String sourceUrl;
  final String? sourceAuthor;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final site = sourceSiteName(sourceUrl) ?? sourceUrl;
    final author = sourceAuthor?.trim();
    final hasAuthor = author != null && author.isNotEmpty;
    if (YouTubeLink.isYouTube(sourceUrl)) return _fromYouTube(context, cs);

    return StyledCard(
      padding: const EdgeInsets.fromLTRB(
        AppDimensions.space16,
        AppDimensions.space12,
        AppDimensions.space16,
        AppDimensions.space16,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // One node for the credit, so a screen reader hears site and author
          // as a sentence instead of two fragments and a decorative icon.
          Semantics(
            label: hasAuthor
                ? context.l10n.a11yRecipeSourceCardWithAuthor(site, author)
                : context.l10n.a11yRecipeSourceCard(site),
            excludeSemantics: true,
            child: Row(
              children: [
                ButleryIcon(
                  // BUT-1041: a video import keeps its video mark.
                  sourceIcon(sourceUrl) == ButleryIcons.video
                      ? ButleryIcons.video
                      : ButleryIcons.globe,
                  size: AppDimensions.iconSizeM,
                  color: cs.onSurfaceVariant,
                ),
                const SizedBox(width: AppDimensions.space12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        context.l10n.recipeSourceCardTitle(site),
                        style: AppTextStyles.cardTitle.copyWith(
                          color: cs.onSurface,
                        ),
                      ),
                      if (hasAuthor)
                        Text(
                          context.l10n.recipeSourceAuthor(author),
                          style: AppTextStyles.captionText.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppDimensions.space12),
          ActionButtons.actionButton(
            context,
            key: const ValueKey('recipe-source-open-original'),
            label: context.l10n.recipeSourceOpenOriginal,
            icon: ButleryIcons.externalLink,
            style: ActionButtonStyle.secondary,
            isExpanded: true,
            onPressed: () => launchSourceUrl(
              context,
              sourceUrl,
              inAppBrowser: true,
            ),
          ),
        ],
      ),
    );
  }

  Widget _fromYouTube(BuildContext context, ColorScheme cs) => StyledCard(
    padding: const EdgeInsets.fromLTRB(
      AppDimensions.space16,
      AppDimensions.space12,
      AppDimensions.space16,
      AppDimensions.space16,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            YouTubeLogoLink(videoUrl: sourceUrl),
            Text(
              context.l10n.recipeSourceFromYoutube,
              style: AppTextStyles.cardTitle.copyWith(color: cs.onSurface),
            ),
          ],
        ),
        const SizedBox(height: AppDimensions.space12),
        ActionButtons.actionButton(
          context,
          key: const ValueKey('recipe-source-open-original'),
          label: context.l10n.recipeSourceOpenVideo,
          icon: ButleryIcons.externalLink,
          style: ActionButtonStyle.secondary,
          isExpanded: true,
          onPressed: () => YouTubeLogoLink.open(context, sourceUrl),
        ),
      ],
    ),
  );

  /// BUT-1041: platform-aware icon for the recipe source link. Sniffs the
  /// host (no schema/enum migration needed) so YouTube/TikTok video imports
  /// read as media and generic web imports read as an external link.
  static IconData sourceIcon(String url) {
    final host = (Uri.tryParse(url)?.host.toLowerCase()).orEmpty();
    if (host.contains('youtube.') || host.contains('youtu.be')) {
      return ButleryIcons.video;
    }
    if (host.contains('tiktok.')) {
      return ButleryIcons.video;
    }
    return ButleryIcons.externalLink;
  }

  /// Launches an external URL, telling the user when it does not open.
  ///
  /// BUT-1819: routed through `openExternalLink`, which refuses anything that
  /// is not http/https with a host. `buildSourceRow` draws the tap target ONLY
  /// for values that predicate accepts, so a `false` here means the OS refused
  /// a link the user could see and reasonably expect to work. This used to
  /// fail silently, which made that case a dead tap with no explanation — the
  /// same shape of lie the render guard was built to remove. Mirrors
  /// `RecipeDetailActions.handleSourceUrlClick`, which had the message already.
  static Future<void> launchSourceUrl(
    BuildContext context,
    String url, {
    bool inAppBrowser = false,
  }) async {
    try {
      if (await openExternalLink(Uri.parse(url), inAppBrowser: inAppBrowser)) {
        return;
      }
      if (!context.mounted) return;
      SnackBarUtils.showFailure(
        context,
        what: context.l10n.errorCouldNotOpenLink,
      );
    } catch (_) {
      if (!context.mounted) return;
      SnackBarUtils.showFailure(context, what: context.l10n.errorInvalidLink);
    }
  }
}
