/// The sheet an empty lunch or dinner place opens: say what you want, take one
/// of three suggestions, or go on to the lunchbox or the full recipe search.
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/search/recipe_search_matcher.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/input/styled_input.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/indicators/plate_line.dart';
import 'package:butlery/widgets/common/list/butlery_item_row.dart';
import 'package:butlery/widgets/common/recipe_thumb.dart';

enum EmptyCellAction { lunchbox, search }

class EmptyCellResult {
  const EmptyCellResult.action(EmptyCellAction this.action) : pick = null;
  const EmptyCellResult.pick(Recipe this.pick) : action = null;

  final EmptyCellAction? action;
  final Recipe? pick;
}

/// Words that carry no recipe in a wish like "något snabbt med fisk".
const _fillerWords = {
  'något',
  'nåt',
  'nånting',
  'med',
  'och',
  'som',
  'en',
  'ett',
  'till',
  'vill',
  'ha',
  'jag',
  'på',
  'av',
  'i',
};

/// The pool's dishes that match the wish, the ones matching most words first.
/// Deterministic on purpose: a wish here is a search, so it costs no model call.
List<Recipe> rankByWish(List<Recipe> pool, String wish) {
  final words = [
    for (final w in RecipeSearchMatcher.queryWords(wish))
      if (!_fillerWords.contains(w)) w,
  ];
  if (words.isEmpty) return const [];
  final scored = <(Recipe, int)>[];
  for (final recipe in pool) {
    final hits = words.where((w) => RecipeSearchMatcher.matches(recipe, w));
    if (hits.isNotEmpty) scored.add((recipe, hits.length));
  }
  scored.sort((a, b) => b.$2.compareTo(a.$2));
  return [for (final s in scored) s.$1];
}

class FreePlaceSheet extends StatefulWidget {
  const FreePlaceSheet({
    super.key,
    required this.title,
    required this.subtitle,
    required this.showLunchbox,
    required this.loadPool,
    required this.defaultPicks,
  });

  final String title;
  final String subtitle;
  final bool showLunchbox;
  final Future<List<Recipe>> Function() loadPool;

  /// The three suggestions shown before a wish is typed.
  final List<Recipe> Function(List<Recipe> pool) defaultPicks;

  @override
  State<FreePlaceSheet> createState() => _FreePlaceSheetState();
}

class _FreePlaceSheetState extends State<FreePlaceSheet> {
  final _wish = TextEditingController();
  List<Recipe>? _pool;
  List<Recipe> _shown = const [];
  bool _wishMissed = false;

  @override
  void initState() {
    super.initState();
    widget
        .loadPool()
        .then((pool) {
          if (!mounted) return;
          setState(() {
            _pool = pool;
            _shown = widget.defaultPicks(pool);
          });
        })
        .catchError((Object _) {
          // No pool means no suggestions; search and lunchbox still work.
          if (mounted) setState(() => _pool = const []);
        });
  }

  @override
  void dispose() {
    _wish.dispose();
    super.dispose();
  }

  void _submit(String text) {
    final pool = _pool;
    if (pool == null) return;
    if (text.trim().isEmpty) {
      setState(() {
        _wishMissed = false;
        _shown = widget.defaultPicks(pool);
      });
      return;
    }
    final matches = rankByWish(pool, text);
    setState(() {
      _wishMissed = matches.isEmpty;
      _shown = matches.isEmpty
          ? widget.defaultPicks(pool)
          : matches.take(3).toList();
    });
  }

  void _close(EmptyCellResult result) => Navigator.of(context).pop(result);

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.all(AppDimensions.space16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.title,
                    style: AppTextStyles.titleSmall.copyWith(
                      color: cs.onSurface,
                    ),
                  ),
                  Text(
                    widget.subtitle,
                    style: AppTextStyles.bodySmall.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppDimensions.space16,
              ),
              child: StyledInput(
                key: const ValueKey('empty-cell-wish'),
                controller: _wish,
                hint: l10n.weeklyMealEmptyWish,
                textInputAction: TextInputAction.search,
                onSubmitted: _submit,
              ),
            ),
            if (_wishMissed)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppDimensions.space16,
                  AppDimensions.space8,
                  AppDimensions.space16,
                  0,
                ),
                child: Text(
                  l10n.weeklyMealEmptyWishMissed,
                  style: AppTextStyles.bodySmall.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ),
            const SizedBox(height: AppDimensions.space8),
            if (_pool == null)
              const SizedBox(height: 48, child: Center(child: PlateLine()))
            else
              for (final recipe in _shown)
                ButleryItemRow(
                  key: ValueKey('empty-cell-pick-${recipe.id}'),
                  leading: RecipeThumb(imageUrl: recipe.primaryImageUrl),
                  title: recipe.title,
                  subtitle: recipe.timeMinutes == null
                      ? null
                      : l10n.weeklyMealSheetMinutes(recipe.timeMinutes!),
                  onTap: () => _close(EmptyCellResult.pick(recipe)),
                ),
            if (widget.showLunchbox)
              ButleryItemRow(
                leading: ButleryIcon(
                  ButleryIcons.utensils,
                  color: cs.secondary,
                ),
                title: l10n.weeklyMealEmptyLunchbox,
                onTap: () => _close(
                  const EmptyCellResult.action(EmptyCellAction.lunchbox),
                ),
              ),
            ButleryItemRow(
              leading: ButleryIcon(ButleryIcons.search, color: cs.secondary),
              title: l10n.weeklyMealSheetSearchAll,
              onTap: () =>
                  _close(const EmptyCellResult.action(EmptyCellAction.search)),
            ),
          ],
        ),
      ),
    );
  }
}
