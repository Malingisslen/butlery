import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import 'package:butlery/models/menu/weekly_menu_launch.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/views/veckomeny_view/veckomeny_wish_flow.dart';

/// Opening the week menu on a given week, with the wishes sheet up, as the
/// planning reminder asks for.
mixin VeckomenyLaunchFlow<T extends StatefulWidget>
    on State<T>, VeckomenyWishFlow<T> {
  WeeklyMenuLaunch? get launch;

  void startLaunch() {
    final target = launch;
    if (target == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_open(target));
    });
  }

  Future<void> _open(WeeklyMenuLaunch target) async {
    final planVm = context.read<WeeklyMenuPlanViewModel>();
    // The calendar asks for the current week when it mounts, and the last
    // week asked for wins. Waiting for that read (the two share it) is what
    // stops the calendar putting the screen back on this week.
    await planVm.loadWeek(clock.now());
    if (!mounted) return;
    await planVm.loadWeek(target.weekStart);
    if (!mounted || !target.openWishes) return;
    await openWishesSheet();
  }
}
