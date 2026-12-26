import 'dart:async';

import 'package:butlery/core/l10n/app_locale.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/social/content_report.dart';
import 'package:butlery/models/social/content_type.dart';
import 'package:butlery/models/social/moderation_motivation.dart';
import 'package:butlery/models/social/report_reason.dart';
import 'package:butlery/models/social/report_evidence.dart';
import 'package:butlery/services/moderation/moderation_appeals_service.dart';
import 'package:butlery/services/moderation/report_service.dart';
import 'package:butlery/viewmodels/admin/freeze_result.dart';
import 'package:butlery/viewmodels/base_viewmodel.dart';

/// What the review card knows about a report's saved text copy.
sealed class ReportEvidenceState {
  const ReportEvidenceState();
}

/// Lookup pending or failed (a failure is retried on the next emission).
class ReportEvidenceLoading extends ReportEvidenceState {
  const ReportEvidenceLoading();
}

/// No document.
class ReportEvidenceNone extends ReportEvidenceState {
  const ReportEvidenceNone();
}

class ReportEvidenceLoaded extends ReportEvidenceState {
  final ReportEvidence evidence;
  const ReportEvidenceLoaded(this.evidence);
}

/// ViewModel powering the admin-only moderator review screen.
///
/// Keeps the Firestore listener lifecycle tied to view lifetime: subscribes
/// in [startListening] and cancels in [dispose]. The underlying stream is
/// filtered to open reports (status != 'closed').
class ModeratorReviewViewModel extends BaseViewModel {
  final ReportService _reportService;
  final ModerationAppealsService? _appealsService;

  StreamSubscription<List<ContentReport>>? _reportsSub;
  List<ContentReport> _reports = const [];
  bool _hasStarted = false;

  /// Resolved minor-status per content-owner uid (BUT-1609). Populated
  /// lazily as reports stream in; missing entries render as non-minor
  /// until the lookup completes (fail-closed, no flicker to "minor").
  final Map<String, bool> _minorOwners = {};
  final Set<String> _minorLookupsInFlight = {};

  /// Resolved per report id.
  final Map<String, ReportEvidenceState> _evidence = {};
  final Set<String> _evidenceLookupsInFlight = {};

  ModeratorReviewViewModel({
    ReportService? reportService,
    ModerationAppealsService? appealsService,
  }) : _reportService = reportService ?? ServiceLocator.get<ReportService>(),
       _appealsService = appealsService;

  List<ContentReport> get reports => _reports;

  void startListening() {
    if (_hasStarted) return;
    _hasStarted = true;
    setLoading(true);
    _reportsSub = _reportService.watchOpenReports().listen(
      (list) {
        if (isDisposed) return;
        _reports = list;
        setLoading(false);
        notifyListeners();
        _resolveMinorOwners(list);
        _resolveEvidence(list);
      },
      onError: (Object err) {
        if (isDisposed) return;
        // The error state names what failed; the raw exception belongs to
        // the log (content-style-guide.md:89-94, P5-U01). Release the
        // subscription; [_hasStarted] stays set so a rebuild of the view
        // (which calls [startListening]) does not re-subscribe behind the
        // error. Only [retry] opens a fresh one.
        AppLogger.error('Moderator review stream failed', err);
        _reportsSub?.cancel();
        _reportsSub = null;
        setError(AppLocale.current.moderatorReportsLoadFailed);
      },
    );
  }

  /// The error state's Försök igen: drop any open subscription and listen
  /// again from scratch.
  void retry() {
    _reportsSub?.cancel();
    _reportsSub = null;
    _hasStarted = false;
    clearError();
    startListening();
  }

  /// Whether the reported content's owner account belongs to a minor.
  /// `false` while the lookup is pending or when the report has no owner.
  bool isMinorOwner(ContentReport report) =>
      _minorOwners[report.contentOwnerId] ?? false;

  // Each round has its own entry.
  static String _evidenceKey(ContentReport r) => '${r.id}#${r.reviewRound}';

  ReportEvidenceState evidenceFor(ContentReport report) =>
      _evidence[_evidenceKey(report)] ?? const ReportEvidenceLoading();

  /// Keeps the copy past the case, then re-reads it so the card shows the
  /// hold. A refusal is re-read too: it usually means the copy changed.
  Future<FreezeResult> freezeEvidence(
    ContentReport report,
    FreezeReason reason,
  ) async {
    if (isDisposed) return const FreezeFailed();
    final result = await runFreeze(
      _appealsService ?? ServiceLocator.get<ModerationAppealsService>(),
      report.id,
      action: FreezeAction.freeze,
      reason: reason,
    );
    if (result is! FreezeFailed) await _refreshEvidence(report);
    return result;
  }

  Future<void> _refreshEvidence(ContentReport report) async {
    _reportService.forgetReportEvidence(report.id, round: report.reviewRound);
    final result = await _reportService.getReportEvidence(
      report.id,
      round: report.reviewRound,
    );
    if (isDisposed || result == null) return;
    final evidence = result.evidence;
    _evidence[_evidenceKey(report)] = evidence == null
        ? const ReportEvidenceNone()
        : ReportEvidenceLoaded(evidence);
    notifyListeners();
  }

