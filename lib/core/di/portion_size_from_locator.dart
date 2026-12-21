import 'package:get_it/get_it.dart';

import 'package:butlery/models/nutrition/portion_size.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';

/// The signed-in profile's portion size for the nutrition values, read at
/// each call since the profile loads after the services are built; normal
/// until it has loaded. Read from the profile, never from PermissionService.
PortionSize Function() portionSizeFromProfile(GetIt container) => () {
  if (!container.isRegistered<OwnProfileReader>()) return PortionSize.normal;
  return container<OwnProfileReader>().currentUserProfile?.portionSize ??
      PortionSize.normal;
};
