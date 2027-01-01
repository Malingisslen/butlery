// lib/views/hem/hem_tonight_card.dart
//
// The "Ikväll" card at the top of Hem.
library;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/theme/app_shadows.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/cookbook_viewmodel.dart';
import 'package:butlery/viewmodels/hem/hem_hero.dart';
import 'package:butlery/viewmodels/hem/hem_party.dart';
import 'package:butlery/viewmodels/hem/hem_suggestion_pool.dart';
import 'package:butlery/widgets/menu/calendar/leftover_evening_labels.dart';
import 'package:butlery/widgets/common/butlery_focus_ring.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/widgets/common/buttons/hero_button.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/layout/word_fit.dart';
import 'package:butlery/widgets/common/list/butlery_item_row.dart';
import 'package:butlery/widgets/common/surfaces/butlery_card_surface.dart';
import 'package:butlery/widgets/common/surfaces/butlery_disc.dart';
import 'package:butlery/widgets/image/simple_image_widget.dart';
import 'package:butlery/viewmodels/menu/party_dish_verdict.dart';
import 'package:butlery/viewmodels/menu/weekly_allergen_marks.dart';
import 'package:butlery/widgets/menu/party/party_row_meta.dart';

/// The "Ikväll" card at the top of Hem (HM-15–HM-19): the dish's photo, or
/// surface.ink without one, with paper text on a dark fade and the saffron
/// "Börja laga" beside the name.
class HemTonightCard extends StatelessWidget {
  const HemTonightCard({
    required this.hero,
    required this.onStartCooking,
    required this.onSwap,
    this.dishVerdict,
    this.canSwap = true,
    this.cooksTonight = false,
    this.cooked = false,
    this.onNotTonight,
    this.party,
    this.onOpenParty,
    super.key,
  });

  /// Tonight's party, whose main dish the card shows (BUT-2546).
  final HemParty? party;
  final VoidCallback? onOpenParty;

  final HemHero hero;

  /// What the planned dish is to those at home who eat it; null when there is
  /// nothing to say. Leftovers carry their own.
  final LunchboxVerdict? dishVerdict;

  /// With the choices and swaps of the planned dish, none for a suggestion.
  final void Function(Recipe recipe, List<EntryVariant> variants)
  onStartCooking;
  final VoidCallback onSwap;

  /// False for a suggestion with nothing else to change to.
  final bool canSwap;

  /// The signed-in person is the cook of tonight's dish.
  final bool cooksTonight;

  /// The dish has been cooked today: the card says so in place of "Börja
  /// laga", and a planned dish can no longer be swapped.
  final bool cooked;

  /// "Inte i kväll"; null hides the button.
  final VoidCallback? onNotTonight;

  static const Key allergenKey = ValueKey('hem-tonight-allergen');
  static const Key partyKey = ValueKey('hem-tonight-party');
  static const Key notTonightKey = ValueKey('hem-not-tonight');
  static const Key startCookingKey = ValueKey('hem-start-cooking');
  static const Key swapKey = ValueKey('hem-swap-dish');
  static const Key cardKey = ValueKey('hem-tonight-card');
  static const Key fadeKey = ValueKey('hem-tonight-fade');

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    final recipe = hero.recipe;
    final paper = cs.onPrimary;
    final entry = hero.entry;
    final minutes = recipe?.timeMinutes;
    final label =
        hero.forTonight && minutes != null && minutes <= hemQuickMinutes
        ? l10n.hemQuickTonight
        : hero.isTonight
        ? l10n.hemTonight
        : entry != null
        ? _weekday(context, entry.day.isoWeekday)
        : hero.leftover != null
        ? _weekday(context, hero.leftover!.day.isoWeekday)
        : l10n.hemSuggestion;
    final leftoverFrom = hero.leftoverFrom;
    final warning = hero.leftover != null
        ? leftoverVerdictLabel(l10n, hero.leftoverVerdict)
        : dishVerdict == null
        ? null
        : leftoverVerdictLabel(l10n, dishVerdict);
    final meta = [
      label,
      if (recipe?.timeMinutes != null)
        l10n.hemMetaMinutes(recipe!.timeMinutes!),
      // A party has its own count of eaters in its row.
      if (recipe?.portions != null && party == null)
        l10n.hemMetaPortions(recipe!.portions!),
      if (cooked) l10n.recipeLastCookedToday,
      if (cooksTonight && !cooked) l10n.hemCookingTonight,
    ];
    // A line that wraps breaks between the parts, never inside one.
    final shownMeta = meta
        .map((part) => part.replaceAll(' ', '\u00A0'))
        .join(' · ')
        .toUpperCase();
    final spokenMeta = meta.join(' · ');

