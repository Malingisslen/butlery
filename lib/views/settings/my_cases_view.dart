// lib/views/settings/my_cases_view.dart
//
// "Mina ärenden" under Hjälp & om (Mer del 5b): what the user reported and
// the decisions about their own content, as two text tabs on one page. A row
// opens the decision, where a closed case can be appealed. Required by
// Google Play UGC appeal policy.
library;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/models/social/content_report.dart';
import 'package:butlery/models/social/decision_detail_args.dart';
import 'package:butlery/models/social/moderation_outcome.dart';
import 'package:butlery/viewmodels/settings/my_content_decisions_viewmodel.dart';
import 'package:butlery/viewmodels/settings/my_reports_viewmodel.dart';
import 'package:butlery/views/settings/my_cases_decisions_tab.dart';
import 'package:butlery/widgets/common/badges/unified_badge.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/layout/butlery_page.dart';
import 'package:butlery/widgets/common/navigation/underline_tabs.dart';
import 'package:butlery/widgets/social/decision_labels.dart';
import 'package:butlery/widgets/social/decision_list_body.dart';
import 'package:butlery/widgets/social/decision_row.dart';
import 'package:butlery/widgets/social/report_outcome_labels.dart';
import 'package:butlery/widgets/social/report_reason_labels.dart';
import 'package:butlery/widgets/social/revised_pill.dart';

/// The tab "Mina ärenden" opens on.
enum MyCasesTab { reports, decisions }

class MyCasesView extends StatefulWidget {
  const MyCasesView({this.initialTab = MyCasesTab.reports, super.key});

  final MyCasesTab initialTab;

  @override
  State<MyCasesView> createState() => _MyCasesViewState();
}

class _MyCasesViewState extends State<MyCasesView> {
  late final MyReportsViewModel _reports;
  late final MyContentDecisionsViewModel _decisions;
  late MyCasesTab _tab;

  /// A tab's list is read the first time the tab is shown, so a visit that
  /// never opens Beslut costs no read for it.
  final _loaded = <MyCasesTab>{};

  @override
  void initState() {
    super.initState();
    _reports = ServiceLocator.get<MyReportsViewModel>();
    _decisions = ServiceLocator.get<MyContentDecisionsViewModel>();
    _tab = widget.initialTab;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _loadOnce(_tab);
    });
  }

  @override
  void dispose() {
    _reports.dispose();
    _decisions.dispose();
    super.dispose();
  }

  void _loadOnce(MyCasesTab tab) {
    if (!_loaded.add(tab)) return;
    switch (tab) {
      case MyCasesTab.reports:
        _reports.load();
      case MyCasesTab.decisions:
        _decisions.load();
    }
  }

  void _show(MyCasesTab tab) {
    setState(() => _tab = tab);
    _loadOnce(tab);
  }

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<MyReportsViewModel>.value(value: _reports),
        ChangeNotifierProvider<MyContentDecisionsViewModel>.value(
          value: _decisions,
        ),
      ],
      child: _MyCasesContent(tab: _tab, onTab: _show),
    );
  }
}

class _MyCasesContent extends StatelessWidget {
  const _MyCasesContent({required this.tab, required this.onTab});

  final MyCasesTab tab;
  final ValueChanged<MyCasesTab> onTab;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return ButleryPage.undersida(
      title: l10n.myCasesTitle,
      // Reached from Hjälp & om only (help_area_view).
      backTo: l10n.settingsHelpTitle,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: ButleryPageBody.margin(context),
            child: UnderlineTabs<MyCasesTab>(
              values: MyCasesTab.values,
              labelOf: (tab) => switch (tab) {
                MyCasesTab.reports => l10n.myReportsTitle,
                MyCasesTab.decisions => l10n.myCasesTabDecisions,
              },
              selected: tab,
              onChanged: onTab,
            ),
          ),
          Expanded(
            child: switch (tab) {
              MyCasesTab.reports => const MyReportsTab(),
              MyCasesTab.decisions => const MyDecisionsTab(),
            },
          ),
        ],
      ),
    );
  }
}

