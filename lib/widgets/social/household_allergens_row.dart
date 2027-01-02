// The household allergy row on Mitt hushåll: one row that opens the sheet with
// the allergy switches and says how many of them are on.
import 'package:flutter/material.dart';
import 'package:butlery/core/utils/logger.dart';

import 'package:butlery/core/di/household_links_from_locator.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/services/family/household_allergen_sharing_state.dart';
import 'package:butlery/services/household_service.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';
import 'package:butlery/widgets/social/household_allergens_sheet.dart';

class HouseholdAllergensRow extends StatefulWidget {
  const HouseholdAllergensRow({this.resolveSharing, super.key});

  /// Replaces the real read of the member's sharing state, for tests.
  @visibleForTesting
  final Future<HouseholdAllergenSharingState?> Function()? resolveSharing;

  @override
  State<HouseholdAllergensRow> createState() => _HouseholdAllergensRowState();
}

class _HouseholdAllergensRowState extends State<HouseholdAllergensRow> {
  HouseholdService? _householdService;
  late final OwnProfileReader _userService;
  HouseholdAllergenSharingState? _sharing;
  bool _resolved = false;

  @override
  void initState() {
    super.initState();
    _householdService = ServiceLocator.tryGet<HouseholdService>();
    _userService = ServiceLocator.get<OwnProfileReader>();
    _userService.addListener(_onProfileChanged);
    _ensureHouseholdAndSharing();
  }

  Future<void> _ensureHouseholdAndSharing() async {
    final service = _householdService;
    if (service != null) {
      await ensureHouseholdFriendsReady().catchError((Object error) {
        AppLogger.warning(
          'Household roster unavailable (${error.runtimeType})',
        );
      });
      await service.checkHousehold();
      if (mounted) setState(() {});
    }
    await _resolveSharing();
  }

  @override
  void dispose() {
    _userService.removeListener(_onProfileChanged);
    super.dispose();
  }

  void _onProfileChanged() {
    if (mounted) setState(() {});
  }

  // The count shows once the sharing answer is in, so it never shows a number
  // that the sheet then contradicts.
  Future<void> _resolveSharing() async {
    final sharing =
        await (widget.resolveSharing ??
            () => resolveHouseholdAllergenSharingState(
              householdLinksFromLocator(),
            ))();
    if (!mounted) return;
    setState(() {
      _sharing = sharing;
      _resolved = true;
    });
  }

  /// "On of total" over the switches the sheet shows: the filter always, the
  /// per-meal choice only while the filter is on, sharing only where its row
  /// is shown.
  ({int on, int total}) _count() {
    final profile = _userService.currentUserProfile;
    final filterOn = profile?.useHouseholdAllergens ?? true;
    final scopeOn = filterOn && (profile?.useMealAllergenScope ?? false);
    final sharingOn = _sharing?.isSharing ?? false;
    final total = 1 + (filterOn ? 1 : 0) + (_sharing != null ? 1 : 0);
    final on = (filterOn ? 1 : 0) + (scopeOn ? 1 : 0) + (sharingOn ? 1 : 0);
    return (on: on, total: total);
  }

  Future<void> _open() async {
    await showHouseholdAllergensSheet(context);
    if (mounted) await _resolveSharing();
  }

  @override
  Widget build(BuildContext context) {
    if (!(_householdService?.hasHousehold ?? false)) {
      return const SizedBox.shrink();
    }
    final count = _count();
    return ButleryListSection(
      rows: [
        ButleryListRow(
          key: const ValueKey('family-allergens-row'),
          label: context.l10n.familyAllergiesSection,
          subtitle: _resolved
              ? context.l10n.familyAllergiesCount(count.on, count.total)
              : null,
          leading: ButleryIcons.shieldCheck,
          onTap: _open,
        ),
      ],
    );
  }
}
