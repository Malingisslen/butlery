// lib/widgets/common/search_filter/filters_panel_widget.dart

import 'package:flutter/material.dart';
import 'package:butlery/models/tagging/personal_tag.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/theme/app_shadows.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/search_filter/filter_models.dart';
import 'package:butlery/widgets/common/search_filter/filter_chips_widget.dart';
import 'package:butlery/widgets/common/search_filter/personal_tag_filter_chips.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/theme/app_motion.dart';
import 'package:butlery/core/utils/reduced_motion.dart';

/// Animated filters panel with all filter groups
class FiltersPanelWidget extends StatelessWidget {
  final bool showFilters;
  final Set<String> activeTimeFilters;
  final Set<String> activeMealTypeFilters;
  final Set<String> activeRatingFilters;
  final Set<String> activeAllergenFilters;
  final Set<String> activeDietaryFilters;
  final Function(String) onTimeFilterToggle;
  final Function(String) onMealTypeFilterToggle;
  final Function(String) onRatingFilterToggle;
  final Function(String)? onAllergenFilterToggle;
  final Function(String)? onDietaryFilterToggle;

  /// BUT-987: deep-link to the combined allergen/dietary preferences screen,
  /// surfaced contextually under the allergen + dietary filter groups.
  final VoidCallback? onManageFoodPreferences;

  final bool hasActiveFilters;
  final VoidCallback? onClearAllFilters;

  /// Personal tags available for filtering.
  final List<PersonalTag>? personalTagIds;

  /// Currently selected personal tag IDs.
  final Set<String>? activePersonalTagFilters;

  /// Currently excluded personal tag IDs.
  final Set<String>? excludedPersonalTagFilters;

  /// Callback when a personal tag is toggled.
  final Function(String)? onPersonalTagFilterToggle;

  /// Callback when an exclude personal tag is toggled.
  final Function(String)? onExcludedPersonalTagFilterToggle;

  /// Callback to navigate to personal tag management.
  final VoidCallback? onManagePersonalTags;

  /// Whether the personal tags are still being read.
  final bool personalTagsLoading;

  /// False when a surrounding list already scrolls the panel (Mina recept),
  /// so the panel takes its full height instead of a second scroll area.
  final bool scrollsInternally;

  const FiltersPanelWidget({
    super.key,
    required this.showFilters,
    required this.activeTimeFilters,
    required this.activeMealTypeFilters,
    required this.activeRatingFilters,
    this.activeAllergenFilters = const {},
    this.activeDietaryFilters = const {},
    required this.onTimeFilterToggle,
    required this.onMealTypeFilterToggle,
    required this.onRatingFilterToggle,
    this.onAllergenFilterToggle,
    this.onDietaryFilterToggle,
    this.onManageFoodPreferences,
    required this.hasActiveFilters,
    this.onClearAllFilters,
    this.personalTagIds,
    this.activePersonalTagFilters,
    this.excludedPersonalTagFilters,
    this.onPersonalTagFilterToggle,
    this.onExcludedPersonalTagFilterToggle,
    this.onManagePersonalTags,
    this.personalTagsLoading = false,
    this.scrollsInternally = true,
  });

  @override
  Widget build(BuildContext context) {
    // Calculate max height based on screen size (leave room for header, search, nav)
    final screenHeight = MediaQuery.of(context).size.height;
    final maxFilterHeight = screenHeight * 0.5; // Max 50% of screen height

    return AnimatedSize(
      duration: AppMotion.micro.respectingMotion(context),
      curve: Curves.easeInOut,
      child: showFilters
          ? DecoratedBox(
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surface,
                boxShadow: AppShadows.subtle(context),
              ),
              child: _wrap(
                maxFilterHeight,
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Time filters
                    FilterChipsWidget(
                      title: context.l10n.filterCookingTime,
                      options: RecipeFilters.timeFilters(context),
                      activeFilters: activeTimeFilters,
                      onToggle: onTimeFilterToggle,
                    ),

                    // Meal type filters
                    FilterChipsWidget(
                      title: context.l10n.filterMealType,
                      options: RecipeFilters.mealTypeFilters(context),
                      activeFilters: activeMealTypeFilters,
                      onToggle: onMealTypeFilterToggle,
                    ),

                    // Rating filters
                    FilterChipsWidget(
                      title: context.l10n.filterRating,
                      options: RecipeFilters.ratingFilters,
                      activeFilters: activeRatingFilters,
                      onToggle: onRatingFilterToggle,
                    ),

                    // Allergen-free filters (all EU-14 + extras)
                    if (onAllergenFilterToggle != null)
                      FilterChipsWidget(
                        title: context.l10n.filterAllergenFree,
                        options: RecipeFilters.allAllergenFreeFilters(
                          context,
                        ),
                        activeFilters: activeAllergenFilters,
                        onToggle: onAllergenFilterToggle!,
                      ),

                    // Dietary filters
                    if (onDietaryFilterToggle != null)
                      FilterChipsWidget(
                        title: context.l10n.filterDietary,
                        options: RecipeFilters.dietaryFilters(context),
                        activeFilters: activeDietaryFilters,
                        onToggle: onDietaryFilterToggle!,
                      ),

                    // BUT-987: contextual deep-link to the allergen/dietary
                    // preferences screen, so users can edit what the filters
                    // above (and card display + ranking) key off of.
                    if (onManageFoodPreferences != null)
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppDimensions.space8,
                        ),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton.icon(
                            onPressed: onManageFoodPreferences,
                            icon: const ButleryIcon(
                              ButleryIcons.filter,
                              size: AppDimensions.iconSizeM,
                            ),
                            label: Text(
                              context.l10n.filterManageFoodPrefs,
                              style: AppTextStyles.labelLarge,
                            ),
                          ),
                        ),
                      ),

                    // Personal tags filters
                    if (onPersonalTagFilterToggle != null)
                      PersonalTagFilterChipsWidget(
                        tags: personalTagIds ?? [],
                        selectedTagIds: activePersonalTagFilters ?? {},
                        excludedTagIds: excludedPersonalTagFilters ?? {},
                        onToggle: onPersonalTagFilterToggle!,
                        onExcludeToggle: onExcludedPersonalTagFilterToggle,
                        onManageTags: onManagePersonalTags,
                        isLoading: personalTagsLoading,
                      ),

                    // Clear all filters button
                    if (hasActiveFilters && onClearAllFilters != null) ...[
                      const SizedBox(height: AppDimensions.space8),
                      Center(
                        child: TextButton.icon(
                          onPressed: onClearAllFilters,
                          icon: const ButleryIcon(
                            ButleryIcons.listX,
                            size: AppDimensions.iconSizeM,
                          ),
                          label: Text(
                            context.l10n.filterClearAll,
                            style: AppTextStyles.labelLarge,
                          ),
                          style: TextButton.styleFrom(
                            foregroundColor: Theme.of(
                              context,
                            ).colorScheme.error,
                          ),
                        ),
                      ),
                    ],

                    const SizedBox(height: AppDimensions.space8),
                  ],
                ),
              ),
            )
          : const SizedBox.shrink(),
    );
  }

  Widget _wrap(double maxHeight, Widget content) {
    if (!scrollsInternally) return content;
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: SingleChildScrollView(child: content),
    );
  }
}