    final photo = recipe == null ? null : CookbookViewModel.recipePhoto(recipe);
    // After "Inte i kväll" the swap is a named button beside "Laga den".
    final swappable = canSwap && (!cooked || hero.isSuggestion);
    final swap = swappable && !hero.forTonight
        ? AppIconButton(
            key: swapKey,
            onPhoto: true,
            icon: ButleryIcons.swapHorizontal,
            semanticLabel: hero.isSuggestion
                ? l10n.hemSwapSuggestion
                : l10n.hemSwapDish,
            onPressed: onSwap,
          )
        : null;
    final topActions = <Widget>[
      if (onNotTonight != null)
        ActionButtons.actionButton(
          context,
          key: notTonightKey,
          label: l10n.hemNotTonight,
          style: ActionButtonStyle.onPhoto,
          onPressed: onNotTonight,
        ),
      if (hero.forTonight && swappable)
        ActionButtons.actionButton(
          context,
          key: swapKey,
          label: l10n.hemSwapSuggestion,
          style: ActionButtonStyle.onPhoto,
          onPressed: onSwap,
        ),
      ?swap,
    ];

    final metaLine = Semantics(
      label: spokenMeta,
      child: ExcludeSemantics(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            ButleryDisc(
              size: AppDimensions.hemMarkerDiscSize,
              color: cs.secondary,
            ),
            const SizedBox(width: AppDimensions.space8),
            Expanded(
              child: Text(
                shownMeta,
                style: AppTextStyles.labelMedium.copyWith(
                  color: context.modeColors.accentOnInk,
                  letterSpacing: 1,
                  shadows: AppShadows.onPhotoText,
                ),
              ),
            ),
          ],
        ),
      ),
    );

    final heading = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          (recipe?.title ?? entry?.recipeTitle ?? hero.leftover?.title)
              .orEmpty(),
          key: const ValueKey('hem-tonight-title'),
          style: AppTextStyles.titleLargeBold.copyWith(
            color: paper,
            shadows: AppShadows.onPhotoText,
          ),
        ),
        if (leftoverFrom != null) ...[
          const SizedBox(height: AppDimensions.space4),
          Text(
            [leftoverFromLabel(l10n, leftoverFrom), ?warning].join(' · '),
            key: const ValueKey('hem-tonight-leftover'),
            style: AppTextStyles.labelMedium.copyWith(
              color: paper,
              shadows: AppShadows.onPhotoText,
            ),
          ),
        ],
        if (warning != null && leftoverFrom == null) ...[
          const SizedBox(height: AppDimensions.space4),
          Text(
            warning,
            key: allergenKey,
            style: AppTextStyles.labelMedium.copyWith(
              color: paper,
              shadows: AppShadows.onPhotoText,
            ),
          ),
        ],
        if (hero.allInPantry && leftoverFrom == null) ...[
          const SizedBox(height: AppDimensions.space4),
          Text(
            l10n.hemAllInPantry,
            key: const ValueKey('hem-all-in-pantry'),
            style: AppTextStyles.labelMedium.copyWith(
              color: paper,
              shadows: AppShadows.onPhotoText,
            ),
          ),
        ],
      ],
    );
    // Leftovers are already cooked.
    final start = recipe == null || leftoverFrom != null || cooked
        ? null
        : HeroButton(
            key: startCookingKey,
            label: hero.forTonight ? l10n.hemCookIt : l10n.hemStartCooking,
            minimumSize: const Size(0, AppDimensions.hemStartButtonHeight),
            onPressed: () => onStartCooking(
              recipe,
              hero.variants ?? hero.entry?.variants ?? const [],
            ),
          );

    final text = <Widget>[
      metaLine,
      const SizedBox(height: AppDimensions.space4),
      // At large text the button goes under the name, which
      // would otherwise get a narrow column beside it.
      if (isLargeText(context)) ...[
        heading,
        if (start != null) ...[
          const SizedBox(height: AppDimensions.space8),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: start,
          ),
        ],
      ] else
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(child: heading),
            if (start != null) ...[
              const SizedBox(
                width: AppDimensions.space8,
              ),
              start,
            ],
          ],
        ),
      if (party != null) ...[
        const SizedBox(height: AppDimensions.space8),
        HemPartyRow(party: party!, onOpen: onOpenParty),
      ],
    ];
    final actions = Wrap(
      alignment: WrapAlignment.end,
      spacing: AppDimensions.space8,
      children: topActions,
    );
    // On a photo the text is one block at the foot, and the fade is drawn from
    // its height. Without one the free height is shared out over the rows.
    final content = photo == null
        ? Padding(
            padding: const EdgeInsets.all(AppDimensions.space12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                actions,
                const SizedBox(height: AppDimensions.space8),
                ...text,
              ],
            ),
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            // Listed from the foot, so the buttons are painted over the part
            // of the fade that reaches up to them.
            verticalDirection: VerticalDirection.up,
            children: [
              CustomPaint(
                key: fadeKey,
                painter: const HemPhotoFade(),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppDimensions.space12,
                    0,
                    AppDimensions.space12,
                    AppDimensions.space12,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: text,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppDimensions.space12,
                  AppDimensions.space12,
                  AppDimensions.space12,
                  AppDimensions.space8,
                ),
                child: actions,
              ),
            ],
          );

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppDimensions.layoutMargin,
        AppDimensions.space12,
        AppDimensions.layoutMargin,
        0,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppDimensions.radiusHemCard),
        child: ColoredBox(
          key: cardKey,
          color: cs.primary,
          child: Stack(
            children: [
              if (photo != null)
                Positioned.fill(child: NetworkImageWidget(imageUrl: photo)),
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: _cardHeight),
                child: FocusRingSurface(
                  brightness: Brightness.dark,
                  child: content,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static const double _cardHeight = 156;

  static String _weekday(BuildContext context, int isoWeekday) {
    final locale = Localizations.localeOf(context).toLanguageTag();
    // 2024-01-01 is a Monday.
    final day = DateTime(2024, 1, isoWeekday);
    final text = DateFormat('EEEE', locale).format(day);
    return text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);
  }
}

/// The fade behind the card's text block, which it covers from a little above
/// to the bottom.
class HemPhotoFade extends CustomPainter {
  const HemPhotoFade();

  /// How far above the text the fade starts.
  static const double lead = AppDimensions.spacingXxl;

  /// The gradient over a block [height] high, from [lead] above it.
  static LinearGradient gradient(double height) =>
      AppShadows.photoFade(lead: lead, height: height);

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromLTRB(0, -lead, size.width, size.height);
    canvas.drawRect(
      rect,
      Paint()..shader = gradient(size.height).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(HemPhotoFade oldDelegate) => false;
}

/// Tonight's party (BUT-2546): how many dishes and eaters, whether one of the
/// dishes does not fit the guests, and the way to its page.
class HemPartyRow extends StatelessWidget {
  const HemPartyRow({
    required this.party,
    required this.onOpen,
    this.saysTonight = false,
    super.key,
  });

  final HemParty party;
  final VoidCallback? onOpen;

  /// For the row on its own, where no card says that it is tonight.
  final bool saysTonight;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final eaters = party.eaters;
    return FocusRingSurface(
      brightness: Theme.of(context).brightness,
      child: ButleryCardSurface(
        child: ButleryItemRow(
          key: HemTonightCard.partyKey,
          leadingIcon: ButleryIcons.users,
          title: l10n.partyRow,
          subtitleWidget: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                [
                  if (saysTonight) l10n.hemTonight,
                  l10n.partyDishCount(party.dishes),
                  if (eaters != null) l10n.weeklyMenuCellEaters(eaters),
                ].join(' · '),
                style: AppTextStyles.captionBase.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              if (party.guests != PartyDishState.fine)
                PartyStateLine(party.guests),
            ],
          ),
          showChevron: true,
          onTap: onOpen,
        ),
      ),
    );
  }
}
