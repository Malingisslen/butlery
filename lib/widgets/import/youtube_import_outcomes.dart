// lib/widgets/import/youtube_import_outcomes.dart
//
// What the import page shows when a YouTube link gave no recipe: how to take a
// screenshot when the recipe is only in the video, or why the video could not
// be read. Approved sketch: BUT-2609, Malin 2026-12-22.
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/router/photo_part_route.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/import/youtube_logo_link.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/widgets/common/buttons/hero_button.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/state/empty_states.dart';

/// The recipe is not in the text under the video: three steps to a screenshot.
class YouTubeScreenshotHelp extends StatefulWidget {
  const YouTubeScreenshotHelp({
    required this.videoUrl,
    required this.onPickScreenshot,
    super.key,
  });

  final String videoUrl;
  final VoidCallback onPickScreenshot;

  @override
  State<YouTubeScreenshotHelp> createState() => _YouTubeScreenshotHelpState();
}

class _YouTubeScreenshotHelpState extends State<YouTubeScreenshotHelp> {
  @override
  void initState() {
    super.initState();
    AwaitedScreenshot.expect(widget.videoUrl);
  }

  @override
  void dispose() {
    AwaitedScreenshot.end(widget.videoUrl);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    final body = AppTextStyles.bodyMedium.copyWith(color: cs.onSurface);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppDimensions.space16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Semantics(
                  header: true,
                  liveRegion: true,
                  child: Text(
                    l10n.youtubeNoRecipeTitle,
                    style: AppTextStyles.displaySmall.copyWith(
                      color: cs.onSurface,
                    ),
                  ),
                ),
                const SizedBox(height: AppDimensions.space8),
                Text(l10n.youtubeNoRecipeBody, style: body),
                const SizedBox(height: AppDimensions.space16),
                for (final (icon, text) in [
                  (ButleryIcons.pause, l10n.youtubeNoRecipeStepPause),
                  (ButleryIcons.smartphone, l10n.youtubeNoRecipeStepShot),
                  (ButleryIcons.share2, l10n.youtubeNoRecipeStepShare),
                ])
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: AppDimensions.space12,
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ButleryIcon(
                          icon,
                          size: AppDimensions.iconSizeM,
                          color: cs.tertiary,
                        ),
                        const SizedBox(width: AppDimensions.space12),
                        Expanded(child: Text(text, style: body)),
                      ],
                    ),
                  ),
                const SizedBox(height: AppDimensions.space16),
                _SourceKeptBand(text: l10n.youtubeNoRecipeSourceKept),
                const SizedBox(height: AppDimensions.space16),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: YouTubeLogoLink(videoUrl: widget.videoUrl),
                ),
              ],
            ),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: cs.outlineVariant)),
          ),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppDimensions.space16,
                vertical: AppDimensions.space12,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  HeroButton(
                    key: const ValueKey('youtube-pick-screenshot'),
                    label: l10n.youtubeNoRecipePickShot,
                    expand: true,
                    onPressed: widget.onPickScreenshot,
                  ),
                  const SizedBox(height: AppDimensions.space8),
                  ActionButtons.outlinedButton(
                    context,
                    label: l10n.youtubeOpenApp,
                    isExpanded: true,
                    onPressed: () =>
                        YouTubeLogoLink.open(context, widget.videoUrl),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _SourceKeptBand extends StatelessWidget {
  const _SourceKeptBand({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      constraints: const BoxConstraints(
        minHeight: AppDimensions.minTouchTarget,
      ),
      padding: const EdgeInsets.symmetric(
        horizontal: AppDimensions.space12,
        vertical: AppDimensions.space8,
      ),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(AppDimensions.radiusControl),
      ),
      child: Row(
        children: [
          ButleryIcon(
            ButleryIcons.link,
            size: AppDimensions.iconSizeM,
            color: cs.onSurface,
          ),
          const SizedBox(width: AppDimensions.space12),
          Expanded(
            child: Text(
              text,
              style: AppTextStyles.labelMedium.copyWith(color: cs.onSurface),
            ),
          ),
        ],
      ),
    );
  }
}

/// The video is gone or private, or YouTube cannot be read right now.
class YouTubeImportError extends StatelessWidget {
  const YouTubeImportError.videoMissing({required this.onAction, super.key})
    : onPickScreenshot = null,
      _missing = true;

  const YouTubeImportError.unavailable({
    required this.onAction,
    required VoidCallback this.onPickScreenshot,
    super.key,
  }) : _missing = false;

  final bool _missing;
  final VoidCallback? onPickScreenshot;

  /// Closes the page for a missing video, tries again when it could not be fetched.
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Semantics(
      liveRegion: true,
      child: EmptyStates.buildEmptyState(
        context,
        variant: null,
        useIllustration: false,
        icon: _missing ? ButleryIcons.video : ButleryIcons.wifiOff,
        iconColor: Theme.of(context).colorScheme.error,
        title: _missing
            ? l10n.youtubeVideoMissingTitle
            : l10n.youtubeUnavailableTitle,
        subtitle: _missing
            ? l10n.youtubeVideoMissingBody
            : l10n.youtubeUnavailableBody,
        actionLabel: _missing ? l10n.commonClose : l10n.commonRetry,
        onAction: onAction,
        secondaryActionLabel: _missing ? null : l10n.youtubeNoRecipePickShot,
        onSecondaryAction: onPickScreenshot,
      ),
    );
  }
}
