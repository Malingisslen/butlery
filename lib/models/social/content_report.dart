import 'package:clock/clock.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/core/utils/serialization_utils.dart';
import 'package:butlery/models/social/content_type.dart';

/// Moderation lifecycle state for a report. Forward-only transitions enforced
/// by Firestore rules: newReport -> inReview -> actioned -> closed.
///
/// `newReport` rather than `new` because `new` is a Dart reserved word.
enum ReportStatus {
  newReport('new'),
  inReview('in_review'),
  actioned('actioned'),
  closed('closed');

  final String wireName;
  const ReportStatus(this.wireName);

  static ReportStatus fromWire(String? value) {
    switch (value) {
      case 'in_review':
        return ReportStatus.inReview;
      case 'actioned':
        return ReportStatus.actioned;
      case 'closed':
        return ReportStatus.closed;
      case 'new':
      default:
        return ReportStatus.newReport;
    }
  }

  /// Ordered rank for forward-only state machine checks on the client. The
  /// rules layer enforces the same order authoritatively.
  int get rank => switch (this) {
    ReportStatus.newReport => 0,
    ReportStatus.inReview => 1,
    ReportStatus.actioned => 2,
    ReportStatus.closed => 3,
  };
}

/// What the moderator decided on a report. [contentRemoved] and
/// [profileHidden] are stamped on the open report by the takedown; [linkClosed]
/// is written only by the server; [noAction] only ever comes from the server's
/// closed-case outcome.
enum ModeratorDecision {
  contentRemoved('content_removed'),
  profileHidden('profile_hidden'),
  linkClosed('link_closed'),
  noAction('no_action');

  final String wireName;
  const ModeratorDecision(this.wireName);

  static ModeratorDecision? fromWire(String? value) {
    for (final decision in values) {
      if (decision.wireName == value) return decision;
    }
    return null;
  }
}

/// Version stamp matching `assets/legal/community_guidelines_{sv,en}.md`.
/// Bump on every guideline edit so historical reports cite the version that
/// was in force when the user submitted.
const String kCurrentGuidelineVersion = '2026-10-10';

/// Represents a user-submitted content report for moderation.
class ContentReport {
  final String id;
  final String reporterId;
  final ContentType contentType;
  final String contentId;
  final String? contentOwnerId;
  final String reason;
  final String? description;
  final ReportStatus status;
  final DateTime createdAt;
  final String? guidelineVersion;
  final String? dishId;

  /// Read-only: stamped by the moderator takedown while the case is open and
  /// removed by the server at close. Never written by the client.
  final ModeratorDecision? moderatorAction;

  /// How many times the case has been reopened; 0 for one never reopened.
  /// Written only by the `reopenReport` function.
  final int reviewRound;
  final DateTime? reopenedAt;

  /// The decision a reopen put up for review, written by `reopenReport`.
  /// Unlike [moderatorAction] a takedown in the new round does not change it.
  final ModeratorDecision? reopenedDecision;

  const ContentReport({
    required this.id,
    required this.reporterId,
    required this.contentType,
    required this.contentId,
    this.contentOwnerId,
    required this.reason,
    this.description,
    this.status = ReportStatus.newReport,
    required this.createdAt,
    this.guidelineVersion,
    this.moderatorAction,
    this.dishId,
    this.reviewRound = 0,
    this.reopenedAt,
    this.reopenedDecision,
  });

  bool get isReopened => reviewRound > 0;

  /// The reporter deleted their account while the case was open: the server
  /// nulls `reporterId` and keeps the report (Malin, 2026-09-18), which
  /// [fromFirestore] reads as an empty id.
  bool get reporterErased => reporterId.isEmpty;

  /// Best-effort parse. Returns null when the persisted contentType is
  /// unknown — e.g. a legacy report submitted under a since-retired type.
  /// Callers iterating reports must `.whereType<ContentReport>()` to filter
  /// these out. Follows Dart/Flutter convention where the unprefixed
  /// `fromX` is the safe/total variant; use [fromFirestoreOrThrow] when
  /// the caller controls the input and a malformed doc indicates a bug.
  static ContentReport? fromFirestore(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>;
    final wire = SerializationUtils.safeNullableString(data, 'contentType');
    final type = ContentType.fromWire(wire);
    if (type == null) {
      AppLogger.warning(
        '[ContentReport] Skipping report ${doc.id} with unknown contentType: $wire',
      );
      return null;
    }
    return ContentReport(
      id: doc.id,
      reporterId: SerializationUtils.safeString(data, 'reporterId'),
      contentType: type,
      contentId: SerializationUtils.safeString(data, 'contentId'),
      contentOwnerId: SerializationUtils.safeNullableString(
        data,
        'contentOwnerId',
      ),
      reason: SerializationUtils.safeString(data, 'reason'),
      description: SerializationUtils.safeNullableString(data, 'description'),
      status: ReportStatus.fromWire(
        SerializationUtils.safeNullableString(data, 'status'),
      ),
      createdAt:
          SerializationUtils.safeDateTime(data, 'createdAt') ?? clock.now(),
      guidelineVersion: SerializationUtils.safeNullableString(
        data,
        'guidelineVersion',
      ),
      moderatorAction: _parseModeratorAction(
        SerializationUtils.safeNullableString(data, 'moderatorAction'),
      ),
      dishId: SerializationUtils.safeNullableString(data, 'dishId'),
      reviewRound: SerializationUtils.safeInt(data, 'reviewRound'),
      reopenedAt: SerializationUtils.safeDateTime(data, 'reopenedAt'),
      reopenedDecision: ModeratorDecision.fromWire(
        SerializationUtils.safeNullableString(data, 'reopenedDecision'),
      ),
    );
  }

  static ModeratorDecision? _parseModeratorAction(String? wire) {
    final decision = ModeratorDecision.fromWire(wire);
    return decision == ModeratorDecision.noAction ? null : decision;
  }

  /// Strict parse — throws `FormatException` on unknown contentType. Use
  /// from contracts that require non-null (e.g. `BaseFirebaseRepository`).
  static ContentReport fromFirestoreOrThrow(DocumentSnapshot doc) {
    final report = fromFirestore(doc);
    if (report == null) {
      throw FormatException(
        'ContentReport ${doc.id} has unknown or missing contentType',
      );
    }
    return report;
  }

  Map<String, dynamic> toFirestore() {
    return {
      'reporterId': reporterId,
      'contentType': contentType.wireName,
      'contentId': contentId,
      'contentOwnerId': contentOwnerId,
      'reason': reason,
      'description': description,
      'status': status.wireName,
      'createdAt': Timestamp.fromDate(createdAt),
      if (guidelineVersion != null) 'guidelineVersion': guidelineVersion,
      if (dishId != null) 'dishId': dishId,
    };
  }

  ContentReport copyWith({
    ReportStatus? status,
  }) {
    return ContentReport(
      id: id,
      reporterId: reporterId,
      contentType: contentType,
      contentId: contentId,
      contentOwnerId: contentOwnerId,
      reason: reason,
      description: description,
      status: status ?? this.status,
      createdAt: createdAt,
      guidelineVersion: guidelineVersion,
      moderatorAction: moderatorAction,
      dishId: dishId,
      reviewRound: reviewRound,
      reopenedAt: reopenedAt,
      reopenedDecision: reopenedDecision,
    );
  }
}
