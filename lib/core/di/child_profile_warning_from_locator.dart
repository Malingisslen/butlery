import 'package:butlery/core/di/household_links_from_locator.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/services/connectivity_monitoring_service.dart';
import 'package:butlery/services/family/child_profile_warning.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';

/// [ChildProfileWarning] over whatever is registered now.
ChildProfileWarning childProfileWarningFromLocator() => ChildProfileWarning(
  links: householdLinksFromLocator(),
  profiles: ServiceLocator.tryGet<OwnProfileReader>(),
  isOnline: () =>
      ServiceLocator.tryGet<ConnectivityMonitoringService>()
          ?.isConnectedToInternet ??
      true,
);
