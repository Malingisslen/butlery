// lib/widgets/image/image_picker_widget.dart

import 'package:flutter/material.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:butlery/core/utils/firebase_url_utils.dart';
import 'dart:io';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/services/image_picker_service.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/widgets/common/buttons/animated_pressable.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/indicators/plate_line.dart';
import 'package:butlery/widgets/image/image_config.dart';
import 'package:butlery/widgets/common/surfaces/butlery_outlined_box.dart';
import 'package:butlery/widgets/common/surfaces/butlery_disc.dart';

// Re-export removed - image_source_picker.dart was dead code
// export 'package:butlery/widgets/image/image_source_picker.dart';

/// Image picker widget for selecting images
class ImagePickerWidget extends StatefulWidget {
  final List<String> selectedImages;
  final ImageConfig config;
  final Function(List<String>)? onImagesSelected;
  final Function(String)? onImageRemoved;
  final bool allowMultiple;
  final bool showImagePreview;

  const ImagePickerWidget({
    super.key,
    this.selectedImages = const [],
    required this.config,
    this.onImagesSelected,
    this.onImageRemoved,
    this.allowMultiple = true,
    this.showImagePreview = true,
  });

  /// Factory constructor for picker
  factory ImagePickerWidget.picker({
    Key? key,
    List<String> selectedImages = const [],
    ImageSize size = ImageSize.medium,
    int maxImages = 5,
    Function(List<String>)? onImagesSelected,
    Function(String)? onImageRemoved,
    bool allowMultiple = true,
    bool showImagePreview = true,
  }) {
    return ImagePickerWidget(
      key: key,
      selectedImages: selectedImages,
      config: ImageConfig.picker(
        size: size,
        maxImages: maxImages,
      ),
      onImagesSelected: onImagesSelected,
      onImageRemoved: onImageRemoved,
      allowMultiple: allowMultiple,
      showImagePreview: showImagePreview,
    );
  }

  @override
  State<ImagePickerWidget> createState() => _ImagePickerWidgetState();
}

class _ImagePickerWidgetState extends State<ImagePickerWidget> {
  bool _isLoading = false;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final hasImages = widget.selectedImages.isNotEmpty;
    final canAddMore = widget.selectedImages.length < widget.config.maxImages;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Add images section
        if (canAddMore || !hasImages) _buildAddImagesSection(),

        // Selected images preview
        if (hasImages && widget.showImagePreview) ...[
          if (canAddMore) const SizedBox(height: AppDimensions.space16),
          _buildSelectedImagesPreview(),
        ],

