import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_functions/cloud_functions.dart';

import 'package:butlery/core/base/base_service.dart';
import 'package:butlery/models/social/closed_report.dart';
import 'package:butlery/models/social/moderation_outcome.dart';
import 'package:butlery/models/social/report_reason.dart';
import 'package:butlery/models/social/report_evidence.dart';

/// Why an appeal was refused, mapped from the callable's error codes.
enum AppealFailure {
  windowClosed,
  alreadyAppealed,
  notAllowed,
  notFound,
  invalidText,
  other,
}

class AppealException implements Exception {
  const AppealException(this.failure);
  final AppealFailure failure;

  @override
  String toString() => 'AppealException($failure)';
}

/// Why `answerAppeal` was refused.
enum AnswerFailure { alreadyAnswered, gone, other }

class AnswerAppealException implements Exception {
  const AnswerAppealException(this.failure);
  final AnswerFailure failure;

  @override
  String toString() => 'AnswerAppealException($failure)';
}

/// `reopenReport` was refused; [block] is null for any other failure.
class ReopenReportException implements Exception {
  const ReopenReportException(this.block);
  final ReopenBlock? block;

  @override
  String toString() => 'ReopenReportException($block)';
}

/// `freezeReportEvidence` was refused; [block] is null for any other failure.
class FreezeEvidenceException implements Exception {
  const FreezeEvidenceException(this.block);
  final FreezeBlock? block;

  @override
  String toString() => 'FreezeEvidenceException($block)';
}

/// Why `closeReportedRecipeLink` was refused.
enum RecipeLinkFailure { invalidLink, notFound, other }

class RecipeLinkException implements Exception {
  const RecipeLinkException(this.failure);
  final RecipeLinkFailure failure;

  @override
  String toString() => 'RecipeLinkException($failure)';
}

/// The recipe behind a link: [open] is whether its owner has the link on,
/// [closed] whether a moderator has stopped it, now or earlier.
class ReportedRecipeLink {
  const ReportedRecipeLink({
    required this.title,
    required this.open,
    required this.closed,
  });

  final String title;
  final bool open;
  final bool closed;
}

/// What the server did: [until] is the hold's new end for freeze and extend;
/// [deleted] is true when a release removed the copy because its case is
/// already closed.
class FreezeOutcome {
  const FreezeOutcome({this.until, this.deleted = false});
  final DateTime? until;
  final bool deleted;
}

/// The images the automatic check quarantined for one owner appeal, decoded;
/// [omitted] counts the ones the server could not send.
class QuarantinedImages {
  const QuarantinedImages({required this.images, required this.omitted});

  final List<Uint8List> images;
  final int omitted;

  static QuarantinedImages fromMap(Map<dynamic, dynamic> data) {
    final rows = data['images'];
    final images = <Uint8List>[];
    if (rows is List) {
      for (final row in rows) {
        final b64 = row is Map ? row['base64'] : null;
        if (b64 is! String || b64.isEmpty) continue;
        try {
          images.add(base64Decode(b64));
        } on FormatException {
          // A corrupt entry is dropped; the rest still show.
        }
      }
    }
    final omitted = data['omitted'];
    return QuarantinedImages(
      images: images,
      omitted: omitted is int && omitted > 0 ? omitted : 0,
    );
  }
}

/// The appeal callables: `submitAppeal` for the two parties, and the
/// admin-only `listOpenAppeals` / `answerAppeal` / `getQuarantinedImages`, `listClosedReports` and
/// `reopenReport` and `freezeReportEvidence` and `closeReportedRecipeLink`.
class ModerationAppealsService extends BaseService {
  ModerationAppealsService({required FirebaseFunctions functions})
    : _functions = functions;

  final FirebaseFunctions _functions;

  static const int minTextLength = 10;
  static const int maxTextLength = 1000;

  @override
  String get serviceName => 'ModerationAppealsService';

  HttpsCallable _callable(String name) => _functions.httpsCallable(
    name,
    options: HttpsCallableOptions(timeout: const Duration(seconds: 15)),
  );

  /// Throws [AppealException] on a refusal.
  Future<void> submitAppeal({
    required String reportId,
    required AppealRole role,
    required String text,
  }) async {
    try {
      await _callable('submitAppeal').call<Map<dynamic, dynamic>>({
        'reportId': reportId,
        'role': role.wireName,
        'text': text.trim(),
      });
    } on FirebaseFunctionsException catch (e) {
      throw AppealException(failureFor(e));
    }
  }

  static AppealFailure failureFor(FirebaseFunctionsException e) =>
      switch (e.code) {
        'permission-denied' => AppealFailure.notAllowed,
        'not-found' => AppealFailure.notFound,
        'already-exists' => AppealFailure.alreadyAppealed,
        'invalid-argument' => AppealFailure.invalidText,
        'failed-precondition' =>
          e.message == 'appeal_window_closed'
              ? AppealFailure.windowClosed
              : AppealFailure.other,
        _ => AppealFailure.other,
      };

  Future<List<OpenAppeal>> listOpenAppeals() async {
    final result = await _callable(
      'listOpenAppeals',
    ).call<Map<dynamic, dynamic>>();
    final rows = result.data['appeals'];
    if (rows is! List) return const [];
    return [
      for (final row in rows) ?OpenAppeal.fromMap(row),
    ];
  }

