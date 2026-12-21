import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/layout/butlery_page_body.dart';
import 'package:butlery/widgets/common/layout/word_fit.dart';

/// The four figures at the top of Min samling, in one row at normal text size.
class StatTiles extends StatelessWidget {
  const StatTiles({
    required this.totalRecipes,
    required this.favorites,
    required this.recentlyCooked,
    required this.withImages,
    super.key,
  });

  final int totalRecipes;
  final int favorites;
  final int recentlyCooked;
  final int withImages;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tiles = [
      (totalRecipes, l10n.statsTotalRecipes),
      (favorites, l10n.statsFavorites),
      (recentlyCooked, l10n.statsRecentlyCooked),
      (withImages, l10n.statsWithImages),
    ];
    return Padding(
      padding: ButleryPageBody.margin(
        context,
        top: AppDimensions.space16,
        bottom: AppDimensions.space8,
      ),
      child: _rows(context, tiles),
    );
  }

  /// Large text makes the labels wider than a quarter of the page, so the
  /// figures pair up instead of breaking words.
  Widget _rows(BuildContext context, List<(int, String)> tiles) {
    final large = isLargeText(context);
    final perRow = large ? 2 : tiles.length;
    return Column(
      children: [
        for (var start = 0; start < tiles.length; start += perRow) ...[
          if (start > 0) const SizedBox(height: AppDimensions.space8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final tile in tiles.skip(start).take(perRow))
                Expanded(
                  child: Padding(
                    padding: const EdgeInsetsDirectional.only(
                      end: AppDimensions.space8,
                    ),
                    child: _StatTile(value: tile.$1, label: tile.$2),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({required this.value, required this.label});

  final int value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Semantics(
      container: true,
      label: '$label $value',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$value',
            style: AppTextStyles.headlineBold.copyWith(
              color: cs.onSurface,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: AppDimensions.space4),
          Text(
            label,
            style: AppTextStyles.bodySmall.copyWith(
              color: cs.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
