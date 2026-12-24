// lib/views/recipe_detail/recipe_source_artefact_sheet.dart

import 'package:flutter/material.dart';
import 'package:clock/clock.dart';

import 'package:butlery/models/recipe/source_artefact.dart';
import 'package:butlery/core/utils/contextual_time_formatter.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_opacity.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/layout/butlery_divider.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';

/// BUT-1079 + BUT-1205: bottom sheet showing the persisted source artefact (the
/// raw text/URL the recipe was extracted from), with a stale-source banner
/// (>30 days) and a "re-extract" action.
///
/// Extracted from recipe_detail_view.dart (BUT-1205 size cleanup). The sheet is
/// purely presentational: the re-extract business flow (confirm dialog →
/// ViewModel.reextractFromSource → snackbar feedback) lives in the View and is
/// passed in via [onReextract], which fires after the sheet closes.
void showSourceArtefactSheet({
  required BuildContext context,
  required SourceArtefact artefact,

  /// Null where the recipe cannot be written, and then no button is drawn.
  required Future<void> Function()? onReextract,
}) {
  final cs = Theme.of(context).colorScheme;
  // BUT-1205: a captured source older than 30 days may no longer match what a
  // fresh extraction would produce (site changed, transcript revised) — warn
  // before the user re-extracts.
  final isStale =
      clock.now().difference(artefact.fetchedAt) > const Duration(days: 30);
  showButlerySheet<void>(
    context: context,
    builder: (sheetContext) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.6,
      minChildSize: 0.3,
      maxChildSize: 0.9,
      builder: (ctx, scrollController) => Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppDimensions.layoutMargin,
          vertical: AppDimensions.space24,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              ctx.l10n.recipeSourceSheetTitle,
              style: AppTextStyles.titleBold,
            ),
            const SizedBox(height: AppDimensions.space4),
            Text(
              '${_sourceTypeLabel(ctx, artefact.type)} · '
              '${ctx.l10n.recipeSourceCapturedAt(ContextualTimeFormatter.standard(artefact.fetchedAt))}',
              style: AppTextStyles.labelMedium.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
            if (isStale) ...[
              const SizedBox(height: AppDimensions.space8),
              _StaleSourceBanner(message: ctx.l10n.recipeSourceStaleBanner),
            ],
            const ButleryDivider(spacing: AppDimensions.space24),
            Expanded(
              child: SingleChildScrollView(
                controller: scrollController,
                child: SelectableText(
                  artefact.payload,
                  style: AppTextStyles.bodyMedium,
                ),
              ),
            ),
            if (onReextract != null) ...[
              const SizedBox(height: AppDimensions.space8),
              ActionButtons.outlinedButton(
                ctx,
                icon: ButleryIcons.refreshCw,
                label: ctx.l10n.recipeSourceReextract,
                isExpanded: true,
                onPressed: () async {
                  Navigator.of(sheetContext).pop();
                  await onReextract();
                },
              ),
            ],
          ],
        ),
      ),
    ),
  );
}

String _sourceTypeLabel(BuildContext context, SourceArtefactType type) {
  return switch (type) {
    SourceArtefactType.url => context.l10n.recipeSourceTypeUrl,
    SourceArtefactType.youtubeTranscript =>
      context.l10n.recipeSourceTypeYoutube,
    SourceArtefactType.tiktokCaption => context.l10n.recipeSourceTypeTiktok,
    SourceArtefactType.instagramCaption =>
      context.l10n.recipeSourceTypeInstagram,
    SourceArtefactType.textPaste => context.l10n.recipeSourceTypeTextPaste,
    SourceArtefactType.photoOcr => context.l10n.recipeSourceTypePhotoOcr,
    SourceArtefactType.voiceDictation =>
      context.l10n.recipeSourceTypeVoiceDictation,
  };
}

/// BUT-1205: advisory banner shown in the source sheet when the captured
/// source is older than 30 days — a fresh re-extraction may diverge.
class _StaleSourceBanner extends StatelessWidget {
  const _StaleSourceBanner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final warning = context.modeColors.warning;
    return Container(
      padding: const EdgeInsets.all(AppDimensions.space8),
      decoration: BoxDecoration(
        color: warning.withValues(alpha: AppOpacity.onPaper10),
        border: Border(
          left: BorderSide(
            color: warning,
            width: AppDimensions.borderWidthAccentEdge,
          ),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ButleryIcon(
            ButleryIcons.history,
            size: AppDimensions.iconSizeM,
            color: warning,
          ),
          const SizedBox(width: AppDimensions.space8),
          Expanded(
            child: Text(message, style: AppTextStyles.bodyMedium),
          ),
        ],
      ),
    );
  }
}
