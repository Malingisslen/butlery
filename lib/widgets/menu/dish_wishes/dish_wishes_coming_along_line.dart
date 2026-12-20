import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';

/// "3 önskningar kommer med": how many dish wishes the suggestion just asked
/// for placed. Drawn only above zero, and only once a suggestion has been
/// asked for, never when a week opens (read budget H-74).
class DishWishesComingAlongLine extends StatelessWidget {
  const DishWishesComingAlongLine({
    required this.count,
    required this.weekIsEmpty,
    super.key,
  });

  final int count;

  /// The week has nothing in it: it is the empty state a week opens in, where
  /// the line never shows.
  final bool weekIsEmpty;

  static const Key lineKey = ValueKey('veckomeny-dish-wishes-line');

  @override
  Widget build(BuildContext context) {
    if (count <= 0 || weekIsEmpty) return const SizedBox.shrink();
    return Padding(
      padding: AppDimensions.responsiveContentPadding(context),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: Text(
          context.l10n.dishWishesComingAlong(count),
          key: lineKey,
          style: AppTextStyles.labelMedium.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}
