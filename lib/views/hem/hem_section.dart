// lib/views/hem/hem_section.dart
//
// HEM-HERO (package 6): the top of Hem, above the recipe library.
//
// Interpretations:
// * "Visa sparad plan" opens the week menu (the Meny tab); no drawing shows
//   where it leads.
// * The ink band takes surface.ink in both modes (tokens.json:112-115); what
//   stands on it takes its on-ink values (see HemTonightCard).
// * The buttons keep the 48 dp touch target (tokens.json touchTarget.min)
// * The build differs from the drawings, for lack of a token
//   that carries both drawn values:
//   - The #hemladdar skeleton and the #hemtom allergy note are drawn in
//     --r04slot-836 / -832, #E6EAD9 light and #24382C dark. No token has
//     that pair; they are built as surface.raised (primaryContainer).
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:butlery/widgets/home/hem_swap_action.dart';
import 'package:intl/intl.dart';

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/hem/hem_viewmodel.dart';
import 'package:butlery/views/hem/hem_not_tonight.dart';
import 'package:butlery/views/hem/hem_party_opener.dart';
import 'package:butlery/views/hem/hem_plan_states.dart';
import 'package:butlery/views/hem/hem_tonight_card.dart';
import 'package:butlery/views/hem/hem_week_review.dart';
import 'package:butlery/widgets/common/state/butlery_section_state.dart';
import 'package:butlery/widgets/guest/guest_hem_intro.dart';
import 'package:butlery/widgets/social/household_now.dart';

export 'package:butlery/views/hem/hem_tonight_card.dart';

/// The greeting for the hour of [now]: 05–11 "God
/// morgon", 11–17 "Hej", 17–22 "God kväll", 22–05 "God natt".
String hemGreeting(AppLocalizations l10n, DateTime now) {
  final h = now.hour;
  if (h >= 5 && h < 11) return l10n.hemGreetingMorning;
  if (h >= 11 && h < 17) return l10n.hemGreetingDay;
  if (h >= 17 && h < 22) return l10n.hemGreetingEvening;
  return l10n.hemGreetingNight;
}

/// The first name out of a profile's display name, or null when there is
/// none ("saknas det står bara hälsningen").
String? hemFirstName(String? displayName) {
  final trimmed = displayName.orEmpty().trim();
  if (trimmed.isEmpty) return null;
  return trimmed.split(RegExp(r'\s+')).first;
}

/// "Torsdag 9 juli": the weekday written out, no full stop, no year
String hemDate(BuildContext context, DateTime now) {
  final locale = Localizations.localeOf(context).toLanguageTag();
  final text = DateFormat('EEEE d MMMM', locale).format(now);
  return text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);
}

/// The top of Hem: the greeting and what the week's plan says about tonight.
class HemSection extends StatefulWidget {
  const HemSection({
    required this.viewModel,
    required this.now,
    required this.firstName,
    required this.libraryEmpty,
    required this.isOnline,
    required this.onStartCooking,
    required this.onOpenMenu,
    this.createPartyOpener = HemPartyOpener.new,
    super.key,
  });

  final HemPartyOpener Function() createPartyOpener;

  final HemViewModel viewModel;

  /// The time the greeting and date are for.
  final DateTime now;

  /// The profile's first name, or null.
  final String? firstName;

  /// The library has no recipes: the greeting is "Välkommen", and the plan is
  /// shown only when it has something to say (#hemtom, S-97).
  final bool libraryEmpty;

  /// Whether the device is online; offline, the plan carries its fetch time.
  final bool isOnline;

  final void Function(Recipe recipe, List<EntryVariant> variants)
  onStartCooking;

  /// Opens the week menu ("Byt rätt", "Visa sparad plan").
  final VoidCallback onOpenMenu;

  @override
  State<HemSection> createState() => _HemSectionState();
}

class _HemSectionState extends State<HemSection> {
  late final HemPartyOpener _party = widget.createPartyOpener();

  HemViewModel get viewModel => widget.viewModel;

