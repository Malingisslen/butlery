// lib/widgets/image/components/image_tile_row.dart
//
// Every form that edits a recipe's pictures draws them here, so none keeps
// a carousel or a grid of its own.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/services/upload/upload_models.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/indicators/plate_line.dart';
import 'package:butlery/widgets/common/press_fill.dart';
import 'package:butlery/widgets/image/components/upload_progress_widgets.dart';
import 'package:butlery/widgets/image/image_components.dart';
import 'package:butlery/widgets/image/image_config.dart';
import 'package:butlery/widgets/common/surfaces/butlery_outlined_box.dart';

class ImageTileRow extends StatelessWidget {
  const ImageTileRow({
    required this.imageUrls,
    required this.config,
    required this.isAdding,
    required this.onAdd,
    required this.onRemove,
    required this.onSetPrimary,
    required this.onOpen,
    this.onReorder,
    this.uploadStatuses,
    this.onRetryUpload,
    this.onCancelUpload,
    super.key,
  });

  /// The first picture is the cover.
  final List<String> imageUrls;
  final ImageConfig config;

  /// A picture is being picked or uploaded; the plus tile waits.
  final bool isAdding;
  final VoidCallback onAdd;
  final ValueChanged<int> onRemove;
  final ValueChanged<int> onSetPrimary;
  final ValueChanged<int> onOpen;

  /// Press and hold a tile, drop it on another: `(from, to)`.
  final void Function(int from, int to)? onReorder;
  final Map<String, ImageUploadStatus>? uploadStatuses;
  final ValueChanged<String>? onRetryUpload;
  final ValueChanged<String>? onCancelUpload;

  static const double _small = 80;
  static const double _cover = 176;
  static const double _empty = 96;

  @override
  Widget build(BuildContext context) {
    final canAdd = imageUrls.length < config.maxImages;
    if (imageUrls.isEmpty) {
      return Align(
        alignment: AlignmentDirectional.centerStart,
        child: _AddTile(
          size: _empty,
          isAdding: isAdding,
          onTap: isAdding ? null : onAdd,
        ),
      );
    }
    final reorder = onReorder != null && imageUrls.length > 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _slot(context, 0, width: double.infinity, height: _cover),
        if (imageUrls.length > 1 || canAdd) ...[
          const SizedBox(height: AppDimensions.space8),
          Wrap(
            spacing: AppDimensions.space8,
            runSpacing: AppDimensions.space8,
            children: [
              for (var i = 1; i < imageUrls.length; i++)
                _slot(context, i, width: _small, height: _small),
              if (canAdd)
                _AddTile(
                  size: _small,
                  isAdding: isAdding,
                  onTap: isAdding ? null : onAdd,
                ),
            ],
          ),
        ],
        if (reorder && config.showEditControls) ...[
          const SizedBox(height: AppDimensions.space8),
          Text(
            context.l10n.imageReorderHint,
            style: AppTextStyles.bodySmall.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );
  }

  Widget _slot(
    BuildContext context,
    int i, {
    required double width,
    required double height,
  }) {
    final tile = _ImageTile(
      key: ValueKey('image-tile-$i'),
      imageUrl: imageUrls[i],
      config: config,
      isCover: i == 0,
      width: width,
      height: height,
      canRemove: config.showEditControls,
      status: uploadStatuses?[imageUrls[i]],
      onTap: () {
        if (config.enableHapticFeedback) HapticFeedback.lightImpact();
        i == 0 ? onOpen(i) : onSetPrimary(i);
      },
      onRemove: () => onRemove(i),
      onRetryUpload: onRetryUpload,
      onCancelUpload: onCancelUpload,
    );
    final reorder = onReorder;
    if (reorder == null || imageUrls.length < 2 || !config.showEditControls) {
      return tile;
    }
    return DragTarget<int>(
      onWillAcceptWithDetails: (details) => details.data != i,
      onAcceptWithDetails: (details) => reorder(details.data, i),
      builder: (context, candidates, _) => LongPressDraggable<int>(
        data: i,
        feedback: Material(
          color: Colors.transparent,
          child: Opacity(
            opacity: 0.85,
            child: SizedBox(
              width: _small,
              height: _small,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(
                  AppDimensions.radiusControl,
                ),
                child: ImageComponents.buildAdaptiveImage(
                  pathOrUrl: imageUrls[i],
                  config: config,
                  fit: BoxFit.cover,
                ),
              ),
            ),
          ),
        ),
        childWhenDragging: Opacity(opacity: 0.4, child: tile),
        child: candidates.isEmpty ? tile : Opacity(opacity: 0.6, child: tile),
      ),
    );
  }
}

