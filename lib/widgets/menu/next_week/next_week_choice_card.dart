import 'dart:async';

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/menu/next_week_service.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/list/butlery_item_row.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';

/// "Ta med nästa vecka" on top when a day is picked for [recipe]: for the one
/// who does not want to pick. Draws nothing where the recipe cannot be asked
/// for. [onPick] is told true to mark it and false to take the mark back.
class NextWeekChoiceCard extends StatefulWidget {
  const NextWeekChoiceCard({
    required this.recipe,
    required this.onPick,
    super.key,
  });

  final Recipe recipe;
  final ValueChanged<bool> onPick;

  static const Key rowKey = ValueKey('next-week-choice');

  @override
  State<NextWeekChoiceCard> createState() => _NextWeekChoiceCardState();
}

class _NextWeekChoiceCardState extends State<NextWeekChoiceCard> {
  // Null until known, and for a recipe that cannot be asked for.
  bool? _marked;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final service = ServiceLocator.tryGet<NextWeekService>();
    if (service == null || !await service.canMark(widget.recipe)) return;
    final marked = await service.isMarked(widget.recipe);
    if (mounted) setState(() => _marked = marked);
  }

  @override
  Widget build(BuildContext context) {
    final marked = _marked;
    if (marked == null) return const SizedBox.shrink();
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppDimensions.space16),
      child: ButlerySheetCard(
        margin: false,
        rows: [
          ButleryItemRow(
            key: NextWeekChoiceCard.rowKey,
            leadingIcon: marked ? ButleryIcons.check : ButleryIcons.navWeek,
            title: marked ? l10n.nextWeekMarked : l10n.nextWeekAdd,
            subtitle: marked
                ? l10n.nextWeekTapToRemove
                : l10n.nextWeekAppPicksDay,
            onTap: () => widget.onPick(!marked),
          ),
        ],
      ),
    );
  }
}
