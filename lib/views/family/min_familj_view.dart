import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/distinct_initials.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/diner_profile.dart';
import 'package:butlery/services/household_service.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/family/min_familj_viewmodel.dart';
import 'package:butlery/views/family/family_member_form_view.dart';
import 'package:butlery/views/family/family_widgets.dart';
import 'package:butlery/views/family/household_portions_sheet.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/layout/butlery_page.dart';
import 'package:butlery/widgets/common/layout/page_rule.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';
import 'package:butlery/widgets/common/state_widget.dart';
import 'package:butlery/widgets/social/household_allergens_sheet.dart';

/// "Familj & hushåll": who the household is, how many portions recipes open
/// with, and how allergies apply to everyone (Mer, omtänkt del 2).
class MinFamiljView extends StatelessWidget {
  const MinFamiljView({this.backTo, super.key});

  final String? backTo;

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => MinFamiljViewModel()..load(),
      child: _MinFamiljContent(backTo: backTo),
    );
  }
}

class _MinFamiljContent extends StatelessWidget {
  const _MinFamiljContent({required this.backTo});

  final String? backTo;

  Future<void> _openForm(
    BuildContext context, {
    DinerProfile? existing,
  }) async {
    final vm = context.read<MinFamiljViewModel>();
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => FamilyMemberFormView(existing: existing),
      ),
    );
    if (saved == true && context.mounted) {
      await vm.load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final vm = context.watch<MinFamiljViewModel>();
    final cs = Theme.of(context).colorScheme;

    return ButleryPage.undersida(
      title: l10n.familyTitle,
      backTo: backTo,
      body: vm.isLoading
          // The plate line says what it fetches.
          ? StateWidget.loading(message: l10n.loadingFamily)
          : (vm.hasError && vm.householdId == null)
          ? StateWidget.error(
              message: vm.error!,
              onAction: () => vm.load(),
            )
          : ListView(
              padding: ButleryPageBody.margin(
                context,
                bottom: AppDimensions.space24,
              ),
              children: [
                const SizedBox(height: AppDimensions.space8),
                Text(
                  l10n.familyIntro,
                  style: AppTextStyles.bodySmall.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: AppDimensions.space16),
                const PageRule.inline(),
                _peopleSection(context, vm, l10n),
                ButleryListSection(
                  title: l10n.familyMealsSection,
                  rows: const [_PortionsRow()],
                ),
                const _HouseholdAllergenSection(),
              ],
            ),
    );
  }

  /// Accounts and guests without an account are one list of people.
  Widget _peopleSection(
    BuildContext context,
    MinFamiljViewModel vm,
    AppLocalizations l10n,
  ) {
    final initials = distinctInitials([
      for (final a in vm.accounts) a.displayName,
      for (final p in vm.familyMembers) p.name,
    ]);
    return ButleryListSection(
      title: l10n.familyPeopleSection,
      rows: [
        for (var i = 0; i < vm.accounts.length; i++)
          FamilyAccountRow(
            member: vm.accounts[i],
            isAdmin: vm.isAdmin(vm.accounts[i].memberId),
            isCurrentUser: vm.isCurrentUser(vm.accounts[i].memberId),
            initials: initials[i],
          ),
        for (var i = 0; i < vm.familyMembers.length; i++)
          FamilyMemberRow(
            profile: vm.familyMembers[i],
            onTap: () => _openForm(context, existing: vm.familyMembers[i]),
            initials: initials[vm.accounts.length + i],
          ),
        Padding(
          padding: const EdgeInsets.only(top: AppDimensions.space16),
          child: ActionButtons.outlinedButton(
            context,
            label: l10n.familyAddMemberRow,
            icon: ButleryIcons.plus,
            isExpanded: true,
            onPressed: () => _openForm(context),
          ),
        ),
      ],
    );
  }
}

/// The default portions, read from the profile and redrawn when a save in
/// the sheet lands.
class _PortionsRow extends StatefulWidget {
  const _PortionsRow();

  @override
  State<_PortionsRow> createState() => _PortionsRowState();
}

class _PortionsRowState extends State<_PortionsRow> {
  late final OwnProfileReader _userService;

  @override
  void initState() {
    super.initState();
    _userService = ServiceLocator.get<OwnProfileReader>();
    _userService.addListener(_onProfileChanged);
  }

  @override
  void dispose() {
    _userService.removeListener(_onProfileChanged);
    super.dispose();
  }

  void _onProfileChanged() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final size = _userService.currentUserProfile?.householdSize;
    return ButleryListRow(
      label: l10n.householdPortionsTitle,
      value: size?.toString() ?? l10n.householdSizeRecipeDefault,
      onTap: () => showHouseholdPortionsSheet(context),
    );
  }
}

/// The row that opens the household allergen switches, shown only to someone
/// with a household.
class _HouseholdAllergenSection extends StatefulWidget {
  const _HouseholdAllergenSection();

  @override
  State<_HouseholdAllergenSection> createState() =>
      _HouseholdAllergenSectionState();
}

class _HouseholdAllergenSectionState extends State<_HouseholdAllergenSection> {
  HouseholdService? _householdService;

  @override
  void initState() {
    super.initState();
    _householdService = ServiceLocator.tryGet<HouseholdService>();
  }

  @override
  Widget build(BuildContext context) {
    if (!(_householdService?.hasHousehold ?? false)) {
      return const SizedBox.shrink();
    }
    return ButleryListSection(
      rows: [
        ButleryListRow(
          key: const ValueKey('family-allergens-row'),
          label: context.l10n.familyAllergiesSection,
          leading: ButleryIcons.shieldCheck,
          onTap: () => showHouseholdAllergensSheet(context),
        ),
      ],
    );
  }
}
