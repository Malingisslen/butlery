// lib/widgets/recipe/recipe_source_link.dart
//
// "Från ica.se" to the right of the recipe's facts: the way back to the page.
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/borrowed_image.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/butlery_tap_target.dart';
import 'package:butlery/widgets/recipe/recipe_source_card.dart';

class RecipeSourceLink extends StatelessWidget {
  const RecipeSourceLink({
    required this.sourceUrl,
    this.sourceAuthor,
    super.key,
  });

  static const linkKey = ValueKey('recipe-source-open-original');

  /// Must pass `isSafeExternalUrl`; the caller draws plain text otherwise.
  final String sourceUrl;

  /// Read out with the site; the line itself names the site only (R-59).
  final String? sourceAuthor;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final site = sourceSiteName(sourceUrl) ?? sourceUrl;
    final author = sourceAuthor?.trim();
    return ButleryTapTarget(
      key: linkKey,
      tight: true,
      semanticLabel: author != null && author.isNotEmpty
          ? context.l10n.a11yRecipeSourceCardWithAuthor(site, author)
          : context.l10n.a11yRecipeSourceCard(site),
      onTap: () => RecipeSourceCard.launchSourceUrl(
        context,
        sourceUrl,
        inAppBrowser: true,
      ),
      child: ExcludeSemantics(
        child: Text(
          context.l10n.recipeSourceFrom(site),
          style: AppTextStyles.bodyMedium.copyWith(
            color: cs.onSurfaceVariant,
            decoration: TextDecoration.underline,
          ),
        ),
      ),
    );
  }
}
