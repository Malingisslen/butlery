import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/utils/text/swedish_genitive.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';

/// "Malins recept", for a recipe the user is invited to (BUT-2660).
String invitedOwnerLabel(AppLocalizations l10n, String ownerName) {
  final trimmed = ownerName.trim();
  final name = trimmed.isEmpty ? l10n.listInvitationUnknownSender : trimmed;
  return l10n.recipeInvitedOwner(swedishGenitive(name), name);
}

/// Whose recipe an invited one is, under its title on a card and on its page.
class InvitedOwnerLine extends StatelessWidget {
  const InvitedOwnerLine({required this.ownerName, super.key});

  final String ownerName;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ButleryIcon(
          ButleryIcons.user,
          size: AppDimensions.ratingStarSize,
          color: cs.onSurfaceVariant,
        ),
        const SizedBox(width: AppDimensions.space4),
        Flexible(
          child: Text(
            invitedOwnerLabel(context.l10n, ownerName),
            style: AppTextStyles.captionText.copyWith(
              color: cs.onSurfaceVariant,
            ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}
