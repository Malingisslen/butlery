/// "Till": whether a card's swaps are for one person's portion or the whole
/// dish (BUT-2488 del 5).
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/services/cooking/dish_adaptations.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/menu/adapt_dish_viewmodel.dart';
import 'package:butlery/widgets/common/list/butlery_radio_row.dart';
import 'package:butlery/widgets/menu/adapt/adapt_radio_group.dart';
import 'package:butlery/widgets/menu/adapt/portion_labels.dart';

/// The people [offer] swaps for, in words. [nth] tells apart offers on people
/// none of whom has a name.
String offerWho(
  AppLocalizations l10n,
  PortionOffer offer, {
  int nth = 1,
}) => whoText(
  l10n,
  nth: nth,
  self: offer.who.any((e) => e.isSelf),
  names: [
    for (final e in offer.who)
      if (!e.isSelf) ?e.name,
  ],
  unnamed: offer.who.where((e) => !e.isSelf && e.name == null).length,
);

class AdaptPortionChoice extends StatelessWidget {
  const AdaptPortionChoice({required this.vm, required this.card, super.key});

  final AdaptDishViewModel vm;
  final AdaptationCard card;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final offer = card.offer!;
    final of = apartOwner(
      l10n,
      self: offer.who.any((e) => e.isSelf),
      names: {
        for (final e in offer.who)
          if (!e.isSelf) ?e.name,
      },
      unknown: offer.who.any((e) => !e.isSelf && e.name == null),
    );
    final help = l10n.portionApartLine(of.kind, of.owner);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppDimensions.space16,
            AppDimensions.space16,
            AppDimensions.space16,
            AppDimensions.space4,
          ),
          child: AdaptGroupLabel(l10n.adaptToHeading),
        ),
        AdaptRadioDensity(
          child: RadioGroup<bool>(
            groupValue: card.forAll,
            onChanged: (all) {
              if (all != null) vm.setForAll(card, forAll: all);
            },
            child: Column(
              children: [
                ButleryRadioRow<bool>(
                  title: l10n.adaptToOnly(
                    offerWho(l10n, offer, nth: vm.nthOf(offer)),
                  ),
                  value: false,
                ),
                ButleryRadioRow<bool>(title: l10n.adaptToAll, value: true),
              ],
            ),
          ),
        ),
        if (!card.forAll)
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppDimensions.space16,
              vertical: AppDimensions.space8,
            ),
            child: Text(
              '$help.',
              style: AppTextStyles.bodySmallBold.copyWith(
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
          ),
      ],
    );
  }
}
