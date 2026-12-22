import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/week_wish.dart';
import 'package:butlery/services/menu/week_wishes.dart';

/// What [plan]'s week was asked to be. A week with no dishes left follows no
/// wish: it was emptied by hand, and nothing on screen would explain why some
/// recipes are missing.
Future<WeekWish> weekWishOf(WeeklyMenuPlan? plan) async {
  if (plan == null || plan.isEmpty) return WeekWish.none;
  final wishes = ServiceLocator.tryGet<WeekWishes>();
  return await wishes?.of(plan.weekStartDate) ?? WeekWish.none;
}
