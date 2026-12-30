import 'package:flutter/material.dart';

import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/feedback/inline_error.dart';
import 'package:butlery/widgets/common/indicators/plate_line.dart';
import 'package:butlery/widgets/common/layout/butlery_divider.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_header.dart';
import 'package:butlery/models/cooking/ingredient_substitution.dart';
import 'package:butlery/models/menu/guest_needs.dart';
import 'package:butlery/services/cooking/substitution_suggestion_service.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';

/// Bottom sheet displaying substitution options for an ingredient on the
/// recipe detail page. Read-only — tapping a row does not mutate the recipe
/// (the cooking-mode sheet in `lib/widgets/cooking/substitution_bottom_sheet.dart`
/// owns the "replace in recipe" flow).
class IngredientSubstitutionSheet extends StatefulWidget {
  final String ingredientName;

  /// Party guest needs on the dish being viewed, so substitutes never break
  /// what a guest cannot eat (BUT-2785).
  final GuestNeeds? guestNeeds;

  const IngredientSubstitutionSheet({
    super.key,
    required this.ingredientName,
    this.guestNeeds,
  });

  @override
  State<IngredientSubstitutionSheet> createState() =>
      _IngredientSubstitutionSheetState();
}

class _IngredientSubstitutionSheetState
    extends State<IngredientSubstitutionSheet> {
  late Future<List<IngredientSubstitution>> _future;

  Future<List<IngredientSubstitution>> _load() {
    final service = ServiceLocator.get<SubstitutionSuggestionService>();
    final guestKeys = widget.guestNeeds?.keys ?? const <String>{};
    if (guestKeys.isNotEmpty) {
      return service.suggestForAvoided(
        widget.ingredientName,
        guestNeeds: guestKeys,
      );
    }
    return service.suggestFor(widget.ingredientName);
  }

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ButlerySheetHeader(
            title: widget.ingredientName,
            leading: const ButleryIcon(
              ButleryIcons.swapHorizontal,
              size: AppDimensions.iconSizeL,
            ),
          ),
          const ButleryDivider(spacing: 1),
          FutureBuilder<List<IngredientSubstitution>>(
            future: _future,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return Padding(
                  padding: const EdgeInsets.all(AppDimensions.space32),
                  child: PlateLine(
                    semanticLabel: context.l10n.loadingSubstitutions,
                  ),
                );
              }

              if (snapshot.hasError) {
                return Padding(
                  padding: const EdgeInsets.all(AppDimensions.space16),
                  child: InlineError(
                    what: context.l10n.substitutionLoadFailed,
                    actionLabel: context.l10n.commonRetry,
                    onAction: () => setState(() {
                      _future = _load();
                    }),
                  ),
                );
              }

              final options = snapshot.data ?? const [];
              if (options.isEmpty) {
                return _buildEmptyState(context);
              }

              return _buildOptionsList(context, options);
            },
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Padding(
      padding: const EdgeInsets.all(AppDimensions.space32),
      child: Center(
        child: Text(
          context.l10n.substitutionEmptyState,
          style: AppTextStyles.bodyMedium.copyWith(
            color: cs.onSurfaceVariant,
            fontStyle: FontStyle.italic,
          ),
        ),
      ),
    );
  }

  Widget _buildOptionsList(
    BuildContext context,
    List<IngredientSubstitution> options,
  ) {
    return Flexible(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppDimensions.space8),
        child: ButlerySheetListCard(
          child: ListView.separated(
            shrinkWrap: true,
            padding: EdgeInsets.zero,
            itemCount: options.length,
            separatorBuilder: (_, __) => const ButleryDivider(
              spacing: 1,
              indent: AppDimensions.space16,
              endIndent: AppDimensions.space16,
            ),
            itemBuilder: (context, index) =>
                _buildOptionRow(context, options[index]),
          ),
        ),
      ),
    );
  }

  Widget _buildOptionRow(
    BuildContext context,
    IngredientSubstitution option,
  ) {
    final cs = Theme.of(context).colorScheme;

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppDimensions.space16,
        vertical: AppDimensions.space12,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  option.name,
                  style: AppTextStyles.bodyBold.copyWith(
                    color: cs.onSurface,
                  ),
                ),
              ),
              const SizedBox(width: AppDimensions.space8),
              Container(
                padding: AppDimensions.badgePadding,
                decoration: BoxDecoration(
                  color: cs.surface,
                  border: Border.all(color: cs.outlineVariant),
                ),
                child: Text(
                  _formatRatio(option.ratio),
                  style: AppTextStyles.labelMedium.copyWith(
                    color: cs.onSurface,
                  ),
                ),
              ),
            ],
          ),
          if (option.context != null && option.context!.isNotEmpty) ...[
            const SizedBox(height: AppDimensions.space4),
            Text(
              option.context!,
              style: AppTextStyles.bodySmall.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }

  // Matches the cooking-mode ratio badge formatting (see _RatioBadge in
  // substitution_bottom_sheet.dart) so both entry points render the same way.
  String _formatRatio(double ratio) =>
      ratio == 1.0 ? '1:1' : '${(ratio * 100).round()}%';
}
