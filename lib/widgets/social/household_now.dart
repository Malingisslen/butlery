import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/stored_display_name.dart';
import 'package:butlery/models/cooking/cooking_session.dart';
import 'package:butlery/models/friend_category.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/services/offline_service.dart';
import 'package:butlery/services/unified/friends/friends_service_roles.dart';
import 'package:butlery/services/unified/operations/cooking/cooking_session_module.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/layout/word_fit.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';
import 'package:butlery/widgets/common/press_fill.dart';
import 'package:butlery/widgets/cooking/cooking_session_card.dart';
import 'package:butlery/widgets/cooking/cooking_session_stream.dart';
import 'package:butlery/widgets/social/family_presence_bar.dart';
import 'package:butlery/widgets/social/household_now_sheet.dart';
import 'package:butlery/widgets/user/user_avatar_widgets.dart';

const int _kMaxFaces = 3;
const double _kFaceSize = 28;

/// The household row under Hem's greeting: who is online and who is cooking,
/// as one low line that opens the "Hushållet just nu" sheet. Hidden while
/// nobody is online and nobody is cooking.
class HemHousehold extends StatefulWidget {
  const HemHousehold({super.key});

  @override
  State<HemHousehold> createState() => _HemHouseholdState();
}

class _HemHouseholdState extends State<HemHousehold> {
  final CookingSessionStreamHolder _sessionsHolder =
      CookingSessionStreamHolder();

  @override
  void dispose() {
    _sessionsHolder.dispose();
    super.dispose();
  }

  /// The merged stream over every friend group the user is in, or null when
  /// there is nothing to watch.
  Stream<List<CookingSession>>? _sessionsStream() {
    final module = ServiceLocator.tryGet<CookingSessionModule>();
    final friends = ServiceLocator.tryGet<FriendsReader>();
    final userId = friends?.currentUserId;
    if (module == null || friends == null || userId == null) return null;

    final groups = friends.categoriesList
        .where(
          (FriendCategory c) =>
              c.ownerId == userId || c.friendUserIds.contains(userId),
        )
        .map((g) => g.id)
        .toList(growable: false);
    if (groups.isEmpty) return null;

    final offlineService = ServiceLocator.tryGet<OfflineService>();
    _sessionsHolder.refresh(
      module,
      groups,
      userId,
      // BUT-1360: keep the last-known sessions while offline.
      isOffline: () => offlineService != null && !offlineService.isOnline,
    );
    return _sessionsHolder.stream;
  }

  @override
  Widget build(BuildContext context) {
    final sessionsStream = _sessionsStream();
    return FamilyPresenceBar(
      builder: (context, online) {
        if (sessionsStream == null) {
          return HemHouseholdRow(online: online, sessions: const []);
        }
        return StreamBuilder<List<CookingSession>>(
          stream: sessionsStream,
          builder: (_, snapshot) => HemHouseholdRow(
            online: online,
            sessions: snapshot.data ?? const <CookingSession>[],
          ),
        );
      },
    );
  }
}

/// The row itself: up to three faces with a green dot, then the one line.
class HemHouseholdRow extends StatelessWidget {
  const HemHouseholdRow({
    required this.online,
    required this.sessions,
    super.key,
  });

  final List<UserProfile> online;
  final List<CookingSession> sessions;

  @override
  Widget build(BuildContext context) {
    if (online.isEmpty && sessions.isEmpty) return const SizedBox.shrink();
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;

    final String text;
    if (sessions.isEmpty) {
      text = l10n.familyPresenceTitle;
    } else {
      final primary = sessions.first;
      final names = sessions
          .where((s) => s.recipeId == primary.recipeId)
          .map((s) => storedNameOr(s.userName, l10n.displayUnknownUser))
          .toList(growable: false);
      text = l10n.hushallNuRowCooking(
        composeCookingLine(l10n, names, primary.recipeTitle),
      );
    }

    final faces = online.take(_kMaxFaces).toList(growable: false);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppDimensions.layoutMargin,
        AppDimensions.space8,
        AppDimensions.layoutMargin,
        0,
      ),
      child: Semantics(
        button: true,
        label: '$text. ${l10n.hushallNuTitle}',
        child: ExcludeSemantics(
          child: Material(
            color: Colors.transparent,
            child: PressFill(
              surface: PressSurface.base,
              child: InkWell(
                onTap: () => showHemHouseholdSheet(
                  context,
                  online: online,
                  sessions: sessions,
                ),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: AppDimensions.minTouchTarget,
                  ),
                  child: Row(
                    children: [
                      if (faces.isNotEmpty) ...[
                        for (final p in faces)
                          Padding(
                            padding: const EdgeInsetsDirectional.only(
                              end: AppDimensions.space4,
                            ),
                            child: UserAvatarWidgets.avatar(
                              imageUrl: p.avatarUrl,
                              displayName: p.displayName,
                              explicitSize: _kFaceSize,
                              showStatus: true,
                              isOnline: true,
                              announceName: false,
                            ),
                          ),
                        const SizedBox(width: AppDimensions.space8),
                      ],
                      Expanded(
                        child: Text(
                          text,
                          style: AppTextStyles.bodyMedium.copyWith(
                            color: cs.onSurface,
                          ),
                          maxLines: isLargeText(context) ? 3 : 1,
                          overflow: TextOverflow.ellipsis,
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
      ),
    );
  }
}
