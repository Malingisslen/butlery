// lib/views/photo_import/photo_import_bottom_bar.dart

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/router/photo_part_route.dart';
import 'package:butlery/services/import/gap_text_reader.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/viewmodels/photo_import_viewmodel.dart';
import 'package:butlery/widgets/common/buttons/hero_button.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/layout/layout_containers.dart';
import 'package:butlery/widgets/common/utility_components.dart';

/// The pinned next step of the photo import: reading the waiting pages, and
/// going on with what has been read. Pinned because the read text pushes
/// anything drawn after it off a phone screen.
class PhotoImportBottomBar extends StatelessWidget {
  const PhotoImportBottomBar({
    super.key,
    required this.viewModel,
    required this.part,
    required this.gap,
    required this.onProceed,
    required this.onPickRecipes,
  });

  final PhotoImportViewModel viewModel;
  final PhotoPartRouteArgs? part;
  final ImportGap? gap;
  final VoidCallback onProceed;
  final VoidCallback onPickRecipes;

  static bool _hasUnread(PhotoImportViewModel viewModel) =>
      viewModel.unreadPageCount > 0 && !viewModel.hasError;

  static bool showsFor(PhotoImportViewModel viewModel) =>
      _hasUnread(viewModel) || viewModel.hasOcrResult;

  @override
  Widget build(BuildContext context) {
    final unread = _hasUnread(viewModel);
    return BottomActionContainer(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (unread)
            FormButton(
              key: const ValueKey('photo-import-read-pages'),
              label: context.l10n.importReadPages(viewModel.unreadPageCount),
              expand: true,
              onPressed: viewModel.canReadPages ? viewModel.readPages : null,
            ),
          if (viewModel.hasOcrResult) ...[
            if (unread) const SizedBox(height: AppDimensions.space8),
            _nextStep(context, secondary: unread),
          ],
        ],
      ),
    );
  }

  /// Steps back to a secondary look while pages wait, since reading them is
  /// then the view's primary action.
  Widget _nextStep(BuildContext context, {required bool secondary}) {
    final several = viewModel.hasMultipleRecipes && gap == null;
    final part = this.part;
    final label = several
        ? context.l10n.importMultipleRecipesFound(
            viewModel.parsedRecipes.length,
          )
        : gap != null
        ? context.l10n.importGapPhotoUse
        : part != null
        ? context.l10n.missingPartPhotoPutIn(part.dish)
        : context.l10n.importProceedToEdit;
    final icon = several ? ButleryIcons.list : ButleryIcons.arrowRight;
    final onPressed = viewModel.isProcessing
        ? null
        : several && part == null
        ? onPickRecipes
        : onProceed;
    if (secondary) {
      return UtilityComponents.secondaryButton(
        context,
        label: label,
        icon: icon,
        onPressed: onPressed,
        isExpanded: true,
      );
    }
    return FormButton(
      label: label,
      icon: icon,
      expand: true,
      onPressed: onPressed,
    );
  }
}