class _ImageTile extends StatelessWidget {
  const _ImageTile({
    required this.imageUrl,
    required this.config,
    required this.isCover,
    required this.width,
    required this.height,
    required this.canRemove,
    required this.status,
    required this.onTap,
    required this.onRemove,
    required this.onRetryUpload,
    required this.onCancelUpload,
    super.key,
  });

  final String imageUrl;
  final ImageConfig config;
  final bool isCover;
  final double width;
  final double height;
  final bool canRemove;
  final ImageUploadStatus? status;
  final VoidCallback onTap;
  final VoidCallback onRemove;
  final ValueChanged<String>? onRetryUpload;
  final ValueChanged<String>? onCancelUpload;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(AppDimensions.radiusControl);
    final uploading =
        status != null && status!.state != ImageUploadState.completed;
    return SizedBox(
      width: width,
      height: height,
      child: ClipRRect(
        borderRadius: radius,
        child: ColoredBox(
          color: cs.secondaryContainer,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Semantics(
                label: isCover
                    ? context.l10n.a11yPrimaryImageTap
                    : context.l10n.a11ySelectAsPrimary,
                button: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onTap,
                  child: ImageComponents.buildAdaptiveImage(
                    pathOrUrl: imageUrl,
                    config: config,
                    fit: BoxFit.cover,
                    placeholder: ImageComponents.buildLoadingPlaceholder(
                      config: config,
                    ),
                    errorWidget: ImageComponents.buildErrorPlaceholder(
                      config: config,
                    ),
                  ),
                ),
              ),
              if (uploading)
                UploadProgressWidgets.buildUploadProgressOverlay(
                  status: status!,
                  imageUrl: imageUrl,
                  borderRadius: radius,
                  onRetryUpload: onRetryUpload,
                  onCancelUpload: onCancelUpload,
                ),
              if (isCover)
                Positioned(
                  left: AppDimensions.space4,
                  bottom: AppDimensions.space4,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: cs.surface,
                        borderRadius: BorderRadius.circular(
                          AppDimensions.radiusControl,
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppDimensions.space4,
                          vertical: AppDimensions.badgePaddingY,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            ButleryIcon(
                              ButleryIcons.primary,
                              size: AppDimensions.iconSizeXs,
                              color: cs.onSurface,
                            ),
                            const SizedBox(width: AppDimensions.space4),
                            Text(
                              context.l10n.imageCover,
                              style: AppTextStyles.labelSmall.copyWith(
                                color: cs.onSurface,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              if (canRemove)
                Positioned(
                  top: 0,
                  right: 0,
                  child: Semantics(
                    label: context.l10n.imageRemoveImage,
                    button: true,
                    excludeSemantics: true,
                    child: PressFill(
                      surface: PressSurface.base,
                      child: InkWell(
                        onTap: onRemove,
                        child: SizedBox(
                          width: AppDimensions.minTouchTarget,
                          height: AppDimensions.minTouchTarget,
                          child: Center(
                            child: ButleryIcon(
                              ButleryIcons.x,
                              size: AppDimensions.iconSizeS,
                              color: cs.onSurface,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AddTile extends StatelessWidget {
  const _AddTile({
    required this.size,
    required this.isAdding,
    required this.onTap,
  });

  final double size;
  final bool isAdding;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(AppDimensions.radiusControl);
    return Semantics(
      label: context.l10n.a11yAddImageSlot,
      button: true,
      enabled: onTap != null,
      liveRegion: isAdding,
      excludeSemantics: true,
      child: PressFill(
        surface: PressSurface.base,
        child: InkWell(
          onTap: onTap,
          borderRadius: radius,
          child: ButleryOutlinedBox(
            borderColor: cs.outlineVariant,
            borderRadius: radius,
            width: size,
            height: size,
            child: Center(
              child: isAdding
                  // The plate line, not a spinner.
                  ? const SizedBox(
                      width: AppDimensions.iconSizeL,
                      child: ExcludeSemantics(child: PlateLine()),
                    )
                  : ButleryIcon(
                      ButleryIcons.plus,
                      color: cs.onSurfaceVariant,
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
