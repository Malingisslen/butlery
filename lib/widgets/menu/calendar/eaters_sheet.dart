/// "Vilka äter?": how many eat at one meal and which of the household, in one
/// sheet. The count is only stored when it differs from the ticked members,
/// so it follows the ticks until the user sets it.
library;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'package:butlery/widgets/common/layout/detail_pane.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/di/leftover_dinners_from_locator.dart';
import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/utils/distinct_initials.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/models/household_roster_member.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/menu/slot_count_map.dart';
import 'package:butlery/widgets/menu/calendar/eaters_state.dart';
import 'package:butlery/core/di/household_links_from_locator.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/utils/allergen_label.dart';
import 'package:butlery/viewmodels/menu/household_week_viewmodel.dart';
import 'package:butlery/viewmodels/menu/meal_eater_allergen_reader.dart';
import 'package:butlery/viewmodels/menu/meal_eater_allergens.dart';
import 'package:butlery/widgets/menu/party/party_entry.dart';
import 'package:butlery/widgets/menu/calendar/eater_chip_row.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/list/butlery_item_row.dart';
import 'package:butlery/widgets/common/section_heading.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/pantry/meal_boxes/meal_box_stepper.dart';

export 'package:butlery/widgets/menu/calendar/eaters_state.dart'
    show EatersChoice;

/// Tap a meal → "Vilka äter?", then persist (one slot, or lunch and middag
/// on "Använd för hela dagen"). The whole household ticked stores null to
/// keep the map sparse; the count is stored only when it differs from the
/// ticks. When the week already has a menu, a notice explains that placed
/// dishes stay put. A meal with a dish also offers the dish itself (B-40).
/// [freshRoster], a read already under way, takes the place of [roster].
Future<void> openEatersForMeal(
  BuildContext context, {
  required WeeklyMenuPlanViewModel vm,
  required List<HouseholdRosterMember> roster,
  required DayOfWeek day,
  required MealSlot slot,
  required bool perMealAllergens,
  required Future<void> Function(WeeklyMenuPlanEntry entry, int? servings)
  openRecipe,
  Future<List<HouseholdRosterMember>>? freshRoster,
  MealEaterAllergenReader? reader,
  HouseholdWeekViewModel? household,
  bool Function() partyEnabled = partyDinnerEnabled,
}) async {
  // Hushållet del 5b: the trips are read when the sheet opens (kort A1).
  await vm.refreshTrips();
  final members = await freshRoster ?? roster;
  if (!context.mounted) return;
  final travellers = vm.tripOverlay.travellersOn(vm.plan, day, slot);
  final entry = vm.plan?.entryAt(day, slot);
  final allergens = entry == null
      ? null
      : await _checkDish(vm, members, entry, reader);
  if (!context.mounted) return;
  final locale = Localizations.localeOf(context).toString();
  final date = vm.currentWeekStart.add(Duration(days: day.index));
  final slotLabel = [
    context.l10n.menuPresenceSlotSubtitle(
      toBeginningOfSentenceCase(slot.displayLabel, locale),
      DateFormat.EEEE(locale).format(date),
    ),
    if (entry != null) vm.entryTitle(entry),
  ].join(' · ');
  // "Gör till bjudning" takes the place of the guest note on a middag.
  String? partyLabel;
  String? partySubtitle;
  if (slot == MealSlot.middag &&
      partyEnabled() &&
      partyAllowed(vm, household)) {
    final plan = vm.plan!;
    if (plan.isPartyOn(day)) {
      partyLabel = context.l10n.partyRow;
    } else if (!dayHasPassed(plan, day) && !plan.hasBoxAt(day, slot)) {
      partyLabel = context.l10n.partyMakeRow;
      partySubtitle = context.l10n.partyMakeSubtitle;
    }
  }
  final choice = await showEatersSheet(
    context,
    partyLabel: partyLabel,
    partySubtitle: partySubtitle,
    roster: members,
    subtitle: slotLabel,
    presentIds: vm.presentMemberIdsFor(day, slot),
    count: vm.eaterCountFor(day, slot),
    perMealAllergens: perMealAllergens,
    offerRecipe: entry != null,
    allergens: allergens,
    travellerIds: travellers,
  );
  if (choice == null || !context.mounted) return;
  if (choice.openRecipe) {
    if (entry == null) return;
    return openRecipe(entry, _servingsShown(vm, members, day, slot));
  }

  Future<void> party() =>
      makeAndOpenParty(context, vm: vm, day: day, household: household);
  if (choice.openParty && !choice.changed) return party();

  final hadMenu = vm.hasEntries;
  // BUT-1982: gated on the outcome, the same way `_onClearWeek` is. A refused
  // save already paints the error state, so announcing success over it told
  // the user their attendance was stored when it was not.
  // Offline the server never answers, and the party must still open.
  final saved = choice.wholeDay
      ? await vm.setDayPresence(
          day,
          choice.memberIds,
          away: choice.awayIds,
          count: choice.count,
          whenShown: choice.openParty,
        )
      : await vm.setSlotPresence(
          day,
          slot,
          choice.memberIds,
          away: choice.awayIds,
          count: choice.count,
          whenShown: choice.openParty,
        );
  if (!context.mounted || !saved) return;
  if (choice.openParty) return party();
  if (!hadMenu) return;
  SnackBarUtils.showSuccess(
    context,
    context.l10n.menuPresenceAfterGenerateNotice,
  );
}

