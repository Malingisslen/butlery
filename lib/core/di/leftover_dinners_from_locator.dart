/// The switch and the household size leftover evenings (BUT-2540) are placed
/// by, looked up here so the week, Hem and the shopping list share them.
library;

import 'dart:math';

import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/household_service.dart';
import 'package:butlery/services/menu/usual_week_days.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';

/// Whether a suggested week may make an evening of leftovers.
bool leftoverDinnersEnabled() => _isOn(FeatureFlags.enableLeftoverDinners);

/// Whether a party can be made (BUT-2546).
bool partyDinnerEnabled() => _isOn(FeatureFlags.enablePartyDinner);

/// Whether a wish may fill two weeks (BUT-2548).
bool twoWeekMenuEnabled() => _isOn(FeatureFlags.enableTwoWeekMenu);

bool _isOn(String flag) {
  try {
    return ServiceLocator.tryGet<FeatureFlagService>()?.isEnabled(flag) ??
        false;
  } catch (_) {
    return false;
  }
}

/// Whether the person's usual week lets the app make an evening of leftovers.
/// Read from the device; yes when there is no usual week to ask.
Future<bool> leftoverDinnersWanted() async {
  try {
    final usual = ServiceLocator.tryGet<UsualWeekDays>();
    if (usual == null) return true;
    await usual.ensureLoaded();
    return usual.leftoverDinners;
  } catch (_) {
    return true;
  }
}

/// How many eat [week]'s middagar when no day says otherwise: the household
/// size in the settings, null when it is not filled in. On a household's week
/// the setting is one member's, so it never counts fewer than the members.
/// From memory, never a read.
int? leftoverHouseholdSize(WeeklyMenuPlan week) {
  try {
    final size = ServiceLocator.tryGet<OwnProfileReader>()
        ?.currentUserProfile
        ?.householdSize;
    if (size == null || size <= 0) return null;
    if (week.householdId == null) return size;
    final members =
        ServiceLocator.tryGet<HouseholdService>()?.getHouseholdMemberIds() ??
        const <String>[];
    return max(size, members.length);
  } catch (_) {
    return null;
  }
}
