import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';

import 'package:butlery/core/base/base_service.dart';
import 'package:butlery/models/household.dart';
import 'package:butlery/models/menu/usual_weeks.dart';
import 'package:butlery/models/menu/usual_weeks_serialization.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/repositories/interfaces/usual_weeks_repository.dart';
import 'package:butlery/services/family/own_households.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';

/// What is known of the usual weeks that apply to the signed-in person.
sealed class UsualWeeksState {
  const UsualWeeksState();
}

/// Not known yet. A view shows no usual week's name meanwhile.
class UsualWeeksNotRead extends UsualWeeksState {
  const UsualWeeksNotRead();
}

/// The settings or the household could not be read.
class UsualWeeksUnreadable extends UsualWeeksState {
  const UsualWeeksUnreadable();
}

/// The usual weeks as they were at one moment. A sheet that changes them holds
/// on to the one it opened with and hands it to [UsualWeeksService.save], since
/// a save must name the copy it was made from.
class UsualWeeksKnown extends UsualWeeksState {
  const UsualWeeksKnown({
    required this.accountId,
    required this.household,
    required this.own,
    required this.mayShare,
  });

  final String accountId;

  /// The household whose week applies to the person, with usual weeks or not;
  /// null when they plan alone.
  final Household? household;

  /// What the person's own account holds. It stays while a household's apply.
  final SavedUsualWeeks own;

  /// Whether the person may keep two or more, which in a household are shared
  /// and changed by adults.
  final bool mayShare;

  /// Whether the person may change the weeks in force.
  bool get mayChange => mayShare || !isShared;

  /// Whether the weeks in force are the household's.
  bool get isShared => household?.usualWeeks.usual != null;

  /// The weeks in force, or null when none are saved.
  UsualWeeks? get usual => household?.usualWeeks.usual ?? own.usual;
}

enum UsualWeeksSave {
  /// Stored, or waiting for a connection.
  saved,

  /// Someone in the household saved usual weeks after the sheet opened.
  changedMeanwhile,

  /// The person may not, or the copy is older than what the server allows.
  refused,

  /// Anything else.
  failed,
}

/// The usual weeks that apply to whoever is signed in (BUT-2539): the
/// household's when its week applies to them and it has some saved, else their
/// own. Reads nothing itself; see [OwnHouseholds] and [OwnProfileReader].
class UsualWeeksService extends BaseService {
  UsualWeeksService({
    required UsualWeeksRepository repository,
    required OwnHouseholds households,
    required bool Function() householdWeekEnabled,
    required OwnProfileReader? Function() profiles,
    required OwnProfileEditor? Function() profileEditor,
    required Future<void> Function() rereadProfile,
  }) : _repository = repository,
       _households = households,
       _householdWeekEnabled = householdWeekEnabled,
       _profiles = profiles,
       _profileEditor = profileEditor,
       _rereadProfile = rereadProfile;

  final UsualWeeksRepository _repository;
  final OwnHouseholds _households;
  final bool Function() _householdWeekEnabled;
  final OwnProfileReader? Function() _profiles;
  final OwnProfileEditor? Function() _profileEditor;
  final Future<void> Function() _rereadProfile;

  @override
  String get serviceName => 'UsualWeeksService';

  @override
  Future<void> onInitialize() async => _households.start();

  /// Told when [state] may have changed.
  Listenable get changes => Listenable.merge([_households, _profiles()]);

  UsualWeeksState get state {
    final profile = _profiles()?.currentUserProfile;
    if (profile == null) return const UsualWeeksNotRead();
    if (!profile.settingsMerged) return const UsualWeeksUnreadable();
    if (!_householdWeekEnabled()) return _known(profile, null);
    if (_households.account != profile.uid || !_households.isCurrentAccount) {
      return const UsualWeeksNotRead();
    }
    return switch (_households.status) {
      OwnHouseholdsStatus.notRead => const UsualWeeksNotRead(),
      OwnHouseholdsStatus.failed => const UsualWeeksUnreadable(),
      OwnHouseholdsStatus.read => _known(profile, _households.active),
    };
  }

  static UsualWeeksKnown _known(UserProfile profile, Household? active) {
    final household = active != null && active.weekCanApplyFor(profile.uid)
        ? active
        : null;
    return UsualWeeksKnown(
      accountId: profile.uid,
      household: household,
      own: profile.usualWeeks,
      mayShare: household == null || profile.isAccountAdult,
    );
  }

  /// Tries again what could not be read: the settings, or the household, which
  /// is otherwise not read again until the next account event.
  Future<void> retryIfUnreadable() async {
    final profile = _profiles()?.currentUserProfile;
    if (profile == null) return;
    if (!profile.settingsMerged) await _rereadProfile();
    if (_households.status == OwnHouseholdsStatus.failed) _households.retry();
  }

