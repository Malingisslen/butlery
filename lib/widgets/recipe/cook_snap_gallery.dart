/// Horizontal gallery of cooking photos posted on a recipe.
library;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/widgets/common/buttons/animated_pressable.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/list/butlery_item_row.dart';
import 'package:butlery/widgets/common/indicators/plate_line.dart';
import 'package:butlery/core/utils/firebase_url_utils.dart';
import 'package:butlery/core/utils/contextual_time_formatter.dart';
import 'package:butlery/models/cook_snap.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/state_widget.dart';
import 'package:butlery/widgets/recipe/cook_snap_photo_carousel.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';

/// Displays cook snaps in a horizontal scrollable gallery.
///
/// Shows loading/empty/error states via StateWidget.
/// Square thumbnails with author name and relative time below.
class CookSnapGallery extends StatelessWidget {
  const CookSnapGallery({
    super.key,
    required this.snaps,
    required this.isLoading,
    required this.isUploading,
    required this.onAdd,
    required this.onDelete,
    required this.onReport,
    required this.currentUserId,
    this.error,
    this.onRetry,
    this.showTitle = true,
  });

  final List<CookSnap> snaps;
  final bool isLoading;
  final bool isUploading;
  final VoidCallback onAdd;
  final void Function(String snapId) onDelete;
  final void Function(CookSnap snap) onReport;
  final String? currentUserId;
  final String? error;
  final VoidCallback? onRetry;

  /// False when a fold row above already names the section.
  final bool showTitle;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    // Thumbnail, a gap and two label lines (author, time); the labels grow
    // with the text size, so the row's height has to as well.
    final labelStyle = AppTextStyles.labelSmall;
    final labelLine =
        (MediaQuery.textScalerOf(context).scale(labelStyle.fontSize!) *
                labelStyle.height!)
            .ceilToDouble();
    final galleryHeight =
        _SnapThumbnail.imageSize + AppDimensions.space4 + labelLine * 2;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Section header
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppDimensions.space24,
            vertical: AppDimensions.space8,
          ),
          child: Row(
            children: [
              Expanded(
                child: showTitle
                    ? Text(
                        snaps.isEmpty
                            ? context.l10n.cookSnapSectionTitle
                            : context.l10n.cookSnapSectionTitleCount(
                                snaps.length,
                              ),
                        style: AppTextStyles.labelLarge.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      )
                    : const SizedBox.shrink(),
              ),
              if (isUploading)
                SizedBox(
                  width: AppDimensions.minTouchTarget,
                  child: PlateLine(
                    semanticLabel: context.l10n.uploadingCookSnap,
                  ),
                )
              else
                AppIconButton(
                  icon: ButleryIcons.camera,
                  semanticLabel: context.l10n.cookSnapAddTooltip,
                  onPressed: onAdd,
                  iconSize: AppDimensions.iconSizeM,
                ),
            ],
          ),
        ),

        // Content
        if (isLoading && snaps.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(
              vertical: AppDimensions.space16,
              horizontal: AppDimensions.space24,
            ),
            child: PlateLine(semanticLabel: context.l10n.loadingCookSnaps),
          )
        else if (error != null)
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppDimensions.space24,
            ),
            child: StateWidget.error(message: error!, onAction: onRetry),
          )
        else if (snaps.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppDimensions.space24,
              vertical: AppDimensions.space8,
            ),
            child: StateWidget.empty(
              icon: ButleryIcons.camera,
              title: context.l10n.cookSnapEmptyTitle,
              subtitle: context.l10n.cookSnapEmptySubtitle,
            ),
          )
        else
          SizedBox(
            height: galleryHeight,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(
                horizontal: AppDimensions.space24,
              ),
              itemCount: snaps.length,
              separatorBuilder: (_, __) =>
                  const SizedBox(width: AppDimensions.space8),
              itemBuilder: (context, index) => _SnapThumbnail(
                snap: snaps[index],
                isOwn: snaps[index].userId == currentUserId,
                onDelete: () => onDelete(snaps[index].id),
                onReport: () => onReport(snaps[index]),
              ),
            ),
          ),
      ],
    );
  }
}

class _SnapThumbnail extends StatelessWidget {
  const _SnapThumbnail({
    required this.snap,
    required this.isOwn,
    required this.onDelete,
    required this.onReport,
  });

  final CookSnap snap;
  final bool isOwn;
  final VoidCallback onDelete;
  final VoidCallback onReport;

  static const double imageSize = 100;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final imageUrl = snap.thumbnailUrl ?? snap.photoUrl;

    final actorName = isOwn ? context.l10n.cookSnapMe : snap.userDisplayName;
    return Semantics(
      label: context.l10n.a11yCookSnapOptions,
      button: true,
      child: AnimatedPressable(
        enableHapticFeedback: false,
        child: GestureDetector(
          // Tap opens the album full-screen; long-press keeps the
          // delete/report options sheet (BUT-949).
          onTap: () => CookSnapPhotoCarousel.openFullScreen(
            context,
            snap.photoUrls,
          ),
          onLongPress: () => _showOptions(context),
          child: SizedBox(
            width: imageSize,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: imageSize,
                  height: imageSize,
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: CachedNetworkImage(
                          imageUrl: imageUrl,
                          cacheKey: FirebaseUrlUtils.stableCacheKey(imageUrl),
                          fit: BoxFit.cover,
                          placeholder: (_, __) => ColoredBox(
                            color: colorScheme.surfaceContainerHighest,
                          ),
                          errorWidget: (_, __, ___) => ColoredBox(
                            color: colorScheme.surfaceContainerHighest,
                            child: ButleryIcon(
                              ButleryIcons.imageOff,
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                      if (snap.hasMultiplePhotos)
                        Positioned(
                          top: AppDimensions.space4,
                          right: AppDimensions.space4,
                          child: _PhotoCountBadge(count: snap.photoUrls.length),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: AppDimensions.space4),
                Text(
                  actorName,
                  style: AppTextStyles.labelSmall.copyWith(
                    color: colorScheme.onSurface,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  ContextualTimeFormatter.compact(snap.createdAt),
                  style: AppTextStyles.labelSmall.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showOptions(BuildContext context) {
    showButlerySheet<void>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ButlerySheetCard(
              rows: [
                if (isOwn)
                  ButleryItemRow(
                    leadingIcon: ButleryIcons.trash2,
                    danger: true,
                    title: context.l10n.cookSnapDelete,
                    onTap: () {
                      Navigator.pop(context);
                      onDelete();
                    },
                  )
                else
                  ButleryItemRow(
                    leadingIcon: ButleryIcons.flag,
                    title: context.l10n.cookSnapReport,
                    onTap: () {
                      Navigator.pop(context);
                      onReport();
                    },
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// BUT-949: small overlay badge marking a multi-photo album thumbnail, drawn
/// as a translucent paper tile (overlay.paperCard) with ink text (B83-3).
class _PhotoCountBadge extends StatelessWidget {
  const _PhotoCountBadge({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final ink = Theme.of(context).colorScheme.primary;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppDimensions.space4,
        vertical: AppDimensions.space4,
      ),
      color: context.modeColors.overlayPaperCard,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ButleryIcon(
            ButleryIcons.image,
            size: AppDimensions.iconSizeXs,
            color: ink,
          ),
          const SizedBox(width: AppDimensions.space4),
          Text(
            '$count',
            style: AppTextStyles.labelSmall.copyWith(
              color: ink,
            ),
          ),
        ],
      ),
    );
  }
}
