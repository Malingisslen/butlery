/// The swaps of a week's dish, written under the step that names the food.
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/services/cooking/shown_swaps.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/menu/adapt/entry_swaps.dart';

class SwapNotes extends StatelessWidget {
  const SwapNotes(this.swaps, {this.color, super.key});

  final List<ShownSwap> swaps;

  /// The ink of the surface the notes lie on; null takes the page's.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final ink = color ?? Theme.of(context).colorScheme.onSurface;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ButleryIcon(
          ButleryIcons.swapHorizontal,
          size: AppDimensions.iconSizeS,
          color: ink,
        ),
        const SizedBox(width: AppDimensions.space8),
        Expanded(
          child: Text(
            [
              for (final swap in swaps) swapStepText(context.l10n, swap),
            ].join('. '),
            style: AppTextStyles.bodySmall.copyWith(color: ink),
          ),
        ),
      ],
    );
  }
}
