import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/reduced_motion.dart';
import 'package:butlery/theme/app_motion.dart';
import 'package:butlery/models/admin/metrics/metric_key.dart';
import 'package:butlery/models/admin/overview_status.dart';
import 'package:butlery/services/auth_service.dart';
import 'package:butlery/views/admin/feedback_inbox_view.dart';
import 'package:butlery/views/admin/ingredient_review_view.dart';
import 'package:butlery/views/admin/acquisition_view.dart';
import 'package:butlery/views/admin/metric_tab_view.dart';
import 'package:butlery/views/admin/nutrition_review_view.dart';
import 'package:butlery/views/admin/ops_log_view.dart';
import 'package:butlery/views/admin/overview_view.dart';
import 'package:butlery/views/admin/parsing_details_view.dart';
import 'package:butlery/views/admin/pool_review_view.dart';
import 'package:butlery/views/admin/proposals_view.dart';
import 'package:butlery/views/admin/signup_allowlist_view.dart';
import 'package:butlery/views/admin/tag_rules_view.dart';
import 'package:butlery/views/admin/widgets/admin_top_bar.dart';
import 'package:butlery/views/admin/widgets/anomaly_banner.dart';
import 'package:butlery/views/admin/admin_url_state_stub.dart'
    if (dart.library.js_interop) 'package:butlery/views/admin/admin_url_state_web.dart';

/// Top-level admin shell: one dark bar with the admin tools as tabs, and the
/// chosen tool under it. Reached only after the admin gate in `admin_main.dart`.
class AdminShell extends StatefulWidget {
  const AdminShell({super.key});

  @override
  State<AdminShell> createState() => _AdminShellState();
}

class _AdminShellState extends State<AdminShell>
    with SingleTickerProviderStateMixin {
  late final TabController _controller;
  late int _index = _initialIndex();
  String? _reviewPoolKey;

  @override
  void initState() {
    super.initState();
    _controller = TabController(
      length: _pages.length,
      vsync: this,
      initialIndex: _index,
    )..addListener(_onTab);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// Initial tab from the URL (`?tab=<index>`), clamped to a valid tab.
  int _initialIndex() {
    final raw = Uri.base.queryParameters['tab'];
    final parsed = raw == null ? null : int.tryParse(raw);
    if (parsed == null) return 0;
    return parsed.clamp(0, _pages.length - 1);
  }

  void _onTab() {
    if (_controller.indexIsChanging || _controller.index == _index) return;
    setState(() => _index = _controller.index);
    writeTabParam(_index);
  }

  void _openTarget(OverviewTarget target) => _controller.animateTo(
    switch (target) {
      OverviewTarget.feedback => 1,
      OverviewTarget.proposals => 2,
      OverviewTarget.import => 3,
      OverviewTarget.parsing => 4,
      OverviewTarget.ops => 5,
      OverviewTarget.engagement => 6,
      OverviewTarget.recipes => 7,
      OverviewTarget.ingredients => 8,
      OverviewTarget.tagRules => 10,
      OverviewTarget.guestList => 11,
    },
    duration: AppMotion.standard.respectingMotion(context),
    curve: AppMotion.curve,
  );

  static const int _poolTab = 13;

  void _reviewPool(String poolKey) {
    setState(() => _reviewPoolKey = poolKey);
    _controller.animateTo(
      _poolTab,
      duration: AppMotion.standard.respectingMotion(context),
      curve: AppMotion.curve,
    );
  }

  // Not const: the registry-driven tabs (MetricTabView) carry a closure for
  // their localized title, so the list is built per render. Migrating tabs are
  // swapped to MetricTabView one at a time (Phase 1).
  List<Widget> get _pages => [
    OverviewView(onOpenTarget: _openTarget),
    const FeedbackInboxView(),
    const ProposalsView(),
    MetricTabView(
      title: (l) => l.adminImportTitle,
      keys: const [
        MetricKey.importDomains,
        MetricKey.importSuccess,
        MetricKey.importFailure,
        MetricKey.importSuccessRate,
        MetricKey.importDomainTable,
      ],
    ),
    const ParsingDetailsView(),
    const OpsLogView(),
    MetricTabView(
      title: (l) => l.adminEngagementTitle,
      keys: const [
        MetricKey.engagementUsers,
        MetricKey.engagementActiveToday,
        MetricKey.engagementActive7d,
        MetricKey.engagementActive28d,
        MetricKey.engagementDailyTable,
      ],
    ),
    MetricTabView(
      title: (l) => l.adminRecipesTitle,
      keys: const [MetricKey.recipeTotal, MetricKey.recipeByMethod],
    ),
    const IngredientReviewView(),
    const NutritionReviewView(),
    const TagRulesView(),
    const SignupAllowlistView(),
    const AcquisitionView(),
    PoolReviewView(
      key: ValueKey(_reviewPoolKey),
      initialPoolKey: _reviewPoolKey,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final auth = ServiceLocator.get<AuthService>();
    return Scaffold(
      body: Column(
        children: [
          AdminTopBar(
            controller: _controller,
            labels: [
              l10n.adminNavOverview,
              l10n.adminNavFeedback,
              l10n.adminNavProposals,
              l10n.adminNavImport,
              l10n.adminNavParsing,
              l10n.adminNavOps,
              l10n.adminNavEngagement,
              l10n.adminNavRecipes,
              l10n.adminNavIngredients,
              l10n.adminNavNutrition,
              l10n.adminNavTagRules,
              l10n.adminNavGuestList,
              l10n.adminNavAcquisition,
              l10n.adminNavPools,
            ],
            email: auth.currentUserEmail,
            onSignOut: auth.signOut,
          ),
          AnomalyBanner(onReviewPool: _reviewPool),
          Expanded(child: _pages[_index]),
        ],
      ),
    );
  }
}
