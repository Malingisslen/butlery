/// The shared white card for rows in a sheet (U-13).
library;

import 'package:flutter/material.dart';

import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/layout/word_fit.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/widgets/common/layout/butlery_divider.dart';
import 'package:butlery/widgets/common/list/card_row.dart';
import 'package:butlery/widgets/common/surfaces/butlery_card_surface.dart';

class ButlerySheetCard extends StatelessWidget {
  const ButlerySheetCard({required this.rows, this.margin = true, super.key});

  /// Nothing is drawn when there are none.
  final List<Widget> rows;

  /// False where the sheet's own padding already gives the side margin.
  final bool margin;

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: _padding(margin),
      child: ButleryRowGroup(rows: rows, onCard: true),
    );
  }
}

/// The same card around a list that builds its rows lazily or scrolls itself.
class ButlerySheetListCard extends StatelessWidget {
  const ButlerySheetListCard({
    required this.child,
    this.margin = true,
    super.key,
  });

  final Widget child;
  final bool margin;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: _padding(margin),
      child: ButleryCardSurface(
        clipBehavior: Clip.antiAlias,
        child: Material(
          type: MaterialType.transparency,
          child: ButleryRowInset(inset: AppDimensions.space16, child: child),
        ),
      ),
    );
  }
}

/// The rows one picks from in a dialog: a card that hugs a short list and
/// scrolls a long one, with a thin line between the rows. It needs a bounded
/// height: a shrink-wrapping list has no intrinsic one to give a dialog.
class ButleryPickListCard extends StatelessWidget {
  const ButleryPickListCard({
    required this.itemCount,
    required this.itemBuilder,
    super.key,
  });

  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      child: ButlerySheetListCard(
        margin: false,
        child: ListView.separated(
          shrinkWrap: true,
          itemCount: itemCount,
          separatorBuilder: (_, _) => const ButleryDivider(spacing: 1),
          itemBuilder: itemBuilder,
        ),
      ),
    );
  }
}

/// A list or a menu to pick: a glyph tile, its name, an optional note and a
/// line of facts.
class ButleryPickRow extends StatelessWidget {
  const ButleryPickRow({
    required this.icon,
    required this.title,
    required this.facts,
    required this.onTap,
    this.note,
    super.key,
  });

  final IconData icon;
  final String title;
  final String facts;
  final VoidCallback onTap;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ListTile(
      // The card under the rows is the surface.
      tileColor: Colors.transparent,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: AppDimensions.space16,
        vertical: AppDimensions.space12,
      ),
      // The words come before the thumbnail where the row is tight.
      leading: dropsRowThumbnail(context)
          ? null
          : Container(
              width: AppDimensions.iconSizeXl,
              height: AppDimensions.iconSizeXl,
              decoration: BoxDecoration(
                color: cs.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(
                  AppDimensions.radiusControl,
                ),
              ),
              child: ButleryIcon(
                icon,
                color: cs.onSurface,
                size: AppDimensions.iconSizeM,
              ),
            ),
      title: WholeWordText(
        title,
        style: AppTextStyles.titleMedium,
        maxLines: isLargeText(context) ? 2 : 1,
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (note != null && note!.isNotEmpty)
            Text(
              note!,
              style: AppTextStyles.bodySmall,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          const SizedBox(height: AppDimensions.space4),
          Text(
            facts,
            style: AppTextStyles.labelMedium.copyWith(color: cs.onSurface),
          ),
        ],
      ),
      trailing: const ButleryChevron(),
      onTap: onTap,
    );
  }
}

EdgeInsets _padding(bool margin) => EdgeInsets.symmetric(
  horizontal: margin ? AppDimensions.space16 : 0,
  vertical: AppDimensions.space4,
);
