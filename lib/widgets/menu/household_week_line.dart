import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/services/family/household_roster_service.dart';
import 'package:butlery/services/menu/seen_changes_store.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/menu/household_week_viewmodel.dart';
import 'package:butlery/widgets/menu/calendar/read_household_roster.dart';

/// The week menu's household view model, built from the app's own sources:
/// the same roster read the calendar makes, the signed-in account's profile
/// for who may edit, and the device's seen posts.
HouseholdWeekViewModel createHouseholdWeekViewModel() {
  OwnProfileReader? profiles() => ServiceLocator.tryGet<OwnProfileReader>();
  return HouseholdWeekViewModel(
    loadRoster: readHouseholdRoster,
    currentUserId: () => profiles()?.currentUserProfile?.uid,
    // An account whose profile is not loaded reads like one that cannot
    // edit: `firestore.rules` refuse that write anyway.
    isAdult: () => profiles()?.currentUserProfile?.isAccountAdult ?? false,
    seen: SeenChangesStore(),
    dinersChanged:
        ServiceLocator.tryGet<HouseholdRosterService>()?.dinersChanged,
  );
}

/// The text of the top row, or null when the week is not a household's.
String? householdWeekLineText(
  AppLocalizations l10n,
  HouseholdWeekViewModel household,
) {
  if (!household.active) return null;
  if (household.isTeen) return l10n.householdWeekLineTeen;
  final names = household.memberNames;
  return names.isEmpty ? null : l10n.householdWeekLine(names.join(', '));
}

/// "Hushållets vecka · Malin, Erik, Elsa" above a household week; nothing on
/// a personal one. Wraps rather than clips, so it holds at 200 % text.
class HouseholdWeekLine extends StatelessWidget {
  const HouseholdWeekLine({super.key});

  @override
  Widget build(BuildContext context) {
    final household = context.watch<HouseholdWeekViewModel?>();
    final text = household == null
        ? null
        : householdWeekLineText(context.l10n, household);
    if (text == null) return const SizedBox.shrink();
    return Padding(
      padding: AppDimensions.responsiveContentPadding(context),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: Text(
          text,
          key: const ValueKey('veckomeny-household-line'),
          style: AppTextStyles.labelMedium.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}
