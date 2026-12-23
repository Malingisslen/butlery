// lib/views/more/more_view.dart
//
// The shell's fourth tab, the hub for everything that is not in the bottom
// bar (Mer, omtänkt, approved by Malin 2026-10-10; mockup
// https://claude.ai/artifact/DgYQzTN2nmHNRMQoJZEWiM). On top the user's own
// profile, then a band while changes wait to sync, then four sections. There
// is no Inställningar level and no profile menu behind an avatar: what they
// held lives under the four rows of Konto & app.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import 'package:butlery/widgets/common/list/card_row.dart';
import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/services/unified/friends/friends_service_roles.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/butlery_search_box.dart';
import 'package:butlery/widgets/common/butlery_top_bar.dart';
import 'package:butlery/widgets/more/more_search.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/layout/butlery_page.dart';
import 'package:butlery/widgets/common/layout/detail_pane.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';
import 'package:butlery/widgets/common/press_fill.dart';
import 'package:butlery/widgets/common/avatar_circle.dart';
import 'package:butlery/widgets/common/surfaces/butlery_card_surface.dart';
import 'package:butlery/widgets/common/sync/sync_queue_indicator.dart';
import 'package:butlery/widgets/guest/guest_account_sheet.dart';
import 'package:butlery/widgets/guest/guest_band.dart';
import 'package:butlery/widgets/guest/guest_builder.dart';

class MoreView extends StatefulWidget {
  const MoreView({super.key});

  /// The key of the row that opens [route]. Identity is the destination.
  static Key rowKey(String route) => ValueKey<String>('more-row-$route');

  @override
  State<MoreView> createState() => _MoreViewState();
}

class _MoreViewState extends State<MoreView> {
  final _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      GuestBuilder(builder: (context, isGuest) => _build(context, isGuest));

