import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/distinct_initials.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/diner_profile.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/family/home_household_viewmodel.dart';
import 'package:butlery/viewmodels/family/min_familj_viewmodel.dart';
import 'package:butlery/views/family/family_member_form_view.dart';
import 'package:butlery/views/family/family_widgets.dart';
import 'package:butlery/views/family/home_household_section.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/layout/butlery_page.dart';
import 'package:butlery/widgets/common/list/butlery_disclosure_row.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';
import 'package:butlery/widgets/common/state_widget.dart';
import 'package:butlery/widgets/family/family_meals_section.dart';
import 'package:butlery/widgets/family/household_recipe_share_section.dart';
import 'package:butlery/widgets/family/leave_household_row.dart';
import 'package:butlery/widgets/social/household_allergens_row.dart';

/// "Familj & hushåll": who the household is, how many portions recipes open
/// with, and how allergies apply to everyone (Mer, omtänkt del 2).
class MinFamiljView extends StatelessWidget {
  const MinFamiljView({this.backTo, super.key});

  final String? backTo;

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => MinFamiljViewModel()..load()),
        ChangeNotifierProvider(create: (_) => HomeHouseholdViewModel()..load()),
      ],
      child: _MinFamiljContent(backTo: backTo),
    );
  }
}

class _MinFamiljContent extends StatefulWidget {
  const _MinFamiljContent({required this.backTo});

  final String? backTo;

  @override
  State<_MinFamiljContent> createState() => _MinFamiljContentState();
}

class _MinFamiljContentState extends State<_MinFamiljContent> {
  // People stay in sight; the rest folds so the page opens short.
  bool _peopleOpen = true;
  bool _mealsOpen = false;
  bool _shareOpen = false;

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
      backTo: widget.backTo,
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
                  style: AppTextStyles.captionBase.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: AppDimensions.space16),
                _peopleSection(context, vm, l10n),
                const SizedBox(height: AppDimensions.space16),
                const HomeHouseholdSection(),
                FamilyMealsSection(
                  householdId: vm.householdId,
                  expanded: _mealsOpen,
                  onToggle: () => setState(() => _mealsOpen = !_mealsOpen),
                ),
                const HouseholdAllergensRow(),
                HouseholdRecipeShareSection(
                  expanded: _shareOpen,
                  onToggle: () => setState(() => _shareOpen = !_shareOpen),
                ),
                if (vm.leaveGroupId case final groupId?)
                  LeaveHouseholdRow(groupId: groupId),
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
    final count = vm.accounts.length + vm.familyMembers.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ButleryDisclosureRow(
          title: l10n.familyPeopleSection,
          summary: l10n.familyPeopleCount(count),
          expanded: _peopleOpen,
          identifier: 'family-people',
          onTap: () => setState(() => _peopleOpen = !_peopleOpen),
        ),
        if (_peopleOpen) _peopleList(context, vm, l10n, initials),
      ],
    );
  }

  Widget _peopleList(
    BuildContext context,
    MinFamiljViewModel vm,
    AppLocalizations l10n,
    List<String> initials,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ButleryListSection(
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
                onTap: vm.isTeen && vm.familyMembers[i].isMinor
                    ? null
                    : () => _openForm(context, existing: vm.familyMembers[i]),
                initials: initials[vm.accounts.length + i],
              ),
          ],
        ),
        if (vm.isTeen && vm.familyMembers.any((p) => p.isMinor))
          Padding(
            padding: const EdgeInsets.only(top: AppDimensions.space8),
            child: Text(
              l10n.familyChildrenAdultsOnly,
              style: AppTextStyles.captionText.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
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