/// Null when the check could not run: the sheet then shows no allergen line
/// rather than a clear one.
Future<MealEaterAllergens?> _checkDish(
  WeeklyMenuPlanViewModel vm,
  List<HouseholdRosterMember> roster,
  WeeklyMenuPlanEntry entry,
  MealEaterAllergenReader? reader,
) async {
  try {
    final source =
        reader ??
        MealEaterAllergenReader(
          links: householdLinksFromLocator(),
          ownProfile: () =>
              ServiceLocator.tryGet<OwnProfileReader>()?.currentUserProfile,
        );
    final sources = await source.sourcesFor(roster);
    return MealEaterAllergens.check(
      mealRecipe(entry, vm.resolveForNavigation),
      sources,
    );
  } catch (e) {
    AppLogger.warning(
      'Could not check the dish against the eaters (${e.runtimeType})',
      'EatersSheet',
    );
    return null;
  }
}

/// The portions cooking mode opens with: the stored count, else the ticked
/// members still on the roster, else none (the recipe's own). A traveller
/// counts as away, from the trips read when the sheet opened.
int? _servingsShown(
  WeeklyMenuPlanViewModel vm,
  List<HouseholdRosterMember> roster,
  DayOfWeek day,
  MealSlot s,
) {
  final plan = vm.tripOverlay.overlaid(vm.plan);
  final count = plan?.eaterCountFor(day, s);
  if (count != null) return count;
  final present = plan?.presentMemberIdsFor(day, s);
  final n = present == null
      ? 0
      : roster.where((m) => present.contains(m.memberId)).length;
  return n > 0 ? n : null;
}

/// Shows the sheet and returns the choice the user left it on, or null when
/// nothing changed. Closing it any way keeps the change; only "Öppna recept"
/// returns without one.
Future<EatersChoice?> showEatersSheet(
  BuildContext context, {
  required List<HouseholdRosterMember> roster,
  required String subtitle,
  required List<String>? presentIds,
  required int? count,
  required bool perMealAllergens,
  bool offerRecipe = false,
  MealEaterAllergens? allergens,
  Set<String> travellerIds = const {},
  String? partyLabel,
  String? partySubtitle,
}) async {
  final allIds = [for (final m in roster) m.memberId];
  final seed = (presentIds ?? allIds).where(allIds.contains).toSet();
  final state = EatersState(
    allIds: allIds,
    ticked: seed.isEmpty ? allIds.toSet() : seed,
    count: count,
    travellers: travellerIds,
  );
  final initial = state.choice();
  final picked = await showButlerySheet<EatersChoice>(
    context: context,
    builder: (_) => _EatersSheet(
      roster: roster,
      subtitle: subtitle,
      state: state,
      perMealAllergens: perMealAllergens,
      offerRecipe: offerRecipe,
      allergens: allergens,
      partyLabel: partyLabel,
      partySubtitle: partySubtitle,
    ),
  );
  final last = picked ?? state.choice();
  state.dispose();
  if (last.openRecipe) return last;
  if (last.openParty) return last.forParty(changed: !last.sameAs(initial));
  return last.sameAs(initial) ? null : last;
}

class _EatersSheet extends StatelessWidget {
  const _EatersSheet({
    required this.roster,
    required this.subtitle,
    required this.state,
    required this.perMealAllergens,
    required this.offerRecipe,
    required this.allergens,
    this.partyLabel,
    this.partySubtitle,
  });

  final String? partyLabel;
  final String? partySubtitle;

  final List<HouseholdRosterMember> roster;
  final String subtitle;
  final EatersState state;
  final bool perMealAllergens;
  final bool offerRecipe;
  final MealEaterAllergens? allergens;

