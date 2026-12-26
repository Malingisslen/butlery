/// "Laga Elsas portion separat. Använd rena redskap." It has no way to be
/// closed (BUT-2488 del 5).
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/services/cooking/shown_swaps.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/menu/adapt/portion_labels.dart';

class PortionApartNote extends StatelessWidget {
  const PortionApartNote(this.swaps, {this.color, super.key});

  final List<ShownSwap> swaps;

  /// The ink of the surface the note lies on; null takes the page's.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final text = apartNotice(context.l10n, swaps);
    if (text == null) return const SizedBox.shrink();
    final ink = color ?? Theme.of(context).colorScheme.onSurface;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ButleryIcon(
          ButleryIcons.info,
          size: AppDimensions.iconSizeS,
          color: ink,
        ),
        const SizedBox(width: AppDimensions.space8),
        Expanded(
          child: Text(
            text,
            style: AppTextStyles.bodySmallBold.copyWith(color: ink),
          ),
        ),
      ],
    );
  }
}
