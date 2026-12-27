import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/layout/word_fit.dart';

/// Time and portions under a recipe's name: one line with a dot between, or,
/// where that does not fit, one line each and no dot.
class RecipeRowFacts extends StatelessWidget {
  const RecipeRowFacts({
    required this.minutes,
    required this.portions,
    required this.dotGap,
    required this.style,
    required this.iconColor,
    super.key,
  });

  final int? minutes;
  final int? portions;
  final double dotGap;
  final TextStyle style;
  final Color iconColor;

  static const _dot = '·';

  @override
  Widget build(BuildContext context) {
    final time = minutes == null
        ? null
        : context.l10n.recipeRowMinutes(minutes!);
    final served = portions == null
        ? null
        : context.l10n.hemMetaPortions(portions!);
    // A Text merges its style over the ambient one, so the measure must too.
    final ambient = DefaultTextStyle.of(context).style;
    double measure(String text, TextStyle of) =>
        singleLineWidth(context, text, ambient.merge(of));
    return LayoutBuilder(
      builder: (context, constraints) {
        final both = time != null && served != null;
        final oneLine =
            both &&
            measure(time, style) +
                    measure(served, style) +
                    measure(_dot, AppTextStyles.bodySmall) +
                    2 * (AppDimensions.iconSizeM + AppDimensions.space4) +
                    2 * dotGap <=
                constraints.maxWidth;
        final first = time == null ? null : _fact(ButleryIcons.clock, time);
        final second = served == null
            ? null
            : _fact(ButleryIcons.users, served);
        if (oneLine) {
          return Row(
            children: [
              first!,
              SizedBox(width: dotGap),
              Text(_dot, style: AppTextStyles.bodySmall),
              SizedBox(width: dotGap),
              second!,
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [?first, ?second],
        );
      },
    );
  }

  Widget _fact(IconData icon, String words) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      ButleryIcon(icon, size: AppDimensions.iconSizeM, color: iconColor),
      const SizedBox(width: AppDimensions.space4),
      Flexible(child: Text(words, style: style)),
    ],
  );
}
