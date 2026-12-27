/// Keeps a recipe page beside the week on its dish's current choices
/// (BUT-2714).
library;

import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import 'package:butlery/core/di/leftover_dinners_from_locator.dart';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/services/menu/guest_dish_verdict.dart';
import 'package:butlery/viewmodels/recipe_detail_viewmodel.dart';
import 'package:butlery/widgets/common/layout/detail_pane.dart';
import 'package:butlery/widgets/menu/calendar/week_dish_link.dart';

/// Updates the page in place: building it anew would drop the State that is
/// waiting for cooking mode to return. A pushed page keeps the choices it was
/// opened with, and follows only what a party's guests need (BUT-2546).
class WeekDishFollower extends StatefulWidget {
  const WeekDishFollower({super.key, required this.link, required this.child});

  final WeekDishLink? link;
  final Widget child;

  @override
  State<WeekDishFollower> createState() => _WeekDishFollowerState();
}

class _WeekDishFollowerState extends State<WeekDishFollower> {
  WeekDishLink? _followed;
  bool _inPane = false;

  @override
  void initState() {
    super.initState();
    final link = widget.link;
    if (link == null || link.week.isDisposed) return;
    _inPane = DetailPane.isInside(context);
    if (!_inPane && !partyDinnerEnabled()) return;
    _followed = link;
    link.week.addListener(_read);
    // A turned screen builds the page again from the choices it was first
    // opened with.
    WidgetsBinding.instance.addPostFrameCallback((_) => _read());
  }

  void _read() {
    if (!mounted) return;
    final entry = _followed?.entry;
    if (entry == null) return;
    final page = context.read<RecipeDetailViewModel>();
    page.showGuestNeeds(
      GuestDishVerdict.needsOf(
        _followed!.week.plan,
        entry,
        on: partyDinnerEnabled(),
      ),
    );
    if (!_inPane) return;
    // A dish that now opens another recipe leaves the shown one without
    // choices.
    page.showWeekVariants(
      entry.recipeId == page.recipe.id
          ? _followed!.variantsFor(page.recipe)
          : <EntryVariant>[],
    );
  }

  @override
  void dispose() {
    _followed?.week.removeListener(_read);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