  Widget _build(BuildContext context, bool isGuest) {
    final l10n = context.l10n;
    final pane = DetailPaneScope.maybeOf(context);

    // A guest has no account to do these with: the row says so and opens the
    // sheet that offers one.
    ButleryListRow row(
      String label,
      String route, {
      String? subtitle,
      String? value,
      int count = 0,
      String? countLabel,
      bool namesBack = false,
      bool needsAccount = false,
    }) {
      final locked = isGuest && needsAccount;
      return ButleryListRow(
        key: MoreView.rowKey(route),
        identifier: 'more-row-$route',
        label: label,
        subtitle: subtitle,
        value: locked ? l10n.guestRequiresAccount : value,
        count: count,
        countLabel: countLabel,
        // Null outside a two-pane host, so a phone's rows carry no selected state.
        selected: pane?.isSelected(route),
        onTap: locked
            ? () => showGuestAccountSheet(context, GuestAccountReason.together)
            : () => openDetail(
                context,
                route,
                arguments: namesBack ? l10n.moreTitle : null,
              ),
      );
    }

    return ButleryPage.rot(
      title: l10n.moreTitle,
      body: ListView(
        padding: EdgeInsetsDirectional.symmetric(
          horizontal: ButleryTopBar.sideMargin(context),
          vertical: AppDimensions.space8,
        ),
        children: [
          if (isGuest)
            const GuestBand(
              padding: EdgeInsets.symmetric(
                vertical: AppDimensions.space8,
              ),
            )
          else
            const _ProfileRow(),
          // "Mer → Väntar på synk", only while
          // something is waiting.
          QueueCountsBuilder(
            builder: (context, counts) => counts.waiting > 0
                ? _SyncBand(
                    waiting: counts.waiting,
                    needsUser: counts.needsUser,
                  )
                : const SizedBox.shrink(),
          ),
          Padding(
            padding: const EdgeInsets.only(top: AppDimensions.space8),
            child: ButlerySearchBox(
              controller: _searchController,
              hintText: l10n.moreSearchHint,
              onChanged: (value) => setState(() => _query = value),
            ),
          ),
          if (_query.trim().isNotEmpty)
            MoreSearchResults(query: _query, isGuest: isGuest)
          else ...[
            ButleryListSection(
              title: l10n.moreSectionTogether,
              rows: [
                row(l10n.moreNotifications, Routes.notifications),
                row(
                  l10n.messagingTitle,
                  Routes.messages,
                  needsAccount: true,
                ),
                // BUT-2306: a friend request was only visible inside
                // Vänner & grupper, under "Hitta vänner".
                _IncomingRequestsCount(
                  builder: (context, count) => row(
                    l10n.socialFriendsAndGroups,
                    Routes.friends,
                    count: count,
                    countLabel: l10n.syncQueueNeedsYouHeader(count),
                    needsAccount: true,
                  ),
                ),
                row(
                  l10n.profileSharedWithMe,
                  Routes.shared,
                  needsAccount: true,
                ),
              ],
            ),
            ButleryListSection(
              title: l10n.moreSectionHousehold,
              rows: [
                row(
                  l10n.moreFamily,
                  Routes.settingsFamily,
                  needsAccount: true,
                  namesBack: true,
                ),
                row(
                  l10n.moreAllergens,
                  Routes.settingsAllergens,
                  namesBack: true,
                ),
              ],
            ),
            ButleryListSection(
              title: l10n.moreSectionKitchen,
              rows: [
                row(
                  l10n.morePersonalTags,
                  Routes.settingsPersonalTags,
                  namesBack: true,
                ),
                row(l10n.cookHistoryTitle, Routes.cookHistory),
                row(l10n.moreCollectionStats, Routes.collectionStats),
                row(l10n.trashTitle, Routes.settingsTrash),
              ],
            ),
            ButleryListSection(
              title: l10n.moreSectionAppAccount,
              rows: [
                row(
                  l10n.settingsAccountAreaTitle,
                  Routes.settingsAccount,
                  subtitle: l10n.settingsAccountAreaSubtitle,
                  value: isGuest ? l10n.guestAccountValue : null,
                ),
                row(
                  l10n.settingsPrivacyAreaTitle,
                  Routes.settingsPrivacy,
                  subtitle: l10n.settingsPrivacyAreaSubtitle,
                ),
                row(
                  l10n.settingsAppTitle,
                  Routes.settings,
                  subtitle: l10n.settingsAppSubtitle,
                ),
                row(
                  l10n.settingsHelpTitle,
                  Routes.settingsHelp,
                  subtitle: l10n.settingsHelpSubtitle,
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// The user's avatar and name, leading to Profil. Without a user service (a
/// test host) it shows the fallback name.
class _ProfileRow extends StatefulWidget {
  const _ProfileRow();

  @override
  State<_ProfileRow> createState() => _ProfileRowState();
}

class _ProfileRowState extends State<_ProfileRow> {
  OwnProfileReader? _userService;

  DetailPaneController? _offeredTo;

  @override
  void initState() {
    super.initState();
    _userService = ServiceLocator.tryGet<OwnProfileReader>();
  }

  // MoreView offers Din profil as the first page; it lives here because
  // this is the one stateful part of the hub. Re-offered when the pane
  // appears, never over a pick.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final pane = DetailPaneScope.maybeOf(context);
    if (pane == null || identical(pane, _offeredTo)) return;
    _offeredTo = pane;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      pane.offerFirst(
        const RouteSettings(name: Routes.profileEdit),
        key: Routes.profileEdit,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final users = _userService;
    if (users == null) return _build(context, null);
    return ListenableBuilder(
      listenable: users,
      builder: (context, _) => _build(context, users),
    );
  }

  Widget _build(BuildContext context, OwnProfileReader? users) {
    final cs = Theme.of(context).colorScheme;
    final l10n = context.l10n;
    final name = users?.currentDisplayName;
    final shownName = (name == null || name.trim().isEmpty)
        ? l10n.moreProfileFallbackName
        : name;
    final selected = DetailPaneScope.maybeOf(
      context,
    )?.isSelected(Routes.profileEdit);
    return ButleryCardSurface(
      clipBehavior: Clip.antiAlias,
      child: Semantics(
        container: true,
        button: true,
        selected: selected,
        identifier: 'more-row-${Routes.profileEdit}',
        child: Material(
          color: selected == true
              ? cs.surfaceContainerHighest
              : Colors.transparent,
          child: PressFill(
            surface: PressSurface.base,
            child: InkWell(
              key: MoreView.rowKey(Routes.profileEdit),
              onTap: () => openDetail(context, Routes.profileEdit),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppDimensions.space16,
                  vertical: AppDimensions.space12,
                ),
                child: Row(
                  children: [
                    ExcludeSemantics(
                      child: AvatarCircle(
                        imageUrl: users?.currentUserProfile?.avatarUrl,
                        displayName: shownName,
                        size: AvatarCircleSize.header,
                      ),
                    ),
                    const SizedBox(width: AppDimensions.space12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            shownName,
                            style: AppTextStyles.titleMedium.copyWith(
                              color: cs.onSurface,
                            ),
                          ),
                          Text(
                            l10n.moreProfileSubtitle,
                            style: AppTextStyles.captionBase.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const ButleryChevron(),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// "N ändringar väntar på synk" on surface.raised, with a count only when
/// some of them need the user (PQ-04 = B).
class _SyncBand extends StatelessWidget {
  const _SyncBand({required this.waiting, required this.needsUser});

  final int waiting;
  final int needsUser;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final l10n = context.l10n;
    final radius = BorderRadius.circular(AppDimensions.radiusControl);
    return Padding(
      padding: const EdgeInsets.only(top: AppDimensions.space8),
      child: Semantics(
        container: true,
        button: true,
        identifier: 'more-row-${Routes.syncQueue}',
        value: needsUser > 0 ? l10n.syncQueueNeedsYouHeader(needsUser) : null,
        child: Material(
          color: cs.surfaceContainerHighest,
          borderRadius: radius,
          child: PressFill(
            surface: PressSurface.raised,
            child: InkWell(
              key: MoreView.rowKey(Routes.syncQueue),
              borderRadius: radius,
              onTap: () => Navigator.of(
                context,
              ).pushNamed(Routes.syncQueue, arguments: l10n.moreTitle),
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  minHeight: AppDimensions.minTouchTarget,
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppDimensions.space12,
                    vertical: AppDimensions.space8,
                  ),
                  child: Row(
                    children: [
                      ExcludeSemantics(
                        child: ButleryIcon(
                          ButleryIcons.refreshCw,
                          color: cs.onSurface,
                        ),
                      ),
                      const SizedBox(width: AppDimensions.syncBandIconGap),
                      Expanded(
                        child: Text(
                          l10n.moreSyncBand(waiting),
                          style: AppTextStyles.bodySmall.copyWith(
                            color: cs.onSurface,
                          ),
                        ),
                      ),
                      if (needsUser > 0) ...[
                        ExcludeSemantics(
                          child: SaffronCount(count: needsUser),
                        ),
                        const SizedBox(width: AppDimensions.space8),
                      ],
                      const ButleryChevron(),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Rebuilds with the number of friend requests waiting for the user, live.
/// Without the friends service (a test host) it stays at zero.
class _IncomingRequestsCount extends StatefulWidget with ButleryFullBleedRow {
  const _IncomingRequestsCount({required this.builder});

  final Widget Function(BuildContext context, int count) builder;

  @override
  State<_IncomingRequestsCount> createState() => _IncomingRequestsCountState();
}

class _IncomingRequestsCountState extends State<_IncomingRequestsCount> {
  StreamSubscription<Object?>? _subscription;
  int _count = 0;

  @override
  void initState() {
    super.initState();
    final friends = ServiceLocator.tryGet<FriendsReader>();
    if (friends == null) return;
    _count = friends.incomingRequests.length;
    _subscription = friends.stateStream.listen(
      (_) {
        final count = friends.incomingRequests.length;
        if (mounted && count != _count) setState(() => _count = count);
      },
      onError: (Object _) {},
    );
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _count);
}