  /// [appealId] must be an owner appeal (ending in `_owner`). Fetches every
  /// page: the server lets the appeal be granted only once all of the case's
  /// images have been sent.
  Future<QuarantinedImages> getQuarantinedImages(String appealId) async {
    final images = <Uint8List>[];
    var omitted = 0;
    int? offset = 0;
    for (var page = 0; offset != null && page < _maxImagePages; page++) {
      final result = await _callable(
        'getQuarantinedImages',
      ).call<Map<dynamic, dynamic>>({'appealId': appealId, 'offset': offset});
      final parsed = QuarantinedImages.fromMap(result.data);
      images.addAll(parsed.images);
      omitted += parsed.omitted;
      final next = result.data['nextOffset'];
      offset = next is int && next > offset ? next : null;
    }
    return QuarantinedImages(images: images, omitted: omitted);
  }

  static const _maxImagePages = 20;

  /// Throws [AnswerAppealException] on a refusal.
  Future<void> answerAppeal({
    required String appealId,
    required AppealStatus outcome,
  }) async {
    assert(outcome != AppealStatus.open);
    try {
      await _callable('answerAppeal').call<Map<dynamic, dynamic>>({
        'appealId': appealId,
        'outcome': outcome.wireName,
      });
    } on FirebaseFunctionsException catch (e) {
      throw AnswerAppealException(answerFailureFor(e));
    }
  }

  static AnswerFailure answerFailureFor(FirebaseFunctionsException e) =>
      switch (e.code) {
        'not-found' => AnswerFailure.gone,
        'failed-precondition' =>
          e.message == 'appeal_not_open'
              ? AnswerFailure.alreadyAnswered
              : AnswerFailure.other,
        _ => AnswerFailure.other,
      };

  /// One page of decided reports, newest decision first. Pass the previous
  /// page's [ClosedReportsPage.nextCursor] to read the next one.
  Future<ClosedReportsPage> listClosedReports({String? cursor}) async {
    final result = await _callable(
      'listClosedReports',
    ).call<Map<dynamic, dynamic>>({'cursor': ?cursor});
    final rows = result.data['reports'];
    final next = result.data['nextCursor'];
    return ClosedReportsPage(
      reports: rows is List
          ? [for (final row in rows) ?ClosedReport.fromMap(row)]
          : const [],
      nextCursor: next is String && next.isNotEmpty ? next : null,
    );
  }

  /// Throws [ReopenReportException] on a refusal.
  Future<void> reopenReport(String reportId) async {
    try {
      await _callable(
        'reopenReport',
      ).call<Map<dynamic, dynamic>>({'reportId': reportId});
    } on FirebaseFunctionsException catch (e) {
      throw ReopenReportException(reopenBlockFor(e));
    }
  }

  static ReopenBlock? reopenBlockFor(FirebaseFunctionsException e) =>
      e.code == 'failed-precondition' ? ReopenBlock.fromWire(e.message) : null;

  /// Closes the open link [link] for [reason]; without a reason it only looks
  /// the link up. Throws [RecipeLinkException] on a refusal.
  Future<ReportedRecipeLink> closeReportedRecipeLink(
    String link, {
    ReportReason? reason,
  }) async {
    final Map<dynamic, dynamic> data;
    try {
      final result = await _callable(
        'closeReportedRecipeLink',
      ).call<Map<dynamic, dynamic>>({'link': link, 'reason': reason?.wireName});
      data = result.data;
    } on FirebaseFunctionsException catch (e) {
      throw RecipeLinkException(recipeLinkFailureFor(e));
    }
    final title = data['title'];
    final open = data['open'];
    final closed = data['closed'];
    if (title is! String || open is! bool || closed is! bool) {
      throw const RecipeLinkException(RecipeLinkFailure.other);
    }
    return ReportedRecipeLink(title: title, open: open, closed: closed);
  }

  static RecipeLinkFailure recipeLinkFailureFor(FirebaseFunctionsException e) =>
      switch (e.message) {
        'invalid_link' => RecipeLinkFailure.invalidLink,
        'no_link' => RecipeLinkFailure.notFound,
        _ => RecipeLinkFailure.other,
      };

  /// [reason] is required by the server for freeze and extend. Throws
  /// [FreezeEvidenceException] on a refusal.
  Future<FreezeOutcome> freezeEvidence(
    String reportId, {
    required FreezeAction action,
    FreezeReason? reason,
  }) async {
    try {
      final result = await _callable('freezeReportEvidence')
          .call<Map<dynamic, dynamic>>({
            'reportId': reportId,
            'action': action.wireName,
            if (reason != null) 'reason': reason.wireName,
          });
      final until = result.data['until'];
      final deleted = result.data['deleted'];
      return FreezeOutcome(
        until: until is String ? DateTime.tryParse(until) : null,
        deleted: deleted is bool && deleted,
      );
    } on FirebaseFunctionsException catch (e) {
      throw FreezeEvidenceException(freezeBlockFor(e));
    }
  }

  static FreezeBlock? freezeBlockFor(FirebaseFunctionsException e) =>
      e.code == 'failed-precondition' ? FreezeBlock.fromWire(e.message) : null;
}
