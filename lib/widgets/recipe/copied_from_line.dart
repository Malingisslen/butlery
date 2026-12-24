import 'package:flutter/material.dart';

import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/services/unified/friends/friends_service_roles.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';

/// "Från Anna" on a recipe that is a copy of someone else's (BUT-2660). The
/// copy holds the person's uid and never their name, so the name is looked up:
/// among the friends already in memory, else their profile. No name, or the
/// person blocked or hidden by a moderator, and no line. It links to the profile of a friend.
class CopiedFromLine extends StatefulWidget {
  const CopiedFromLine({required this.userId, super.key});

  final String userId;

  @override
  State<CopiedFromLine> createState() => _CopiedFromLineState();
}

class _CopiedFromLineState extends State<CopiedFromLine> {
  UserProfile? _person;
  bool _isFriend = false;

  @override
  void initState() {
    super.initState();
    _lookUp();
  }

  @override
  void didUpdateWidget(CopiedFromLine oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.userId != widget.userId) {
      _person = null;
      _isFriend = false;
      _lookUp();
    }
  }

  Future<void> _lookUp() async {
    final userId = widget.userId;
    try {
      final friends = ServiceLocator.tryGet<FriendsReader>();
      if (friends?.blockedUsers.contains(userId) ?? false) return;
      final friend = friends?.friendByUid(userId);
      final person =
          friend ??
          await ServiceLocator.tryGet<ProfileDirectory>()?.getUserProfile(
            userId,
          );
      if (!mounted || userId != widget.userId) return;
      if (person == null || person.isHidden) return;
      setState(() {
        _person = person;
        _isFriend = friend != null;
      });
    } catch (e) {
      AppLogger.warning('Name of a copy\'s origin not read: ${e.runtimeType}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final person = _person;
    final name = (person?.displayName.trim()).orEmpty();
    if (name.isEmpty) return const SizedBox.shrink();
    final label = context.l10n.recipeFromPerson(name);
    return _isFriend
        ? ButleryTextButton(
            label: label,
            dense: true,
            onPressed: () => Navigator.pushNamed(
              context,
              Routes.friendProfile,
              arguments: person,
            ),
          )
        : Text(
            label,
            style: AppTextStyles.bodyMedium.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          );
  }
}
