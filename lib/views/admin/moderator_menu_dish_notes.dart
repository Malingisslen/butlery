import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';

class ModeratorMenuDishNotes extends StatelessWidget {
  final bool? claimedCreatorIsReporter;
  const ModeratorMenuDishNotes({
    required this.claimedCreatorIsReporter,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final muted = AppTextStyles.bodySmall.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    final claimed = claimedCreatorIsReporter;
    return Padding(
      padding: const EdgeInsets.only(top: AppDimensions.space4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l10n.moderatorMenuDishSharerNote, style: muted),
          if (claimed != null)
            Text(
              claimed
                  ? l10n.moderatorMenuDishClaimedReporter
                  : l10n.moderatorMenuDishNotClaimedReporter,
              style: muted,
            ),
        ],
      ),
    );
  }
}
