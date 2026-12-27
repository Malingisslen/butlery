/// Says on the recipe page and in cooking mode what the dish is to a party's
/// guests (V-257). It has no way to be closed, and says nothing of a dish that
/// is known to be right for them.
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/services/menu/guest_dish_verdict.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/menu/party/party_labels.dart';

class GuestNeedsNotice extends StatelessWidget {
  const GuestNeedsNotice(
    this.verdict, {
    this.ink,
    this.padding = EdgeInsets.zero,
    super.key,
  });

  static const brokenKey = ValueKey('guest-needs-broken');
  static const uncheckedKey = ValueKey('guest-needs-unchecked');
  static const unreadKey = ValueKey('guest-needs-unread');

  final GuestDishVerdict? verdict;

  /// The one colour that reads on the surface the notice lies on; null takes
  /// the page's own.
  final Color? ink;

  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final verdict = this.verdict;
    if (verdict == null) return const SizedBox.shrink();
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        spacing: AppDimensions.space4,
        children: [
          if (verdict.broken.isNotEmpty)
            _line(
              brokenKey,
              ButleryIcons.triangleAlert,
              l10n.guestNeedsBroken(containsLine(l10n, verdict.broken)),
              ink ?? cs.error,
            ),
          if (verdict.unchecked.isNotEmpty)
            _line(
              uncheckedKey,
              ButleryIcons.circleHelp,
              l10n.guestNeedsUnchecked(foodsOf(l10n, verdict.unchecked)),
              ink ?? cs.onSurfaceVariant,
            ),
          if (!verdict.isRead)
            _line(
              unreadKey,
              ButleryIcons.circleHelp,
              l10n.guestNeedsUnread,
              ink ?? cs.onSurfaceVariant,
            ),
        ],
      ),
    );
  }

  Widget _line(Key key, IconData icon, String text, Color color) => Row(
    key: key,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      ExcludeSemantics(
        child: ButleryIcon(
          icon,
          size: AppDimensions.iconSizeS,
          color: color,
        ),
      ),
      const SizedBox(width: AppDimensions.space8),
      Expanded(
        child: Text(
          text,
          style: AppTextStyles.bodySmallBold.copyWith(color: color),
        ),
      ),
    ],
  );
}
