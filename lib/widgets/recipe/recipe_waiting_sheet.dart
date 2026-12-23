// lib/widgets/recipe/recipe_waiting_sheet.dart
//
// "Väntar på dig": the rows behind the recipe page's notice row. The sheet only
// draws and forwards taps; what each row does lives with the host that owns the
// data, so a row never decides on its own what "Se" means.
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/buttons/butlery_close_button.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';

/// One thing that waits: its sentence, the action that opens it and, for a
/// request that can be turned down, a dismiss.
class RecipeWaitingItem {
  const RecipeWaitingItem({
    required this.key,
    required this.text,
    required this.actionLabel,
    required this.onAction,
    this.dismissLabel,
    this.onDismiss,
  });

  /// The row's key; the action button is `ValueKey('<key>.action')` and the
  /// dismiss `ValueKey('<key>.dismiss')`.
  final String key;
  final String text;
  final String actionLabel;
  final VoidCallback onAction;
  final String? dismissLabel;
  final VoidCallback? onDismiss;
}

class RecipeWaitingSheet extends StatelessWidget {
  const RecipeWaitingSheet({super.key, required this.items});

  final List<RecipeWaitingItem> items;

  static const titleKey = ValueKey('recipeWaiting.sheetTitle');

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        AppDimensions.space16,
        0,
        AppDimensions.space16,
        AppDimensions.space16,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              context.l10n.recipeWaitingSheetTitle,
              key: titleKey,
              style: AppTextStyles.titleLarge.copyWith(color: cs.onSurface),
            ),
          ),
          const SizedBox(height: AppDimensions.space8),
          ButlerySheetCard(
            margin: false,
            rows: [
              for (final item in items)
                ConstrainedBox(
                  key: ValueKey(item.key),
                  constraints: const BoxConstraints(
                    minHeight: AppDimensions.minTouchTarget,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: AppDimensions.space8,
                          ),
                          child: Text(
                            item.text,
                            style: AppTextStyles.bodyMedium.copyWith(
                              color: cs.onSurface,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: AppDimensions.space8),
                      ButleryTextButton(
                        key: ValueKey('${item.key}.action'),
                        onPressed: item.onAction,
                        label: item.actionLabel,
                      ),
                      if (item.onDismiss != null)
                        ButleryCloseButton(
                          key: ValueKey('${item.key}.dismiss'),
                          onPressed: item.onDismiss,
                          semanticLabel:
                              item.dismissLabel ?? context.l10n.commonClose,
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
