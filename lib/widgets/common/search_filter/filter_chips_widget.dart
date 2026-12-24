// lib/widgets/common/search_filter/filter_chips_widget.dart

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/search_filter/filter_models.dart';
import 'package:butlery/widgets/common/butlery_control_focus.dart';
import 'package:butlery/widgets/common/press_fill.dart';

/// Filter chips component for displaying filterable options
class FilterChipsWidget extends StatelessWidget {
  final String title;
  final List<FilterOption> options;
  final Set<String> activeFilters;
  final Function(String) onToggle;

  const FilterChipsWidget({
    super.key,
    required this.title,
    required this.options,
    required this.activeFilters,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppDimensions.space12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: AppDimensions.space8),
          Text(
            title,
            style: AppTextStyles.headlineSmall.copyWith(
              fontSize: AppTextStyles.bodyLarge.fontSize,
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
          const SizedBox(height: AppDimensions.space4),
          Wrap(
            spacing: AppDimensions.space4,
            runSpacing: AppDimensions.space4,
            children: options.map((option) {
              final isSelected = activeFilters.contains(option.id);

              return Semantics(
                label: context.l10n.a11yFilterTag(
                  option.trailingIcon != null
                      ? '$title ${option.label}'
                      : option.label,
                ),
                selected: isSelected,
                button: true,
                // The shared grip: ring around the chip's 48 dp target and
                // no saffron focus tint.
                child: ButleryControlFocus(
                  borderRadius: BorderRadius.circular(
                    AppDimensions.radiusPill,
                  ),
                  child: PressFill(
                    surface: isSelected
                        ? PressSurface.ink
                        : PressSurface.raised,
                    child: FilterChip(
                      label: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (option.icon != null) ...[
                            ButleryIcon(option.icon),
                            const SizedBox(height: AppDimensions.space4),
                          ],
                          Text(option.label),
                          if (option.trailingIcon != null) ...[
                            const SizedBox(width: AppDimensions.space4),
                            ButleryIcon(
                              option.trailingIcon,
                              size: AppDimensions.iconSize14,
                              color: context.modeColors.starGold,
                            ),
                          ],
                        ],
                      ),
                      selected: isSelected,
                      onSelected: (_) => onToggle(option.id),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }
}
