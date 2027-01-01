// lib/widgets/home/hem_leftover_reread.dart

import 'dart:async';

import 'package:flutter/widgets.dart';

import 'package:butlery/viewmodels/hem/hem_viewmodel.dart';
import 'package:butlery/widgets/common/layout/main_tab_shown.dart';

/// Has [hem] judge the evening's dish again whenever Hem is back on screen
/// (BUT-2540, BUT-2761): from another tab, from a page opened over it, or from
/// the background. Hem stays built meanwhile, and what the household avoids
/// or who eats may have changed.
class HemLeftoverReread extends StatefulWidget {
  const HemLeftoverReread({required this.hem, required this.child, super.key});

  final HemViewModel hem;
  final Widget child;

  @override
  State<HemLeftoverReread> createState() => _HemLeftoverRereadState();
}

class _HemLeftoverRereadState extends State<HemLeftoverReread>
    with WidgetsBindingObserver {
  bool _onScreen = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final onScreen =
        MainTabShown.of(context) && (ModalRoute.isCurrentOf(context) ?? true);
    if (onScreen && !_onScreen) _reread();
    _onScreen = onScreen;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _onScreen) _reread();
  }

  void _reread() => unawaited(widget.hem.rereadAllergens());

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
