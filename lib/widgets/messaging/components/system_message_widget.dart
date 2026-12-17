// lib/widgets/messaging/components/system_message_widget.dart

import 'package:flutter/material.dart';
import 'package:butlery/widgets/common/surfaces/butlery_disc.dart';
import 'package:butlery/widgets/common/surfaces/butlery_outlined_box.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/widgets/common/buttons/animated_pressable.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';

/// Widget for displaying system messages in chat.
///
/// [onDismiss] is OPT-IN (BUT-1904). Left null the widget draws no icon, no
/// gesture and no `Semantics` — which is the condition for its two other uses
/// (the group system rows and the "du gick med här" divider) looking and
/// behaving as they did before the duplicate-guard notice gained a dismiss
/// control. The pill's own subtree did change: the `Text` is now `Flexible`
/// inside a min-width `Row` so the icon can sit beside it.
class SystemMessageWidget extends StatelessWidget {
  final String content;

  /// Non-null only for the duplicate-guard notice, which its own sender may
  /// clear. See ADR-0009.
  final VoidCallback? onDismiss;

  /// Screen-reader label for the dismiss control. Required whenever
  /// [onDismiss] is set.
  ///
  /// Name the ACTION, not the notice. Measured on the built semantics node: the
  /// child `Text` is CONCATENATED onto this label rather than replaced by it,
  /// so a label that restated the notice made the row announce the same
  /// sentence twice.
  final String? dismissSemanticsLabel;

  const SystemMessageWidget({
    super.key,
    required this.content,
    this.onDismiss,
    this.dismissSemanticsLabel,
  }) : assert(
         onDismiss == null || dismissSemanticsLabel != null,
         'a dismissible notice must carry its own Semantics label',
       );

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final pill = Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppDimensions.space12,
        vertical: AppDimensions.space8,
      ),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(AppDimensions.radiusControl),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              content,
              style: AppTextStyles.labelSmall.copyWith(
                color: AppModeColors.textSecondaryOnRaised(
                  Theme.of(context).brightness,
                ),
                fontStyle: FontStyle.italic,
              ),
              textAlign: TextAlign.center,
            ),
          ),
          if (onDismiss != null) ...[
            const SizedBox(width: AppDimensions.space8),
            ButleryIcon(
              ButleryIcons.x,
              size: AppDimensions.iconSizeS,
              color: cs.onSurfaceVariant,
            ),
          ],
        ],
      ),
    );

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppDimensions.space16,
        vertical: AppDimensions.space8,
      ),
      child: Center(
        child: onDismiss == null
            ? pill
            // MEASURED, not assumed (BUT-1904): the pill is shorter than
            // `AppDimensions.minTouchTarget`. The tap region is constrained
            // here rather than the pill being grown, so the notice still looks
            // like the rows beside it.
            //
            // The gesture is on the CONSTRAINED BOX, not on the Padding above
            // it: a tap inside the row but outside this box must do nothing.
            // `message_bubble_duplicate_blocked_test.dart` pins that, because
            // BUT-1837 was a `Semantics` node whose rect did not match its
            // widget and swallowed taps across the viewport.
            : Semantics(
                label: dismissSemanticsLabel,
                button: true,
                container: true,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: AppDimensions.minTouchTarget,
                  ),
                  child: AnimatedPressable(
                    enableHapticFeedback: false,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: onDismiss,
                      // Both factors are load-bearing. A plain `Center`
                      // EXPANDS to the loose constraints it is given, which
                      // made this gesture cover almost the whole screen —
                      // measured 768x584 in a widget test, i.e. a tap
                      // anywhere on the row would have cleared the notice.
                      // Sizing to the child keeps the hit region on the
                      // pill, while the ConstrainedBox above still lifts it
                      // to the house minimum height.
                      child: Center(
                        widthFactor: 1,
                        heightFactor: 1,
                        child: pill,
                      ),
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}

/// Widget for displaying reply preview in message bubble.
class ReplyPreviewWidget extends StatelessWidget {
  final String senderName;
  final String content;
  final bool isFromCurrentUser;

  const ReplyPreviewWidget({
    super.key,
    required this.senderName,
    required this.content,
    required this.isFromCurrentUser,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ButleryOutlinedBox(
      padding: const EdgeInsets.all(AppDimensions.space8),
      margin: const EdgeInsets.only(bottom: AppDimensions.space8),
      color: isFromCurrentUser
          ? AppModeColors.surfaceRaisedOnInk()
          : cs.surface,
      radius: AppDimensions.radiusControl,
      border: Border(
        left: BorderSide(
          color: cs.secondary,
          width: AppDimensions.borderWidthAccentEdge,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            senderName,
            style: AppTextStyles.labelMedium.copyWith(
              color: isFromCurrentUser
                  ? AppModeColors.textSecondaryOnInk()
                  : cs.onSurface,
            ),
          ),
          const SizedBox(height: AppDimensions.space4),
          Text(
            content,
            style: AppTextStyles.labelSmall.copyWith(
              color: isFromCurrentUser
                  ? AppModeColors.textSecondaryOnInk()
                  : cs.onSurfaceVariant,
            ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}

/// Widget for displaying message avatar.
class MessageAvatarWidget extends StatelessWidget {
  final String displayName;
  final String? avatarUrl;
  final Widget? avatarImage;

  const MessageAvatarWidget({
    super.key,
    required this.displayName,
    this.avatarUrl,
    this.avatarImage,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ButleryDisc(
      size: AppDimensions.messagingAvatarSize,
      color: cs.surfaceContainerHighest,
      child: avatarImage ?? _buildFallback(cs),
    );
  }

  Widget _buildFallback(ColorScheme cs) {
    return Center(
      child: Text(
        displayName.isNotEmpty ? displayName[0].toUpperCase() : '?',
        style: AppTextStyles.labelMedium.copyWith(color: cs.onSurface),
      ),
    );
  }
}
