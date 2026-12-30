/// BUT-2801 (P-02): `MinaReceptView` must resolve
/// `SharedContentCoordinatorViewModel` once in `initState` and dispose it in
/// `dispose`, never instantiating a new factory instance on `build()`.
library;

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/viewmodels/shared_content/shared_content_coordinator_viewmodel.dart';

import '../../../infrastructure/factories/mock_factory.dart';
import '../../../views/design_states/state_harness.dart';
import '../../../views/design_states/state_host.dart';
import '../../../views/design_states/state_hosts.dart'
    show registerHostFallbacks;
import '../../../views/design_states/state_runner.dart';
import '../../../views/golden_linux/golden_hosts.dart';

final _row = StateRow(
  view: 'mina_recept',
  state: 'DEFAULT',
  drawing: '-',
  evidence: '-',
  host: '-',
  hostFile: '-',
  hostNote: null,
  block288Category: '-',
  ownerNow: null,
);

void main() {
  setUpAll(registerHostFallbacks);

  testWidgets(
    'resolves SharedContentCoordinatorViewModel once across rebuilds and disposes it',
    (tester) async {
      final base = minaReceptHostWith();
      var created = 0;
      var disposed = 0;

      final host = StateHost(
        build: (ctx) async {
          final home = await base.build(ctx);
          final getIt = GetIt.instance;
          if (getIt.isRegistered<SharedContentCoordinatorViewModel>()) {
            getIt.unregister<SharedContentCoordinatorViewModel>();
          }
          getIt.registerFactory<SharedContentCoordinatorViewModel>(() {
            created++;
            final mock = MockFactory.createSharedContentCoordinatorViewModel();
            when(() => mock.dispose()).thenAnswer((_) => disposed++);
            return mock;
          });
          return home;
        },
        reach: base.reach,
      );

      final start = tester.binding.clock.now();
      await withClock(
        Clock(
          () => goldenNow.add(tester.binding.clock.now().difference(start)),
        ),
        () async {
          await pumpState(
            tester,
            _row,
            Brightness.light,
            size: const Size(400, 1600),
            host: host,
          );
        },
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(created, 1);

      // Tear down the view and verify the coordinator was disposed.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      expect(disposed, 1);
    },
  );
}
