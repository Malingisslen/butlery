/// Bottom sheet for suggesting alternative recipes on a menu slot vote.

// lib/widgets/menu/suggest_alternative_sheet.dart

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:butlery/widgets/common/layout/butlery_divider.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_header.dart';
import 'package:butlery/widgets/common/search_note_row.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';
import 'package:butlery/widgets/common/search_unclear_text.dart';
import 'package:butlery/widgets/common/list/butlery_item_row.dart';
import 'package:butlery/core/utils/firebase_url_utils.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/butlery_search_box.dart';
import 'package:butlery/widgets/common/layout_components.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';
import 'package:butlery/services/search/recipe_search_matcher.dart';

/// Shows a bottom sheet for selecting recipes to suggest as vote alternatives.
class SuggestAlternativeSheet {
  static Future<Recipe?> show(
    BuildContext context, {
    required List<Recipe> availableRecipes,
    List<String> excludeRecipeIds = const [],
  }) {
    return showButlerySheet<Recipe>(
      context: context,
      builder: (context) => _SheetContent(
        availableRecipes: availableRecipes,
        excludeRecipeIds: excludeRecipeIds,
      ),
    );
  }
}

class _SheetContent extends StatefulWidget {
  final List<Recipe> availableRecipes;
  final List<String> excludeRecipeIds;

  const _SheetContent({
    required this.availableRecipes,
    required this.excludeRecipeIds,
  });

  @override
  State<_SheetContent> createState() => _SheetContentState();
}

class _SheetContentState extends State<_SheetContent> {
  final _searchController = TextEditingController();
  List<Recipe> _filtered = [];
  late final bool _nothingToOffer;

  @override
  void initState() {
    super.initState();
    _filtered = _getFilteredRecipes('');
    _nothingToOffer = _filtered.isEmpty;
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<Recipe> _getFilteredRecipes(String query) {
    final offered = widget.availableRecipes
        .where((r) => !widget.excludeRecipeIds.contains(r.id))
        .toList();
    return RecipeSearchMatcher.filter(offered, query).take(20).toList();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return DraggableScrollableSheet(
      initialChildSize: 0.6,
      maxChildSize: 0.9,
      minChildSize: 0.3,
      expand: false,
      builder: (context, scrollController) {
        return SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: LayoutComponents.valueFor(
                  context: context,
                  mobile: double.infinity,
                  tablet: 600,
                  desktop: 600,
                ),
              ),
              child: Column(
                children: [
                  // Title
                  ButlerySheetHeader(
                    title: context.l10n.menuVoteSuggestAlternative,
                  ),
                  const SizedBox(height: AppDimensions.space8),

                  // Search field
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppDimensions.space16,
                    ),
                    // No dish to offer: the box says so instead of
                    // inviting a search that cannot find anything.
                    child: _nothingToOffer
                        ? const ButlerySearchBox.nothingToSearch()
                        : ButlerySearchBox(
                            controller: _searchController,
                            hintText: context.l10n.commonSearch,
                            onChanged: (query) {
                              setState(
                                () => _filtered = _getFilteredRecipes(query),
                              );
                            },
                          ),
                  ),
                  const SizedBox(height: AppDimensions.space4),

                  SearchNoteRow(_searchController.text),

                  // Recipe list
                  Expanded(
                    child: _filtered.isEmpty
                        ? Center(
                            child: Text(
                              searchUnclearText(
                                    context,
                                    _searchController.text,
                                  ) ??
                                  context.l10n.menuVoteNoAlternatives,
                              style: AppTextStyles.bodyMedium.copyWith(
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          )
                        // The card hugs its hits and scrolls when they are
                        // more than the sheet holds.
                        : Align(
                            alignment: Alignment.topCenter,
                            child: ButlerySheetListCard(
                              child: ListView.separated(
                                shrinkWrap: true,
                                controller: scrollController,
                                itemCount: _filtered.length,
                                separatorBuilder: (_, _) =>
                                    const ButleryDivider(spacing: 1),
                                itemBuilder: (context, index) {
                                  final recipe = _filtered[index];
                                  return ButleryItemRow(
                                    padded: false,
                                    titleMaxLines: 1,
                                    onTap: () => Navigator.pop(context, recipe),
                                    leading: recipe.imageUrls.isNotEmpty
                                        ? ClipRRect(
                                            child: CachedNetworkImage(
                                              imageUrl: recipe.imageUrls.first,
                                              cacheKey:
                                                  FirebaseUrlUtils.stableCacheKey(
                                                    recipe.imageUrls.first,
                                                  ),
                                              width: AppDimensions.avatarSizeM,
                                              height: AppDimensions.avatarSizeM,
                                              fit: BoxFit.cover,
                                            ),
                                          )
                                        : Container(
                                            width: AppDimensions.avatarSizeM,
                                            height: AppDimensions.avatarSizeM,
                                            color: cs.surfaceContainer,
                                            child: ButleryIcon(
                                              ButleryIcons.utensils,
                                              color: cs.onSurfaceVariant,
                                            ),
                                          ),
                                    title: recipe.title,
                                    subtitle: recipe.mealType,
                                  );
                                },
                              ),
                            ),
                          ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
