/// BUT-2801 (A-01 / P-01): `DIContainer.checkHealth()` must verify
/// `registerFactory` registrations with `isRegistered` without instantiating
/// them, while still health-checking singleton services.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/di/interfaces/di_module.dart';
import 'package:butlery/core/di/interfaces/service_health.dart';

class _FakeFactoryVm {}

class _FakeSingletonService implements HealthCheckable {
  @override
  Future<bool> healthCheck() async => true;

  @override
  String get healthStatus => 'ok';
}

class _TestHealthModule implements DIModule, HasFactoryTypes {
  _TestHealthModule({required this.onFactoryCreated});

  final void Function() onFactoryCreated;

  @override
  String get name => 'TestHealth';

  @override
  List<Type> get dependencies => const [];

  @override
  List<Type> get provides => const [_FakeSingletonService, _FakeFactoryVm];

  @override
  Set<Type> get factoryTypes => const {_FakeFactoryVm};

  @override
  Future<void> configure(GetIt container) async {
    container.registerLazySingleton<_FakeSingletonService>(
      () => _FakeSingletonService(),
    );
    container.registerFactory<_FakeFactoryVm>(() {
      onFactoryCreated();
      return _FakeFactoryVm();
    });
  }

  @override
  Future<void> configureUserScope(GetIt container) async {}

  @override
  Future<void> initialize() async {}

  @override
  Future<bool> healthCheck() async => true;

  @override
  int get priority => 1;
}

void main() {
  test(
    'DIContainer.checkHealth creates 0 registerFactory instances and verifies registration',
    () async {
      final di = DIContainer();
      await di.reset();
      var factoryCreations = 0;

      di.registerModule(
        _TestHealthModule(onFactoryCreated: () => factoryCreations++),
      );
      await di.initialize();

      final report = await di.checkHealth();

      expect(factoryCreations, 0);
      expect(report.isHealthy, isTrue);
      expect(report.healthyCount, 2);
      expect(report.unhealthyCount, 0);

      await di.reset();
    },
  );
}
