/// "Blir det bjudning på lördag?" (BUT-2546, V-247): the quiet card on top of
/// a week whose wish counted more than those who live there. It asks once per
/// day and week and never holds anything up.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import 'package:butlery/core/di/leftover_dinners_from_locator.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/party_ask_store.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/menu/household_week_viewmodel.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/common/cards/styled_card.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/surfaces/butlery_disc.dart';
import 'package:butlery/widgets/menu/party/party_day_sheet.dart';
import 'package:butlery/widgets/menu/party/party_entry.dart';

class PartyAskCard extends StatefulWidget {
  const PartyAskCard({
    super.key,
    this.partyEnabled = partyDinnerEnabled,
    this.householdSize = leftoverHouseholdSize,
    this.userId = _signedIn,
    this.store = const PartyAskStore(),
  });

  final bool Function() partyEnabled;
  final int? Function(WeeklyMenuPlan week) householdSize;
  final String? Function() userId;
  final PartyAskStore store;

  static String? _signedIn() =>
      ServiceLocator.tryGet<PermissionService>()?.currentUserId;

  @override
  State<PartyAskCard> createState() => _PartyAskCardState();
}

class _PartyAskCardState extends State<PartyAskCard> {
  Set<String>? _posts;
  String? _userId;

  /// The wish whose counts have been noted; a later one is noted anew.
  ParsedMenuRequest? _noted;

  @override
  void initState() {
    super.initState();
    if (!widget.partyEnabled()) return;
    final userId = _userId = widget.userId();
    if (userId == null || userId.isEmpty) return;
    unawaited(
      widget.store.read(userId).then((posts) {
        if (mounted) setState(() => _posts = posts);
      }),
    );
  }

  static String _key(String weekId, DayOfWeek day) => '$weekId|${day.name}';

  void _add(String post) {
    if (_posts!.add(post)) {
      unawaited(widget.store.write(_userId!, _posts!));
    }
  }

  bool _moreThanHome(WeeklyMenuPlan plan, DayOfWeek day) {
    final count = plan.eaterCountFor(day, MealSlot.middag);
    final home = widget.householdSize(plan);
    return count != null && home != null && count > home;
  }

  /// Notes the days the latest wish counted past the household, once the
  /// week on screen holds those counts.
  void _note(WeeklyMenuPlanViewModel vm, WeeklyMenuPlan plan) {
    final request = vm.lastParsedRequest;
    if (request == null || identical(request, _noted)) return;
    for (final pin in request.eaterCounts) {
      if (pin.isParty || pin.mealType != 'middag') continue;
      if (pin.weekdayIndex < 1 || pin.weekdayIndex > 7) continue;
      final day = DayOfWeek.values[pin.weekdayIndex - 1];
      if (plan.eaterCountFor(day, MealSlot.middag) != pin.count) continue;
      if (!_moreThanHome(plan, day)) continue;
      _noted = request;
      _add('${_key(plan.id, day)}|ask');
    }
  }

  /// The first day still to be asked about.
  DayOfWeek? _day(WeeklyMenuPlan plan) {
    for (final day in DayOfWeek.values) {
      final key = _key(plan.id, day);
      if (!_posts!.contains('$key|ask') || _posts!.contains('$key|done')) {
        continue;
      }
      // A party made some other way answers the question too.
      if (plan.isPartyOn(day)) {
        _add('$key|done');
        continue;
      }
      if (dayHasPassed(plan, day) || plan.hasBoxAt(day, MealSlot.middag)) {
        continue;
      }
      if (_moreThanHome(plan, day)) return day;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    if (_posts == null) return const SizedBox.shrink();
    final vm = context.watch<WeeklyMenuPlanViewModel>();
    final household = context.watch<HouseholdWeekViewModel?>();
    final plan = vm.plan;
    if (plan == null || !partyAllowed(vm, household) || vm.selectionMode) {
      return const SizedBox.shrink();
    }
    _note(vm, plan);
    final day = _day(plan);
    if (day == null) return const SizedBox.shrink();

    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    final count = plan.eaterCountFor(day, MealSlot.middag)!;
    final dayName = partyDayName(context, plan, day);
    void answered() => setState(() => _add('${_key(plan.id, day)}|done'));
    return Padding(
      padding: AppDimensions.responsiveContentPadding(
        context,
      ).copyWith(top: AppDimensions.space12, bottom: 0),
      child: StyledCard(
        key: const ValueKey('party-ask-card'),
        padding: const EdgeInsets.all(AppDimensions.space12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: AppDimensions.space12,
          children: [
            ButleryDisc(
              size: AppDimensions.space32,
              color: cs.surfaceContainerHighest,
              child: Center(
                child: ButleryIcon(
                  ButleryIcons.users,
                  size: AppDimensions.iconSizeM,
                  color: cs.onSurface,
                ),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    l10n.partyAskTitle(dayName),
                    style: AppTextStyles.titleMedium,
                  ),
                  Text(
                    l10n.partyAskBody(count),
                    style: AppTextStyles.captionBase.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                  Wrap(
                    alignment: WrapAlignment.end,
                    spacing: AppDimensions.space8,
                    children: [
                      ButleryTextButton(
                        label: l10n.commonNo,
                        tone: ButleryTextButtonTone.neutral,
                        onPressed: () {
                          answered();
                          SnackBarUtils.showInfo(
                            context,
                            l10n.partyAskKept(
                              toBeginningOfSentenceCase(dayName),
                              count,
                            ),
                          );
                        },
                      ),
                      ButleryTextButton(
                        label: l10n.partyAskYes,
                        tone: ButleryTextButtonTone.link,
                        onPressed: () {
                          // Before the card goes, its context makes the party.
                          unawaited(
                            makeAndOpenParty(
                              context,
                              vm: vm,
                              day: day,
                              household: household,
                            ),
                          );
                          answered();
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