  /// One line per ticked person the dish clashes with, per ticked person
  /// nobody can speak for, and per person whose allergen the dish was not
  /// checked for; "inget krockar" only when all three are empty.
  List<Widget> _allergenLines(
    BuildContext context,
    TextStyle note,
    ColorScheme cs,
  ) {
    final l10n = context.l10n;
    final check = allergens;
    if (check == null || !check.judged) return const [];
    final nameOf = {for (final m in roster) m.memberId: m.displayName};
    final tickedIds = [
      for (final m in roster)
        if (state.eating.contains(m.memberId)) m.memberId,
    ];
    final lines = <Widget>[];
    for (final id in tickedIds) {
      final finding = check.findingFor(id);
      final name = nameOf[id].orEmpty();
      if (finding == null || finding.allergiesUnknown) {
        lines.add(Text(l10n.menuEatersUnknownPerson(name), style: note));
      } else if (finding.hasConflict) {
        final what = [
          for (final k in finding.contains) allergenLabel(l10n, k),
        ].join(', ');
        lines.add(
          Text(
            l10n.menuEatersConflict(what, name),
            style: note.copyWith(color: cs.error),
          ),
        );
      } else if (finding.unchecked.isNotEmpty) {
        lines.add(Text(l10n.menuEatersUncheckedDish(name), style: note));
      }
    }
    if (check.allClearAmong(tickedIds)) {
      lines.add(Text(l10n.menuEatersNoConflict, style: note));
    }
    return lines;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    final initials = distinctInitials([for (final m in roster) m.displayName]);
    final note = AppTextStyles.labelMedium.copyWith(color: cs.onSurfaceVariant);
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        final eaters = state.eaters;
        final present = state.present;
        final String? countNote = eaters > present
            ? l10n.menuEatersGuests(state.guests)
            : eaters < present
            ? l10n.menuEatersFewerPortions
            : null;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppDimensions.layoutMargin,
              AppDimensions.space12,
              AppDimensions.layoutMargin,
              AppDimensions.space24,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.menuEatersTitle,
                  style: AppTextStyles.headlineSmall.copyWith(
                    color: cs.onSurface,
                  ),
                ),
                const SizedBox(height: AppDimensions.space4),
                Text(
                  subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: note,
                ),
                const SizedBox(height: AppDimensions.space12),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    // The feedback button hides under a sheet the app's own
                    // navigator shows; the two-pane's right side has its own
                    // navigator, so there it stays and needs room.
                    padding: DetailPane.isInside(context)
                        ? const EdgeInsetsDirectional.only(
                            end:
                                AppDimensions.minTouchTarget +
                                AppDimensions.space8,
                          )
                        : null,
                    children: [
                      ButlerySheetCard(
                        margin: false,
                        rows: [
                          ButleryItemRow(
                            padded: false,
                            title: l10n.menuEatersCount,
                            subtitle: countNote,
                            trailing: MealBoxStepper(
                              value: eaters,
                              min: kMinEaterCount,
                              max: kMaxEaterCount,
                              fewerLabel: l10n.a11yEatersFewer,
                              moreLabel: l10n.a11yEatersMore,
                              onChanged: state.setEaters,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppDimensions.space8),
                      SectionHeading(l10n.menuEatersHousehold),
                      EaterChipRow(
                        roster: roster,
                        initials: initials,
                        ticked: state.ticked,
                        locked: state.travellers,
                        conflicting: {
                          for (final m in roster)
                            if (state.eating.contains(m.memberId) &&
                                (allergens
                                        ?.findingFor(m.memberId)
                                        ?.hasConflict ??
                                    false))
                              m.memberId,
                        },
                        onToggle: state.toggle,
                      ),
                      const SizedBox(height: AppDimensions.space12),
                      ..._allergenLines(context, note, cs),
                    ],
                  ),
                ),
                const SizedBox(height: AppDimensions.space12),
                if (state.guests > 0 && partyLabel != null)
                  ButlerySheetCard(
                    margin: false,
                    rows: [
                      ButleryItemRow(
                        key: const ValueKey('eaters-party'),
                        padded: false,
                        leadingIcon: ButleryIcons.usersPlus,
                        title: partyLabel!,
                        subtitle: partySubtitle,
                        onTap: () => Navigator.pop(
                          context,
                          state.choice().forParty(changed: true),
                        ),
                      ),
                    ],
                  )
                else if (state.guests > 0)
                  Text(l10n.menuEatersGuestAllergyNote, style: note)
                else if (perMealAllergens && allergens?.judged != true)
                  Text(l10n.menuEatersAllergyNote, style: note),
                Text(l10n.menuEatersShoppingNote, style: note),
                const SizedBox(height: AppDimensions.space16),
                ButleryTextButton(
                  onPressed: () =>
                      Navigator.pop(context, state.choice(wholeDay: true)),
                  label: l10n.menuEatersWholeDay,
                ),
                const SizedBox(height: AppDimensions.space8),
                ActionButtons.primaryButton(
                  context,
                  onPressed: () => Navigator.pop(context, state.choice()),
                  icon: ButleryIcons.circleCheck,
                  label: l10n.menuEatersDone,
                  isExpanded: true,
                ),
                if (offerRecipe) ...[
                  const SizedBox(height: AppDimensions.space8),
                  ButleryTextButton(
                    expanded: true,
                    onPressed: () => Navigator.pop(
                      context,
                      const EatersChoice(
                        memberIds: null,
                        awayIds: [],
                        count: null,
                        openRecipe: true,
                      ),
                    ),
                    label: l10n.menuPresenceOpenRecipe,
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}