  @override
  void dispose() {
    _party.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final libraryEmpty = widget.libraryEmpty;
    return ListenableBuilder(
      listenable: Listenable.merge([viewModel, viewModel.dinnerMover]),
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          const GuestHemIntro(),
          HemGreeting(
            now: widget.now,
            firstName: widget.firstName,
            welcome: libraryEmpty,
          ),
          // Not const: a parent rebuild is what re-reads the friend groups.
          // ignore: prefer_const_constructors
          if (!libraryEmpty) HemHousehold(),
          if (!libraryEmpty || _hasPlan) ..._plan(context),
        ],
      ),
    );
  }

  /// A household member without recipes of their own still has the household's
  /// dinner. Nothing is said while the week is read or when it cannot be.
  bool get _hasPlan =>
      viewModel.status == HemPlanStatus.ready &&
      (viewModel.hero != null ||
          viewModel.party != null ||
          viewModel.dinnerMover.moved != null ||
          viewModel.dinnerMover.struck != null);

  List<Widget> _plan(BuildContext context) {
    switch (viewModel.status) {
      case HemPlanStatus.loading:
        return const [HemPlanLoading()];
      case HemPlanStatus.failed:
        // readWeek cannot tell offline from denied, so only what happened is
        // said (content-style-guide.md, the three-part error).
        return [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppDimensions.layoutMargin,
              AppDimensions.space16,
              AppDimensions.layoutMargin,
              0,
            ),
            child: ButlerySectionState.error(
              message: context.l10n.hemPlanErrorWhat,
              actionLabel: context.l10n.commonRetry,
              onAction: viewModel.load,
              secondaryLabel: context.l10n.hemShowSavedPlan,
              onSecondary: widget.onOpenMenu,
            ),
          ),
        ];
      case HemPlanStatus.ready:
        final hero = viewModel.hero;
        final party = viewModel.party;
        if (hero == null && party == null) return [_place()];
        final fetchedAt = viewModel.fetchedAt;
        final openParty = party == null
            ? null
            : () => unawaited(_party.open(context, party.day));
        final onCard = hemShowsTonight(hero);
        return [
          const SizedBox(height: AppDimensions.space8),
          // Without a main dish the card shows another day or a suggestion.
          if (party != null && !onCard)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppDimensions.layoutMargin,
                AppDimensions.space12,
                AppDimensions.layoutMargin,
                0,
              ),
              child: HemPartyRow(
                party: party,
                onOpen: openParty,
                saysTonight: true,
              ),
            ),
          if (hero != null)
            HemTonightCard(
              hero: hero,
              dishVerdict: viewModel.dishVerdict,
              onStartCooking: widget.onStartCooking,
              party: onCard ? party : null,
              onOpenParty: openParty,
              onSwap: hero.isSuggestion
                  ? viewModel.nextSuggestion
                  : () => unawaited(swapPlannedHemDish(context, viewModel)),
              canSwap: hero.isSuggestion
                  ? viewModel.canSwapSuggestion
                  : viewModel.canSwapDish,
              cooksTonight: viewModel.cooksTonight,
              cooked: viewModel.cookedTonight,
              onNotTonight:
                  viewModel.dinnerMover.canMove && !viewModel.cookedTonight
                  ? () => unawaited(
                      moveTonightDinner(context, viewModel.dinnerMover),
                    )
                  : null,
            ),
          if (!widget.isOnline && fetchedAt != null)
            HemFetchedAtLine(fetchedAt: fetchedAt),
          _place(),
        ];
    }
  }

  /// The one place under Ikväll: the moved-dinner band, else Hur gick veckan.
  Widget _place() =>
      (viewModel.dinnerMover.moved != null ||
          viewModel.dinnerMover.struck != null)
      ? HemDinnerMovedBand(
          mover: viewModel.dinnerMover,
          onOpenMenu: widget.onOpenMenu,
        )
      : HemWeekReview(hem: viewModel);
}

/// The date line and the greeting (#hemrecept :128-131; #hemtom :101-102).
class HemGreeting extends StatelessWidget {
  const HemGreeting({
    required this.now,
    required this.firstName,
    required this.welcome,
    super.key,
  });

  final DateTime now;
  final String? firstName;

  /// The empty state's "Välkommen" in place of the greeting by the clock.
  final bool welcome;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    final greeting = welcome ? l10n.hemGreetingWelcome : hemGreeting(l10n, now);
    final name = firstName;
    final date = hemDate(context, now);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppDimensions.layoutMargin,
        AppDimensions.space24,
        AppDimensions.layoutMargin,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Drawn in capitals (text-transform); read as written.
          Semantics(
            label: date,
            child: ExcludeSemantics(
              child: Text(
                date.toUpperCase(),
                key: const ValueKey('hem-date'),
                // text.secondary: #5B6959 light, #A9B2A0 dark
                // (tokens.json:62-65), colorScheme.onSurfaceVariant.
                style: AppTextStyles.labelMedium.copyWith(
                  color: cs.onSurfaceVariant,
                  letterSpacing: 2,
                ),
              ),
            ),
          ),
          const SizedBox(height: AppDimensions.space4),
          Semantics(
            header: true,
            child: Text(
              name == null
                  ? greeting
                  : l10n.hemGreetingWithName(greeting, name),
              key: const ValueKey('hem-greeting'),
              // Display compact 26/700 in text.primary (onSurface).
              style: AppTextStyles.displaySmall.copyWith(color: cs.onSurface),
            ),
          ),
        ],
      ),
    );
  }
}
