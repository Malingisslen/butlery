// lib/widgets/recipe/recipe_personal_tags_row.dart
//
// The "Egna taggar" block of "Om receptet": the person's own tags sit next to
// the recipe's ordinary tags in the sheet (Malin 2026-12-21).
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/services/tagging/personal_tag_service.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/surfaces/butlery_outlined_box.dart';

/// The person's own tags on a recipe as pills. Resolves the names itself and
/// draws nothing while they load, or when none resolve.
class RecipePersonalTagsRow extends StatefulWidget {
  const RecipePersonalTagsRow({required this.tagIds, super.key});

  final List<String> tagIds;

  @override
  State<RecipePersonalTagsRow> createState() => _RecipePersonalTagsRowState();
}

class _RecipePersonalTagsRowState extends State<RecipePersonalTagsRow> {
  List<String> _names = const [];

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  @override
  void didUpdateWidget(RecipePersonalTagsRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tagIds.join(',') != widget.tagIds.join(',')) _resolve();
  }

  Future<void> _resolve() async {
    if (widget.tagIds.isEmpty) return;
    try {
      final service = ServiceLocator.get<PersonalTagService>();
      final tags = await service.getTagsByIds(widget.tagIds);
      if (!mounted) return;
      final nameOf = {for (final t in tags) t.id: t.name};
      setState(() {
        _names = [
          for (final id in widget.tagIds)
            if (nameOf.containsKey(id)) nameOf[id]!,
        ];
      });
    } catch (_) {
      // Non-critical: the block stays hidden when the names cannot be read.
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_names.isEmpty) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(context.l10n.recipePersonalTags, style: AppTextStyles.titleMedium),
        const SizedBox(height: AppDimensions.space4),
        Wrap(
          spacing: AppDimensions.space4,
          runSpacing: AppDimensions.space4,
          children: _names
              .map(
                (name) => ButleryOutlinedBox(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppDimensions.space12,
                    vertical: AppDimensions.space4,
                  ),
                  color: cs.surface,
                  radius: AppDimensions.radiusPill,
                  borderColor: cs.outlineVariant,
                  borderWidth: AppDimensions.borderWidthStandard,
                  child: Text(
                    name,
                    style: AppTextStyles.labelMedium.copyWith(
                      color: cs.onSurface,
                    ),
                  ),
                ),
              )
              .toList(),
        ),
      ],
    );
  }
}