  /// Stores [next] where it belongs: two or more with the household, a single
  /// one with the person. Bringing a household's down to one ends the sharing,
  /// and that one goes to the person's own account unless they have some there.
  ///
  /// [basis] is the [state] that [next] was made from. [roster] is everyone who
  /// can be away: the household as it is now, or the person's own family when
  /// they plan alone. Nobody else is stored.
  Future<UsualWeeksSave> save(
    UsualWeeksKnown basis,
    UsualWeeks next, {
    required Set<String> roster,
  }) => _typed('saveUsualWeeks', () async {
    if (!_isStill(basis.accountId) ||
        !basis.mayChange ||
        (!basis.mayShare && next.weeks.length > 1) ||
        next.weeks.length > UsualWeeks.maxWeeks) {
      return UsualWeeksSave.refused;
    }
    final sharedNow = _sharedNow(basis.household);
    if (!basis.isShared && sharedNow != null) {
      return UsualWeeksSave.changedMeanwhile;
    }
    // Ending the sharing takes every week away, also one added after the sheet
    // opened.
    if (basis.isShared &&
        next.weeks.length < 2 &&
        sharedNow != null &&
        !listEquals(sharedNow.weeks, basis.usual?.weeks)) {
      return UsualWeeksSave.changedMeanwhile;
    }
    final usual = _withRoster(next, roster);
    final household = basis.household;
    if (household != null && usual.weeks.length > 1) {
      await _repository.saveForHousehold(
        household,
        usual,
        epoch: household.usualWeeks.epoch,
      );
      return UsualWeeksSave.saved;
    }
    final own = basis.own;
    if (household == null || !basis.isShared) {
      return _storeOwn(
        basis,
        usual,
        (onLateRefusal) => _repository.saveForAccount(
          basis.accountId,
          usual,
          epoch: own.epoch,
          onLateRefusal: onLateRefusal,
        ),
      );
    }
    final kept = own.usual == null ? usual : null;
    return _storeOwn(
      basis,
      kept,
      (onLateRefusal) => _repository.endSharing(
        household,
        userId: basis.accountId,
        kept: kept,
        epoch: own.epoch,
        onLateRefusal: onLateRefusal,
      ),
    );
  });

  /// "Byt": sets the calendar week [weekKey] to [pick], [UsualWeeks.flip] or a
  /// usual week's id, and null takes its pick away. Only the picks that change
  /// are written.
  Future<UsualWeeksSave> setPick(String weekKey, String? pick) =>
      _typed('setUsualWeeksPick', () async {
        final known = state;
        if (known is! UsualWeeksKnown || !known.mayChange) {
          return UsualWeeksSave.refused;
        }
        final before = known.usual;
        if (before == null) return UsualWeeksSave.refused;
        final after = before.withPick(weekKey, pick, now: clock.now());
        if (after == before) return UsualWeeksSave.saved;
        final household = known.household;
        if (household != null && known.isShared) {
          await _repository.savePicksForHousehold(
            household,
            before: before,
            after: after,
          );
          return UsualWeeksSave.saved;
        }
        return _storeOwn(
          known,
          after,
          (onLateRefusal) => _repository.savePicksForAccount(
            known.accountId,
            before: before,
            after: after,
            onLateRefusal: onLateRefusal,
          ),
        );
      });

  /// Runs [write], which stores [stored] on the person's own account, or
  /// leaves the account as it is when that is null. The household is followed
  /// and needs none of this.
  Future<UsualWeeksSave> _storeOwn(
    UsualWeeksKnown basis,
    UsualWeeks? stored,
    Future<void> Function(void Function() onLateRefusal) write,
  ) async {
    final accountId = basis.accountId;
    // After a refusal the profile in memory is not what the server has.
    void reread() {
      if (_isStill(accountId)) unawaited(_rereadProfile());
    }

    try {
      await write(reread);
    } on UsualWeeksException {
      reread();
      rethrow;
    }
    if (stored != null) {
      _profileEditor()?.usualWeeksSaved(
        accountId,
        SavedUsualWeeks(usual: stored, epoch: basis.own.epoch),
      );
    }
    return UsualWeeksSave.saved;
  }

  bool _isStill(String accountId) =>
      _profiles()?.currentUserProfile?.uid == accountId;

  UsualWeeks? _sharedNow(Household? household) {
    final active = _households.active;
    return household != null && active?.id == household.id
        ? active?.usualWeeks.usual
        : null;
  }

  static UsualWeeks _withRoster(UsualWeeks usual, Set<String> roster) {
    final allowed = roster.take(UsualWeeks.maxPeople).toSet();
    return usual.weeks.fold(
      usual,
      (all, week) =>
          all.withWeek(week.copyWith(away: week.away.intersection(allowed))),
    );
  }

  Future<UsualWeeksSave> _typed(
    String name,
    Future<UsualWeeksSave> Function() op,
  ) async {
    final result = await executeServiceOperation<UsualWeeksSave>(() async {
      try {
        return await op();
      } on UsualWeeksException catch (e) {
        return switch (e.reason) {
          UsualWeeksFailure.refused => UsualWeeksSave.refused,
          UsualWeeksFailure.unknown => UsualWeeksSave.failed,
        };
      }
    }, operationName: name);
    return result ?? UsualWeeksSave.failed;
  }
}