/// The Mina rapporter tab: the user's submitted moderation reports and their
/// lifecycle status.
class MyReportsTab extends StatelessWidget {
  const MyReportsTab({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final vm = context.watch<MyReportsViewModel>();
    return DecisionListBody(
      intro: l10n.myReportsIntro,
      isLoading: vm.isLoading,
      hasLoaded: vm.hasLoaded,
      hasError: vm.hasError,
      loadingMessage: l10n.loadingMyReports,
      errorMessage: l10n.myReportsLoadFailed,
      retryLabel: l10n.myReportsRetry,
      emptyTitle: l10n.myReportsEmpty,
      onRefresh: vm.refresh,
      rows: [
        for (final report in vm.reports) _reportRow(context, vm, report),
      ],
    );
  }

  Widget _reportRow(
    BuildContext context,
    MyReportsViewModel vm,
    ContentReport report,
  ) {
    final l10n = context.l10n;
    final outcome = vm.outcomeFor(report);
    final date = formatDecisionDate(l10n, report.createdAt);
    final decision = vm.decisionFor(report);
    final closed = report.status == ReportStatus.closed;
    final open = outcome?.appeal?.status == AppealStatus.open;
    return DecisionRow(
      key: ValueKey('report-${report.id}'),
      contentType: report.contentType,
      title: reportReasonDisplay(l10n, report.reason),
      subtitle:
          '${decisionSubject(l10n, report.contentType, owner: false)} · $date',
      outcome: closed || decision != null
          ? [
              reportOutcomeText(l10n, report.status, decision),
              if (open) l10n.appealUnderReview,
            ].join(' ')
          : null,
      status: withRevisedPill(
        _badge(context, report, outcome),
        revised: outcome?.revised ?? false,
      ),
      onAppeal:
          outcome != null &&
              outcome.appeal == null &&
              outcome.canAppeal(DateTime.now())
          ? () async {
              final sent = await Navigator.pushNamed(
                context,
                Routes.appealForm,
                arguments: AppealFormArgs(
                  role: AppealRole.reporter,
                  outcome: outcome,
                ),
              );
              if (sent == true && context.mounted) await vm.refresh();
            }
          : null,
      onTap: () async {
        await Navigator.pushNamed(
          context,
          Routes.decisionDetail,
          arguments: DecisionDetailArgs(
            role: AppealRole.reporter,
            reportId: report.id,
            outcome: outcome,
            report: report,
          ),
        );
        if (context.mounted) await vm.refresh();
      },
    );
  }

  Widget _badge(
    BuildContext context,
    ContentReport report,
    ModerationOutcome? outcome,
  ) {
    final l10n = context.l10n;
    if (outcome?.appeal?.status == AppealStatus.open) {
      return UnifiedBadge.status(
        label: l10n.decisionStatusAppealed,
        icon: ButleryIcons.search,
        tone: BadgeTone.warning,
      );
    }
    return switch (report.status) {
      ReportStatus.newReport => UnifiedBadge.status(
        label: l10n.myReportsStatusPending,
        icon: ButleryIcons.inbox,
        tone: BadgeTone.neutral,
      ),
      ReportStatus.inReview => UnifiedBadge.status(
        label: l10n.myReportsStatusReviewed,
        icon: ButleryIcons.search,
        tone: BadgeTone.warning,
      ),
      ReportStatus.actioned => UnifiedBadge.status(
        label: l10n.myReportsStatusActioned,
        icon: ButleryIcons.circleCheck,
        tone: BadgeTone.success,
      ),
      ReportStatus.closed => UnifiedBadge.status(
        label: l10n.myReportsStatusClosed,
        icon: ButleryIcons.circleCheck,
        tone: BadgeTone.neutral,
      ),
    };
  }
}
