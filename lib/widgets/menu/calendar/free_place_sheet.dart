/// The sheet an empty lunch or dinner place opens: say what you want, take one
/// of three suggestions, or go on to the lunchbox or the full recipe search.
library;

import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';
import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/search/recipe_search_matcher.dart';
import 'package:butlery/services/search/typed_wish.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/input/styled_input.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/indicators/plate_line.dart';
import 'package:butlery/widgets/common/list/butlery_item_row.dart';
import 'package:butlery/widgets/common/recipe_thumb.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_header.dart';

enum EmptyCellAction { lunchbox, search }

class EmptyCellResult {
  const EmptyCellResult.action(EmptyCellAction this.action) : pick = null;
  const EmptyCellResult.pick(Recipe this.pick) : action = null;

  final EmptyCellAction? action;
  final Recipe? pick;
}

/// The pool's dishes that match the words of a wish, the ones matching most
/// first. Deterministic on purpose: a wish here is a search, so it costs no
/// model call.
List<Recipe> rankByWords(List<Recipe> pool, List<String> words) {
  final scored = <(Recipe, int)>[];
  for (final recipe in pool) {
    final hits = words.where((w) => RecipeSearchMatcher.matches(recipe, w));
    if (hits.isNotEmpty) scored.add((recipe, hits.length));
  }
  if (scored.isEmpty) {
    // This sheet has no row that says which words were left out, so only a
    // corrected slip counts here.
    final query = words.join(' ');
    final near = RecipeSearchMatcher.filter(pool, query);
    final skipped = RecipeSearchMatcher.noteFor(query)?.skipped ?? const [];
    return words.isEmpty || skipped.isNotEmpty ? const [] : near;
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
    required this.picks,
    required this.readWish,
    this.emptyText,
    this.failedText,
  });

  /// Said when the pool, which it is given, holds no suggestion; null says
  /// nothing.
  final String Function(List<Recipe> pool)? emptyText;

  /// Said with "Försök igen" when the pool cannot be read, instead of an
  /// empty list; null leaves the list empty.
  final String? failedText;

  final String title;
  final String subtitle;
  final bool showLunchbox;
  final Future<List<Recipe>> Function() loadPool;

  /// Three suggestions out of the pool. [typed] is true when the pool holds
  /// only what the person's own words ask for.
  final List<Recipe> Function(List<Recipe> pool, {bool typed}) picks;

  final TypedWish Function(String text) readWish;

  @override
  State<FreePlaceSheet> createState() => _FreePlaceSheetState();
}

class _FreePlaceSheetState extends State<FreePlaceSheet> {
  final _wish = TextEditingController();
  List<Recipe>? _pool;
  List<Recipe> _shown = const [];
  String? _notice;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    widget
        .loadPool()
        .then((pool) {
          if (!mounted) return;
          setState(() {
            _pool = pool;
            _shown = widget.picks(pool);
          });
        })
        .catchError((Object _) {
          // No pool means no suggestions; search and lunchbox still work.
          if (!mounted) return;
          setState(() {
            _pool = const [];
            _failed = widget.failedText != null;
          });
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
    final (shown, notice) = _answer(pool, text);
    setState(() {
      _shown = shown;
      _notice = notice;
    });
  }

  (List<Recipe>, String?) _answer(List<Recipe> pool, String text) {
    if (text.trim().isEmpty) return (widget.picks(pool), null);
    final l10n = context.l10n;
    final wish = widget.readWish(text);
    final unclear = wish.unclear;
    // An allergy word is never guessed at: no dish until it is understood.
    if (unclear != null) {
      return (const [], l10n.weeklyMealEmptyWishUnclear(unclear));
    }
    final allowed = wish.hasDemands ? pool.where(wish.allows).toList() : pool;
    if (allowed.isEmpty) return (const [], l10n.weeklyMealEmptyWishNone);
    final matches = rankByWords(allowed, wish.words);
    if (matches.isNotEmpty) return (matches.take(3).toList(), null);
    final others = widget.picks(allowed, typed: wish.hasDemands);
    if (others.isEmpty) return (const [], l10n.weeklyMealEmptyWishNone);
    final met = wish.words.isEmpty && wish.hasDemands;
    return (others, met ? null : l10n.weeklyMealEmptyWishMissed);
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
            ButlerySheetHeader(title: widget.title, subtitle: widget.subtitle),
            const SizedBox(height: AppDimensions.space8),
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
            if (_failed)
              ButlerySheetCard(
                rows: [
                  ButleryItemRow(
                    leadingIcon: ButleryIcons.refreshCw,
                    title: widget.failedText!,
                    subtitle: l10n.commonRetry,
                    onTap: () {
                      setState(() {
                        _failed = false;
                        _pool = null;
                      });
                      _load();
                    },
                  ),
                ],
              )
            else if (_pool != null &&
                _shown.isEmpty &&
                _notice == null &&
                widget.emptyText != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppDimensions.space16,
                  AppDimensions.space8,
                  AppDimensions.space16,
                  0,
                ),
                child: Text(
                  widget.emptyText!(_pool!),
                  style: AppTextStyles.captionBase.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ),
            if (_notice case final notice?)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppDimensions.space16,
                  AppDimensions.space8,
                  AppDimensions.space16,
                  0,
                ),
                child: Text(
                  notice,
                  style: AppTextStyles.captionBase.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ),
            const SizedBox(height: AppDimensions.space8),
            if (_pool == null)
              const SizedBox(height: 48, child: Center(child: PlateLine())),
            ButlerySheetCard(
              rows: [
                if (_pool != null)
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
                    leadingIcon: ButleryIcons.utensils,
                    title: l10n.weeklyMealEmptyLunchbox,
                    onTap: () => _close(
                      const EmptyCellResult.action(EmptyCellAction.lunchbox),
                    ),
                  ),
                ButleryItemRow(
                  leadingIcon: ButleryIcons.search,
                  title: l10n.weeklyMealSheetSearchAll,
                  onTap: () => _close(
                    const EmptyCellResult.action(EmptyCellAction.search),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