  Future<void> _resolveEvidence(List<ContentReport> reports) async {
    final pending = {
      for (final r in reports)
        if (r.id.isNotEmpty &&
            // No document yet is asked again: the server writes the copy
            // seconds after the report appears on this stream.
            _evidence[_evidenceKey(r)] is! ReportEvidenceLoaded &&
            !_evidenceLookupsInFlight.contains(_evidenceKey(r)))
          _evidenceKey(r): r,
    };
    if (pending.isEmpty) return;
    _evidenceLookupsInFlight.addAll(pending.keys);

    final resolved = await Future.wait(
      pending.entries.map(
        (e) async => (
          e.key,
          await _reportService.getReportEvidence(
            e.value.id,
            round: e.value.reviewRound,
          ),
        ),
      ),
    );
    if (isDisposed) return;

    var any = false;
    for (final (id, result) in resolved) {
      _evidenceLookupsInFlight.remove(id);
      // A failed lookup is left unresolved so the next emission retries it.
      if (result == null) continue;
      final evidence = result.evidence;
      final next = evidence == null
          ? const ReportEvidenceNone()
          : ReportEvidenceLoaded(evidence);
      if (_evidence[id].runtimeType == next.runtimeType) continue;
      _evidence[id] = next;
      any = true;
    }
    if (any) notifyListeners();
  }

  Future<void> _resolveMinorOwners(List<ContentReport> reports) async {
    final pending = reports
        .map((r) => r.contentOwnerId)
        .whereType<String>()
        .where(
          (id) =>
              id.isNotEmpty &&
              !_minorOwners.containsKey(id) &&
              !_minorLookupsInFlight.contains(id),
        )
        .toSet();
    if (pending.isEmpty) return;
    _minorLookupsInFlight.addAll(pending);

    // Resolve the owners CONCURRENTLY (the in-flight set is already populated,
    // so this is safe) — a busy queue's badges shouldn't wait on a sum of
    // sequential Firestore round-trips, just the slowest one.
    final resolved = await Future.wait(
      pending.map((id) async => (id, await _reportService.isMinorAccount(id))),
    );
    if (isDisposed) return;

    var anyMinor = false;
    for (final (id, isMinor) in resolved) {
      _minorLookupsInFlight.remove(id);
      // A failed lookup (null) is left UNRESOLVED — not memoized as false — so
      // a later report emission retries it. Locking in a fail-closed false on a
      // transient blip would hide a real minor for the rest of the session.
      if (isMinor == null) continue;
      _minorOwners[id] = isMinor;
      anyMinor = anyMinor || isMinor;
    }
    // Only a `true` resolution changes what the cards render: (a) the list
    // emission already notified with the fail-closed default, so a false
    // changes nothing rendered, and (b) minority is immutable per owner
    // (server-set once at signup), so a value never flips true→false — no
    // rebuild is ever missed.
    if (anyMinor) notifyListeners();
  }

  /// Moves [report] one step on. Returns false when the write was refused;
  /// the view then shows the failure as a snackbar (content-style-guide.md
  /// :87-97), and the list and its load-error state are left alone, so a
  /// refused action never replaces the queue.
  Future<bool> advance(ContentReport report) => _act(
    'Moderator advance failed',
    () => _reportService.advanceReportStatus(report),
  );

  Future<bool> close(
    ContentReport report, {
    ModerationMotivation? motivation,
  }) => _act(
    'Moderator close failed',
    () => _reportService.closeReport(report, motivation: motivation),
  );

  /// Closes a reopened report with its decision unchanged.
  Future<bool> keepDecision(ContentReport report) => close(report);

  /// Closes a reopened report as "Ingen åtgärd"; both people are told.
  Future<bool> changeToNoAction(ContentReport report) => _act(
    'Moderator change to no action failed',
    () => _reportService.closeWithNoAction(report),
  );

  /// The decision put up for review still stands, so the card offers keeping
  /// or dropping it rather than the usual takedown and close.
  bool standsAsReopened(ContentReport report) =>
      report.moderatorAction != null &&
      report.moderatorAction == report.reopenedDecision;

  /// No client may delete a suggestion, and a closed link leaves the recipe
  /// with its owner.
  bool canTakeDown(ContentReport report) =>
      report.contentType != ContentType.recipeSuggestion &&
      report.contentType != ContentType.recipeLink;

  /// What the close will record: the takedown already made, else no action.
  ModeratorDecision decisionFor(ContentReport report) =>
      report.moderatorAction ?? ModeratorDecision.noAction;

  /// The server forces the key on a misattribution report, so the moderator
  /// has nothing to choose.
  bool needsMotivation(ContentReport report) =>
      report.reason != ReportReason.misattribution.wireName;

  /// Dispatches the moderator's takedown action for [report]:
  /// - profile → suspend (hide flag, reversible)
  /// - everything else → hard delete
  ///
  /// The dashboard binds a single button to this method; the verb in the
  /// confirmation dialog should reflect [isReversibleAction].
  Future<bool> takeDown(ContentReport report) => _act(
    'Moderator takedown failed',
    () => report.contentType == ContentType.profile
        ? _reportService.suspendReportedProfile(report)
        : _reportService.deleteReportedContent(report),
  );

  /// Runs one moderator action. The service reports a refusal as `false`
  /// (its safeExecute swallows the exception), so that result is the
  /// failure; a thrown error counts too. The exception goes to the log only;
  /// what the user reads is the view's failure snackbar.
  Future<bool> _act(String logLabel, Future<bool> Function() action) async {
    if (isDisposed) return false;
    try {
      final ok = await action();
      if (!ok) AppLogger.error(logLabel, 'refused');
      return ok;
    } catch (e) {
      AppLogger.error(logLabel, e);
      return false;
    }
  }

  /// Whether the takedown action for [report] is reversible (true for
  /// profile suspend; false for hard-delete content types).
  bool isReversibleAction(ContentReport report) =>
      report.contentType == ContentType.profile;

  @override
  void dispose() {
    _reportsSub?.cancel();
    _reportsSub = null;
    super.dispose();
  }
}
