/// "Anpassa": the ready-made swaps of a dish and "Välj själv" (BUT-2488).
/// Makes nothing itself: the chosen rows go to [AdaptCards.onUse].
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/services/cooking/dish_adaptations.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/utils/text/ingredient_swap.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/menu/adapt_dish_viewmodel.dart';
import 'package:butlery/widgets/common/indicators/plate_line.dart';
import 'package:butlery/widgets/common/list/butlery_chevron.dart';
import 'package:butlery/widgets/common/list/butlery_item_row.dart';
import 'package:butlery/widgets/common/list/butlery_radio_row.dart';
import 'package:butlery/widgets/common/list/card_row.dart';
import 'package:butlery/widgets/common/section_heading.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';
import 'package:butlery/widgets/menu/adapt/adapt_labels.dart';
import 'package:butlery/widgets/menu/adapt/adapt_own_rows.dart';
import 'package:butlery/widgets/menu/adapt/adapt_portion_choice.dart';

typedef UseSwaps =
    void Function(
      Map<int, String> swaps,
      Set<int> back, {
      Map<int, Set<String>>? portionFor,
    });

class AdaptCards extends StatefulWidget {
  const AdaptCards({
    required this.vm,
    required this.onUse,
    this.margin = true,
    this.onSaveOwn,
    this.emptyText,
    super.key,
  });

  final AdaptDishViewModel vm;
  final UseSwaps onUse;

  /// Adds "Spara som eget recept" for what is picked.
  final void Function(Map<int, String> swaps)? onSaveOwn;

  /// Said where there is nothing to swap; null draws nothing.
  final String? emptyText;

  /// False where the sheet already draws the side margin.
  final bool margin;

  @override
  State<AdaptCards> createState() => _AdaptCardsState();
}

class _AdaptCardsState extends State<AdaptCards> {
  AdaptationCard? _open;
  bool _ownOpen = false;
  bool _more = false;

