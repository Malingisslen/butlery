import 'package:flutter/material.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';
import 'package:butlery/widgets/common/dialogs/butlery_dialog.dart';
import 'package:butlery/widgets/common/dialogs/dialog_cancel_button.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/services/import/models/rate_limit_models.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/press_fill.dart';
import 'package:butlery/widgets/common/dialogs/dialog_actions_stack.dart';

/// Dialog shown when user hits a rate limit during import.
///
/// Provides:
/// - Clear explanation of what limit was hit
/// - Time until limit resets
/// - Alternative actions (manual import, try without AI, etc.)
class RateLimitDialog extends StatelessWidget {
  /// The rate limit denial details
  final RateLimitDenied rateLimitResult;

  /// Callback when user chooses to try without AI
  final VoidCallback? onTryWithoutAi;

  /// Callback when user chooses manual import
  final VoidCallback? onManualImport;

  const RateLimitDialog({
    super.key,
    required this.rateLimitResult,
    this.onTryWithoutAi,
    this.onManualImport,
  });

  /// Show the rate limit dialog and return the chosen action.
  static Future<FallbackAction?> show(
    BuildContext context, {
    required RateLimitDenied rateLimitResult,
    VoidCallback? onTryWithoutAi,
    VoidCallback? onManualImport,
  }) {
    return showButleryDialog<FallbackAction>(
      context: context,
      barrierDismissible: true,
      builder: (context) => RateLimitDialog(
        rateLimitResult: rateLimitResult,
        onTryWithoutAi: onTryWithoutAi,
        onManualImport: onManualImport,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      icon: ButleryIcon(
        _getIconForLimitType(rateLimitResult.limitType),
        color: context.modeColors.warning,
        size: AppDimensions.iconSizeXxl,
      ),
      title: Text(_getTitleForLimitType(context, rateLimitResult.limitType)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            rateLimitResult.swedishMessage,
            style: AppTextStyles.bodyMedium.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppDimensions.space8),
          _buildRetryInfo(context),
          const SizedBox(height: AppDimensions.space12),
          _buildAlternativeActions(context),
        ],
      ),
      actions: stackedDialogActions([
        const DialogCancelButton(),
        if (rateLimitResult.suggestedAction == FallbackAction.retryLater)
          ButleryDialogPrimary(
            label: context.l10n.dialogRetryLater,
            onPressed: () =>
                Navigator.of(context).pop(FallbackAction.retryLater),
          ),
      ]),
    );
  }

  Widget _buildRetryInfo(BuildContext context) {
    final retryAfter = rateLimitResult.retryAfter;
    String timeText;

    if (retryAfter.inDays > 0) {
      timeText = context.l10n.dialogRetryTomorrow;
    } else if (retryAfter.inHours > 0) {
      timeText = context.l10n.dialogRetryInHours(retryAfter.inHours);
    } else if (retryAfter.inMinutes > 0) {
      timeText = context.l10n.dialogRetryInMinutes(retryAfter.inMinutes);
    } else {
      timeText = context.l10n.dialogRetryInSeconds(retryAfter.inSeconds);
    }

    return Container(
      padding: const EdgeInsets.all(AppDimensions.space8),
      decoration: BoxDecoration(
        color: context.modeColors.surfaceTintWarning,
        borderRadius: BorderRadius.circular(AppDimensions.radiusControl),
      ),
      child: Row(
        children: [
          ButleryIcon(
            ButleryIcons.clock,
            color: AppModeColors.textWarning(Theme.of(context).brightness),
            size: AppDimensions.iconSizeM,
          ),
          const SizedBox(width: AppDimensions.space4),
          Expanded(
            child: Text(
              timeText,
              style: AppTextStyles.bodySmall.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAlternativeActions(BuildContext context) {
    final actions = <Widget>[];

    // Show "Try without AI" option for LLM-related limits
    if (_isLlmLimit(rateLimitResult.limitType) && onTryWithoutAi != null) {
      actions.add(
        _ActionTile(
          icon: ButleryIcons.file,
          title: context.l10n.dialogImportWithoutAi,
          subtitle: context.l10n.dialogUsesSimpleExtraction,
          onTap: () {
            Navigator.of(context).pop(FallbackAction.skipLlm);
            onTryWithoutAi?.call();
          },
        ),
      );
    }

    // Show manual import option
    if (onManualImport != null) {
      actions.add(
        _ActionTile(
          icon: ButleryIcons.pencil,
          title: context.l10n.dialogManualImport,
          subtitle: context.l10n.dialogMarkIngredientsYourself,
          onTap: () {
            Navigator.of(context).pop(FallbackAction.useUserAssisted);
            onManualImport?.call();
          },
        ),
      );
    }

    if (actions.isEmpty) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          context.l10n.dialogAlternatives,
          style: AppTextStyles.labelMedium.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: AppDimensions.space4),
        ...actions,
      ],
    );
  }

  bool _isLlmLimit(LimitType type) {
    return type == LimitType.llmDaily ||
        type == LimitType.llmMonthly ||
        type == LimitType.costDaily ||
        type == LimitType.costMonthly;
  }

  IconData _getIconForLimitType(LimitType type) {
    switch (type) {
      case LimitType.perMinute:
      case LimitType.perHour:
        return ButleryIcons.zap;
      case LimitType.perDay:
        return ButleryIcons.calendar;
      case LimitType.llmDaily:
      case LimitType.llmMonthly:
        return ButleryIcons.sparkles;
      case LimitType.costDaily:
      case LimitType.costMonthly:
        return ButleryIcons.barChart;
    }
  }

  String _getTitleForLimitType(BuildContext context, LimitType type) {
    switch (type) {
      case LimitType.perMinute:
      case LimitType.perHour:
        return context.l10n.rateLimitSlowDown;
      case LimitType.perDay:
        return context.l10n.rateLimitDailyQuota;
      case LimitType.llmDaily:
      case LimitType.llmMonthly:
        return context.l10n.rateLimitAiLimit;
      case LimitType.costDaily:
      case LimitType.costMonthly:
        return context.l10n.rateLimitAiBudget;
    }
  }
}

/// A tappable action tile for alternative actions.
class _ActionTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _ActionTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Semantics(
      label: title,
      button: true,
      child: PressFill(
        surface: PressSurface.base,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppDimensions.radiusControl),
          child: Container(
            padding: const EdgeInsets.all(AppDimensions.space8),
            decoration: BoxDecoration(
              border: Border.all(color: cs.outlineVariant),
              borderRadius: BorderRadius.circular(AppDimensions.radiusControl),
            ),
            child: Row(
              children: [
                ButleryIcon(
                  icon,
                  color: cs.onSurface,
                  size: AppDimensions.iconSizeL,
                ),
                const SizedBox(width: AppDimensions.space8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: AppTextStyles.bodyBold,
                      ),
                      Text(
                        subtitle,
                        style: AppTextStyles.bodySmall.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const ButleryChevron(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
