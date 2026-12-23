// lib/widgets/recipe/after_cook_rows.dart
//
// The two rows of the "Hur blev det?" sheet that are not a plain field: one
// diner's star row and the add-photo row.
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/list/butlery_item_row.dart';
import 'package:butlery/widgets/common/star_rating_row.dart';

/// One person who ate: name, how many stars (or "inte satt"), and the stars.
class DinerStarsRow extends StatelessWidget {
  const DinerStarsRow({
    required this.name,
    required this.stars,
    required this.isHolder,
    required this.onChanged,
    super.key,
  });

  final String name;
  final int stars;

  /// The signed-in account holder, whose row is a real self-rating.
  final bool isHolder;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    final label = isHolder ? '$name (${l10n.familyRatingYou})' : name;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppDimensions.space8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: AppTextStyles.bodySmallBold,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Text(
                stars == 0 ? l10n.familyRatingNotSet : '$stars/5',
                style: AppTextStyles.captionText.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
            ],
          ),
          StarRatingRow(
            rating: stars.toDouble(),
            size: AppDimensions.iconSizeL,
            slot: AppDimensions.minTouchTarget,
            solidEmpty: true,
            onRatingChanged: (v) => onChanged(v.toInt()),
            semanticsLabel: (s) => l10n.a11yRateStarsForMember(name, s),
          ),
        ],
      ),
    );
  }
}

/// "Lägg till foto" with who will see it once a photo is chosen.
class AddPhotoRow extends StatelessWidget {
  const AddPhotoRow({
    required this.chosen,
    required this.visibilityText,
    required this.onTap,
    super.key,
  });

  final bool chosen;

  /// Who sees the photo, shown as the subtitle once chosen.
  final String? visibilityText;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ButleryItemRow(
      title: context.l10n.cookDetailsAddPhoto,
      subtitle: chosen ? visibilityText : null,
      leadingIcon: ButleryIcons.camera,
      selected: chosen,
      showCheck: true,
      onTap: onTap,
    );
  }
}