  AdaptDishViewModel get _vm => widget.vm;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _vm,
      builder: (context, _) {
        final l10n = context.l10n;
        final side = widget.margin ? AppDimensions.space16 : 0.0;
        final quiet = AppTextStyles.captionBase.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        );
        if (_vm.failed) {
          return Padding(
            padding: EdgeInsets.symmetric(
              horizontal: side,
              vertical: AppDimensions.space4,
            ),
            child: Text(l10n.adaptFailed, style: quiet),
          );
        }
        final body = _body(context);
        if (body.isEmpty) {
          final empty = widget.emptyText;
          return empty == null || _vm.rows == null
              ? const SizedBox.shrink()
              : Padding(
                  padding: EdgeInsets.symmetric(horizontal: side),
                  child: Text(empty, style: quiet),
                );
        }
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.symmetric(horizontal: side),
              child: SectionHeading(l10n.adaptHeading),
            ),
            ButlerySheetCard(margin: widget.margin, rows: body),
            Padding(
              padding: EdgeInsets.symmetric(
                horizontal: side,
                vertical: AppDimensions.space4,
              ),
              child: Text(
                l10n.adaptNote,
                style: quiet,
              ),
            ),
          ],
        );
      },
    );
  }

  List<Widget> _body(BuildContext context) {
    final first = _vm.first;
    if (first == null) {
      return const [
        SizedBox(
          height: AppDimensions.minTouchTarget,
          child: Center(child: PlateLine()),
        ),
      ];
    }
    final more = _vm.more;
    final folded = !_more && more.isNotEmpty;
    final shown = folded ? first : [...first, ...more];
    final canOwn = _vm.rows?.isNotEmpty ?? false;
    return [
      for (final card in shown) _card(context, card),
      if (folded) _moreRow(context),
      if (!folded && canOwn) _own(context),
      if (widget.onSaveOwn != null) ?_saveRow(context),
    ];
  }

  Map<int, String>? get _selected {
    final open = _open;
    if (open != null && open.usable) return open.swaps;
    if (_vm.ownSwaps.isNotEmpty && _vm.ownPortionFor == null) {
      return _vm.ownSwaps;
    }
    final usable = [
      for (final card in [...?_vm.first, ..._vm.more])
        if (card.usable) card,
    ];
    return usable.length == 1 ? usable.single.swaps : null;
  }

  Widget? _saveRow(BuildContext context) {
    final swaps = _selected;
    if (swaps == null) return null;
    return ButleryItemRow(
      key: const ValueKey('adapt-save-own'),
      title: context.l10n.adaptSaveOwn,
      subtitle: capitalised(
        joinedWords(context.l10n, [
          for (final row in swaps.values) foodNameOfLine(row) ?? row,
        ]),
      ),
      onTap: () => widget.onSaveOwn!(swaps),
    );
  }

  Widget _moreRow(BuildContext context) {
    final l10n = context.l10n;
    // Only a card known to make the dish free is named here.
    final names = [
      for (final card in _vm.more)
        if (card.verdict == AdaptedVerdict.free) cardName(l10n, card),
    ];
    return ButleryItemRow(
      key: const ValueKey('adapt-more'),
      title: l10n.adaptMore,
      subtitle: names.isEmpty
          ? l10n.adaptOwnAny
          : l10n.adaptMoreAndOwn(
              [names.first, ...names.skip(1).map(lowered)].join(', '),
            ),
      expanded: false,
      trailing: const _Turn(open: false),
      onTap: () => setState(() => _more = true),
    );
  }

  Widget _card(BuildContext context, AdaptationCard card) {
    final l10n = context.l10n;
    final a = card.adaptation;
    final name = cardName(l10n, card);
    final who = card.forAll ? null : offerWho(l10n, card.offer!);
    final foods = capitalised(
      joinedWords(l10n, [
        for (final row in a.rows)
          if (who == null)
            card.pickedOn(row).name
          else
            l10n.adaptFoodFor(card.pickedOn(row).name, who),
      ]),
    );
    final lines = <String>[
      if (a.blocked.isNotEmpty)
        l10n.adaptNoSwapFor(joinedWords(l10n, a.blocked))
      else if (card.verdict == AdaptedVerdict.contains)
        l10n.adaptNoSwap
      else ...[
        foods,
        if (card.verdict == null) l10n.adaptReading,
        if (card.verdict == AdaptedVerdict.unchecked) l10n.adaptUnchecked,
      ],
    ];
    final open = _open == card && a.rows.isNotEmpty;
    final canUse = a.blocked.isEmpty && card.verdict != AdaptedVerdict.contains;
    return ButleryFullBleed(
      key: ValueKey('adapt-card-${a.keys.join('+')}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ButleryItemRow(
            title: name,
            subtitle: lines.join('\n'),
            expanded: a.rows.isEmpty ? null : open,
            semanticLabel: a.rows.isEmpty ? null : l10n.a11yAdaptChoose(name),
            excludeTitleSemantics: a.rows.isNotEmpty,
            stackTrailingAtLargeText: canUse,
            onTap: a.rows.isEmpty
                ? null
                : () => setState(() => _open = open ? null : card),
            trailing: a.rows.isEmpty && !canUse
                ? null
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (a.rows.isNotEmpty) _Turn(open: open),
                      if (canUse)
                        ButleryTextButton(
                          key: ValueKey('adapt-use-${a.keys.join('+')}'),
                          onPressed: card.usable
                              ? () => widget.onUse(
                                  card.swaps,
                                  const {},
                                  portionFor: card.portionFor,
                                )
                              : null,
                          label: l10n.adaptUse,
                          semanticLabel: l10n.a11yAdaptUse(name),
                        ),
                    ],
                  ),
          ),
          if (open) ...[
            for (final row in a.rows) _group(context, card, row),
            if (card.offer != null) AdaptPortionChoice(vm: _vm, card: card),
          ],
        ],
      ),
    );
  }

  Widget _group(BuildContext context, AdaptationCard card, SwappableRow row) {
    final picked = card.pickedOn(row);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppDimensions.space16,
            AppDimensions.space8,
            AppDimensions.space16,
            0,
          ),
          child: Text(
            context.l10n.weeklyMenuChoiceNote(
              _vm.partOn(card, picked.row),
              lowered(_vm.partOn(card, row.row)),
            ),
            style: AppTextStyles.bodySmall.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        // The theme's row padding twice over would set the foods of one group
        // further apart than the groups.
        ListTileTheme.merge(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: AppDimensions.space16,
          ),
          minVerticalPadding: AppDimensions.space4,
          child: RadioGroup<SwapOption>(
            groupValue: picked,
            onChanged: (option) {
              if (option != null) _vm.pick(card, row, option);
            },
            child: Column(
              children: [
                for (final option in row.options)
                  ButleryRadioRow<SwapOption>(
                    title: capitalised(option.name),
                    subtitle: option.atHome
                        ? context.l10n.adaptAtHome
                        : option.note,
                    value: option,
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _own(BuildContext context) {
    final l10n = context.l10n;
    final chosen = [
      for (final row in _vm.rows!) ?_vm.ownOn(row.index)?.name,
    ];
    return ButleryFullBleed(
      key: const ValueKey('adapt-own'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ButleryItemRow(
            title: l10n.adaptOwn,
            subtitle: chosen.isEmpty
                ? l10n.adaptOwnAny
                : capitalised(joinedWords(l10n, chosen)),
            expanded: _ownOpen,
            stackTrailingAtLargeText: _vm.ownChanged,
            onTap: () => setState(() => _ownOpen = !_ownOpen),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _Turn(open: _ownOpen),
                if (_vm.ownChanged)
                  ButleryTextButton(
                    key: const ValueKey('adapt-use-own'),
                    onPressed: () => widget.onUse(
                      _vm.ownSwaps,
                      _vm.ownBack,
                      portionFor: _vm.ownPortionFor,
                    ),
                    label: l10n.adaptUse,
                    semanticLabel: l10n.a11yAdaptUseOwn,
                  ),
              ],
            ),
          ),
          if (_ownOpen) AdaptOwnRows(vm: _vm),
        ],
      ),
    );
  }
}

/// The row's chevron, turned while it is open.
class _Turn extends StatelessWidget {
  const _Turn({required this.open});

  final bool open;

  @override
  Widget build(BuildContext context) =>
      RotatedBox(quarterTurns: open ? 3 : 1, child: const ButleryChevron());
}
