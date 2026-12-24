import 'package:flutter/material.dart';

import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/services/shopping/shopping_item_suggester.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/press_fill.dart';

/// The suggestions under the name in "Lägg till vara": one row a name, what was
/// typed in bold, and why it is offered at the end of the line (V-164).
class ShoppingSuggestionList extends StatelessWidget {
  const ShoppingSuggestionList({
    required this.suggestions,
    required this.typed,
    required this.onPick,
    super.key,
  });

  final List<ShoppingSuggestion> suggestions;
  final String typed;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    return ButlerySheetCard(
      margin: false,
      rows: [
        for (final suggestion in suggestions) _row(context, suggestion),
      ],
    );
  }

  Widget _row(BuildContext context, ShoppingSuggestion suggestion) {
    final cs = Theme.of(context).colorScheme;
    final l10n = context.l10n;
    final why = switch (suggestion.reason) {
      SuggestionReason.inPantry => l10n.shoppingSuggestionInPantry,
      SuggestionReason.boughtThisWeek => l10n.shoppingSuggestionBoughtThisWeek,
      SuggestionReason.boughtLastWeek => l10n.shoppingSuggestionBoughtLastWeek,
      SuggestionReason.boughtEarlier => l10n.shoppingSuggestionBoughtEarlier,
      null => null,
    };
    return Semantics(
      button: true,
      label: why == null ? suggestion.name : '${suggestion.name}, $why',
      excludeSemantics: true,
      onTap: () => onPick(suggestion.name),
      child: Material(
        type: MaterialType.transparency,
        child: PressFill(
          surface: PressSurface.base,
          child: InkWell(
            key: ValueKey('shopping-suggestion-${suggestion.name}'),
            onTap: () => onPick(suggestion.name),
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: AppDimensions.minTouchTarget,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: AppDimensions.space8,
                ),
                // The reason drops under the name when both do not fit.
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: SizedBox(
                    width: double.infinity,
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: AppDimensions.space12,
                      children: [
                        _name(suggestion.name, cs),
                        if (why != null)
                          Text(
                            why,
                            style: AppTextStyles.captionBase.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _name(String name, ColorScheme cs) {
    final style = AppTextStyles.bodyMedium.copyWith(color: cs.onSurface);
    final query = typed.trim().toLowerCase();
    final lower = name.toLowerCase();
    // The start of the name, else the start of a later word.
    final at = lower.startsWith(query)
        ? 0
        : lower.indexOf(RegExp('\\s${RegExp.escape(query)}')) + 1;
    if (query.isEmpty || (at == 0 && !lower.startsWith(query))) {
      return Text(name, style: style);
    }
    final end = at + query.length;
    return Text.rich(
      TextSpan(
        style: style,
        children: [
          TextSpan(text: name.substring(0, at)),
          TextSpan(
            text: name.substring(at, end),
            style: AppTextStyles.bodyBold.copyWith(color: cs.onSurface),
          ),
          TextSpan(text: name.substring(end)),
        ],
      ),
    );
  }
}
