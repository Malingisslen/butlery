/// What the import page shows when a post on Instagram, TikTok or Facebook
/// gave no recipe: the other ways to it (BUT-2484, mockup approved 2026-12-24).
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/router/photo_part_route.dart';
import 'package:butlery/services/import/post_text/social_site.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';
import 'package:butlery/widgets/common/state/empty_states.dart';

class PostWithoutRecipePage extends StatefulWidget {
  const PostWithoutRecipePage({
    required this.url,
    required this.site,
    required this.onPickScreenshot,
    required this.onPasteText,
    required this.onOpenPost,
    required this.onSaveForLater,
    super.key,
  });

  final String url;
  final SocialSite site;
  final VoidCallback onPickScreenshot;
  final VoidCallback onPasteText;
  final VoidCallback onOpenPost;
  final VoidCallback onSaveForLater;

  @override
  State<PostWithoutRecipePage> createState() => _PostWithoutRecipePageState();
}

class _PostWithoutRecipePageState extends State<PostWithoutRecipePage> {
  @override
  void initState() {
    super.initState();
    // A screenshot shared into the app while this shows belongs to the post.
    AwaitedScreenshot.expect(widget.url);
  }

  @override
  void dispose() {
    AwaitedScreenshot.end(widget.url);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return ListView(
      padding: const EdgeInsets.all(AppDimensions.space16),
      children: [
        Semantics(
          liveRegion: true,
          child: EmptyStates.buildEmptyState(
            context,
            variant: null,
            useIllustration: false,
            icon: ButleryIcons.searchOff,
            title: l10n.importPostElsewhereTitle,
            subtitle: l10n.importPostElsewhereBody,
          ),
        ),
        const SizedBox(height: AppDimensions.space16),
        ButleryListSection(
          rows: [
            ButleryListRow(
              key: const ValueKey('post-pick-screenshot'),
              label: l10n.importPostPickScreenshot,
              leading: ButleryIcons.image,
              onTap: widget.onPickScreenshot,
            ),
            ButleryListRow(
              key: const ValueKey('post-paste-text'),
              label: l10n.importPostPasteText,
              leading: ButleryIcons.clipboard,
              onTap: widget.onPasteText,
            ),
            ButleryListRow(
              key: const ValueKey('post-open'),
              label: l10n.importPostOpenIn(widget.site.label),
              leading: ButleryIcons.externalLink,
              onTap: widget.onOpenPost,
            ),
            ButleryListRow(
              key: const ValueKey('post-save-link'),
              label: l10n.importPostSaveLink,
              leading: ButleryIcons.bookmarkOutline,
              onTap: widget.onSaveForLater,
            ),
          ],
        ),
      ],
    );
  }
}