        // Image count info
        if (hasImages)
          Padding(
            padding: const EdgeInsets.only(top: AppDimensions.space8),
            child: Text(
              context.l10n.imageSelectedCount(
                widget.selectedImages.length,
                widget.config.maxImages,
              ),
              style: AppTextStyles.bodySmall.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
          ),
      ],
    );
  }

  /// Build add images section
  Widget _buildAddImagesSection() {
    final cs = Theme.of(context).colorScheme;
    final dimensions = widget.config.getDimensions();

    return ButleryOutlinedBox(
      color: cs.surfaceContainerHighest,
      border: Border.all(
        color: cs.outlineVariant,
        style: BorderStyle.solid,
      ),
      borderRadius: widget.config.effectiveBorderRadius,
      width: double.infinity,
      constraints: BoxConstraints(minHeight: dimensions.height),
      child: Material(
        color: Colors.transparent,
        child: Semantics(
          button: true,
          enabled: !_isLoading,
          child: InkWell(
            onTap: _isLoading ? null : _pickImages,
            borderRadius: widget.config.effectiveBorderRadius,
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_isLoading) ...[
                    SizedBox(
                      width: AppDimensions.iconSizeXl * 2,
                      child: PlateLine(
                        semanticLabel: context.l10n.imageSelectingImages,
                      ),
                    ),
                    const SizedBox(
                      height: (AppDimensions.space8 + AppDimensions.space4),
                    ),
                    Text(
                      context.l10n.imageSelectingImages,
                      style: AppTextStyles.bodyMedium.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ] else ...[
                    ButleryDisc(
                      color: cs.surface,
                      child: Padding(
                        padding: const EdgeInsets.all(AppDimensions.space16),
                        child: ButleryIcon(
                          ButleryIcons.camera,
                          size: AppDimensions.iconSizeXl,
                          color: cs.onSurface,
                        ),
                      ),
                    ),
                    const SizedBox(
                      height: (AppDimensions.space8 + AppDimensions.space4),
                    ),
                    Text(
                      widget.allowMultiple
                          ? context.l10n.imageSelectImages
                          : context.l10n.imageSelectImage,
                      style: AppTextStyles.contentTitle,
                    ),
                    const SizedBox(height: AppDimensions.space4),
                    Text(
                      widget.allowMultiple
                          ? context.l10n.imageTapToSelectUpTo(
                              widget.config.maxImages,
                            )
                          : context.l10n.imageTapToSelectOne,
                      style: AppTextStyles.bodyMedium.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Build selected images preview
  Widget _buildSelectedImagesPreview() {
    // Remove unused theme variable

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          context.l10n.imageSelectedImages,
          style: AppTextStyles.contentTitle,
        ),
        const SizedBox(height: AppDimensions.space8),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
            crossAxisSpacing: AppDimensions.space8,
            mainAxisSpacing: AppDimensions.space8,
            childAspectRatio: 1,
          ),
          itemCount: widget.selectedImages.length,
          itemBuilder: (context, index) {
            return _buildImagePreview(widget.selectedImages[index], index);
          },
        ),
      ],
    );
  }

  /// Build individual image preview
  Widget _buildImagePreview(String imagePath, int index) {
    final cs = Theme.of(context).colorScheme;

    return Stack(
      children: [
        // Image container
        ButleryOutlinedBox(
          paintOnly: true,
          borderColor: cs.outlineVariant,
          radius: AppDimensions.radiusControl,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(AppDimensions.radiusControl),
            child: imagePath.startsWith('http')
                ? CachedNetworkImage(
                    imageUrl: imagePath,
                    cacheKey: FirebaseUrlUtils.stableCacheKey(imagePath),
                    fit: BoxFit.cover,
                    width: double.infinity,
                    height: double.infinity,
                    // A still plate while the image loads, never a spinner (P4-U07).
                    placeholder: (context, url) =>
                        ColoredBox(color: cs.surfaceContainerHighest),
                    errorWidget: (context, url, error) => ColoredBox(
                      color: cs.surfaceContainerHighest,
                      child: ButleryIcon(
                        ButleryIcons.triangleAlert,
                        color: cs.error,
                      ),
                    ),
                  )
                : Image.asset(
                    imagePath,
                    semanticLabel: context.l10n.tooltipSelectedImage,
                    fit: BoxFit.cover,
                    width: double.infinity,
                    height: double.infinity,
                    errorBuilder: (context, error, stackTrace) => ColoredBox(
                      color: cs.surfaceContainerHighest,
                      child: ButleryIcon(
                        ButleryIcons.triangleAlert,
                        color: cs.error,
                      ),
                    ),
                  ),
          ),
        ),

        // Remove button
        Positioned(
          top: AppDimensions.space4,
          right: AppDimensions.space4,
          child: Semantics(
            label: context.l10n.a11yImagePickerRemove(index + 1),
            button: true,
            child: AnimatedPressable(
              enableHapticFeedback: false,
              child: GestureDetector(
                onTap: () => _removeImage(imagePath, index),
                child: ButleryDisc(
                  color: cs.error,
                  borderColor: cs.surfaceContainerHighest,
                  child: Padding(
                    padding: const EdgeInsets.all(AppDimensions.space4),
                    child: ButleryIcon(
                      ButleryIcons.x,
                      size: AppDimensions.iconSizeS,
                      color: cs.surfaceContainerHighest,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),

        // Index indicator
        Positioned(
          bottom: AppDimensions.space4,
          left: AppDimensions.space4,
          child: Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppDimensions.space4,
              vertical: AppDimensions.badgePaddingY,
            ),
            decoration: BoxDecoration(
              color: context.modeColors.overlayPaperCard,
              borderRadius: BorderRadius.circular(AppDimensions.radiusControl),
            ),
            child: Text(
              '${index + 1}',
              style: AppTextStyles.textXsBold.copyWith(color: cs.primary),
            ),
          ),
        ),
      ],
    );
  }

  /// Pick images
  Future<void> _pickImages() async {
    if (_isLoading) return;

    setState(() {
      _isLoading = true;
    });

    try {
      if (widget.config.enableHapticFeedback) {
        HapticFeedback.lightImpact();
      }

      final imagePickerService = ServiceLocator.get<ImagePickerService>();
      List<File> results = [];

      // Flow 07: our explanation before the system prompt, and a word on a
      // permanent no or a device block.
      final rationale = mediaRationalePrompt(context);
      final outcome = widget.allowMultiple
          ? await imagePickerService.pickMultipleImagesWithOutcome(
              rationale: rationale,
            )
          : await imagePickerService.pickImageWithOutcome(
              ImageSource.gallery,
              rationale: rationale,
            );
      results = outcome.files;
      if (outcome.blockedByPermission && mounted) {
        explainMediaPermission(
          context,
          outcome.permission,
          ImageSource.gallery,
        );
      }

      if (results.isNotEmpty) {
        final newImages = List<String>.from(widget.selectedImages);
        final availableSlots = widget.config.maxImages - newImages.length;
        final imagesToAdd = results
            .take(availableSlots)
            .map((e) => e.path)
            .toList();

        newImages.addAll(imagesToAdd);
        widget.onImagesSelected?.call(newImages);

        AppLogger.debug('Selected ${imagesToAdd.length} images');
      }
    } catch (e) {
      AppLogger.error('Failed to pick images: $e');

      if (mounted) {
        SnackBarUtils.showFailure(
          context,
          what: context.l10n.imageSelectFailed,
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  /// Remove image
  void _removeImage(String imagePath, int index) {
    if (widget.config.enableHapticFeedback) {
      HapticFeedback.lightImpact();
    }

    final newImages = List<String>.from(widget.selectedImages);
    newImages.removeAt(index);

    widget.onImagesSelected?.call(newImages);
    widget.onImageRemoved?.call(imagePath);

    AppLogger.debug('Removed image at index $index');
  }
}
