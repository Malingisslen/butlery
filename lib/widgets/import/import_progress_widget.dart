library;

import 'package:flutter/material.dart';
import 'package:butlery/widgets/common/surfaces/butlery_disc.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/reduced_motion.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/indicators/plate_line.dart';
import 'package:butlery/theme/app_motion.dart';

/// Vertical phase list for import operations: what is being read and what
/// has been done, one row per phase.
class ImportProgressWidget extends StatelessWidget {
  /// Current step (0 = not started, 1 = fetching, 2 = analyzing, 3 = creating/done).
  final int currentStep;

  /// Progress message used as the screen-reader label of the plate line.
  final String message;

  /// What the analysing phase is called when it is not "Analyserar …".
  final String? analyzingLabel;

  /// Whether the import is currently in progress.
  final bool isLoading;

  /// Whether to show the widget (hidden when step is 0 and not loading).
  final bool isVisible;

  /// Elapsed time since import started. Shown next to the active phase when non-null and > 0.
  final Duration? elapsed;

  /// Shows "Avbryt" under the plate line while loading; null hides it.
  final VoidCallback? onCancel;

  const ImportProgressWidget({
    super.key,
    required this.currentStep,
    required this.message,
    this.analyzingLabel,
    this.isLoading = false,
    this.isVisible = true,
    this.elapsed,
    this.onCancel,
  });

  @override
  Widget build(BuildContext context) {
    if (!isVisible || (currentStep == 0 && !isLoading)) {
      return const SizedBox.shrink();
    }

    final l10n = context.l10n;
    final elapsedText = elapsed != null && elapsed!.inSeconds >= 1
        ? l10n.importElapsedSeconds(elapsed!.inSeconds)
        : null;

    return AnimatedOpacity(
      duration: AppMotion.micro.respectingMotion(context),
      curve: AppMotion.curve,
      opacity: isVisible ? 1.0 : 0.0,
      child: Padding(
        padding: AppDimensions.paddingAll16,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            _PhaseRow(
              step: 1,
              currentStep: currentStep,
              label: l10n.importStepFetching,
              hint: currentStep > 1 ? l10n.importPhaseFetchedHint : null,
              elapsedText: elapsedText,
            ),
            _PhaseRow(
              step: 2,
              currentStep: currentStep,
              label: analyzingLabel ?? l10n.importStepAnalyzing,
              hint: currentStep == 2 ? l10n.importPhaseAnalyzingHint : null,
              elapsedText: elapsedText,
            ),
            _PhaseRow(
              step: 3,
              currentStep: currentStep,
              label: l10n.importStepCreating,
              elapsedText: elapsedText,
            ),
            if (isLoading) ...[
              const SizedBox(height: AppDimensions.space12),
              ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: PlateLineMessage.maxWidth,
                ),
                child: PlateLine(
                  key: const ValueKey('import-progress-plate-line'),
                  semanticLabel: message.isNotEmpty
                      ? message
                      : l10n.importFetchingRecipe,
                ),
              ),
              if (onCancel != null)
                ButleryTextButton(
                  key: const ValueKey('import-progress-cancel'),
                  label: l10n.commonCancel,
                  onPressed: onCancel,
                  tone: ButleryTextButtonTone.muted,
                  atMargin: true,
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _PhaseRow extends StatelessWidget {
  final int step;
  final int currentStep;
  final String label;
  final String? hint;
  final String? elapsedText;

  const _PhaseRow({
    required this.step,
    required this.currentStep,
    required this.label,
    this.hint,
    this.elapsedText,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isComplete = currentStep > step;
    final isActive = currentStep == step;
    final reached = currentStep >= step;

    return Padding(
      padding: const EdgeInsets.only(bottom: AppDimensions.space16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ButleryAnimatedDisc(
            duration: AppMotion.micro.respectingMotion(context),
            size: AppDimensions.importStepDiscSize,
            color: isComplete ? colorScheme.primary : colorScheme.surface,
            borderColor: isComplete
                ? colorScheme.primary
                : (reached ? colorScheme.tertiary : colorScheme.outline),
            borderWidth: 2,
            child: isComplete
                ? Center(
                    child: ButleryIcon(
                      ButleryIcons.check,
                      size: AppDimensions.iconSizeM,
                      color: colorScheme.onPrimary,
                    ),
                  )
                : null,
          ),
          const SizedBox(width: AppDimensions.space12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isActive && elapsedText != null
                      ? '$label ($elapsedText)'
                      : label,
                  style:
                      (reached
                              ? AppTextStyles.badgeLarge
                              : AppTextStyles.labelLarge)
                          .copyWith(
                            color: reached
                                ? colorScheme.onSurface
                                : colorScheme.onSurfaceVariant,
                          ),
                ),
                if (hint != null)
                  Text(
                    hint!,
                    style: AppTextStyles.bodySmall.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
