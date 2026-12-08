import 'package:agroquimicos/app/app.dart';
import 'package:agroquimicos/data/database/app_database.dart';
import 'package:agroquimicos/voice/voice_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../support/f04_mode_ui_harness.dart';
import '../voice/support/fake_speech_transcription_port.dart';

/// #120 (F09-D2): al confirmar una operación dictada por voz en los
/// formularios unificados (compra, planificación y aplicación), la pantalla
/// debe cerrar sin mostrar el diálogo «¿Descartar cambios?», mientras que
/// retroceder antes de confirmar sigue preguntando y no escribe en SQLite.
void main() {
  sqfliteFfiInit();

  Future<({AppDatabase database, ProviderContainer container})> launchForm(
    WidgetTester tester,
    String name,
    String route,
    String voiceTriggerKey,
    List<FakeTurn> script, {
    bool stock = false,
    bool withSupplier = false,
  }) async {
    await tester.binding.setSurfaceSize(const Size(800, 3600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final s = await activatedHousehold(tester, name);
    await tester.runAsync(() async {
      final h = s.household;
      if (stock) await h.buy(h.titular, 5000);
      if (withSupplier) await h.repo.addSupplier(name: 'Agro Norte');
    });
    final port = FakeSpeechTranscriptionPort(script: script, repeatLast: false);
    final c = await pumpModeApp(
      tester,
      s.database,
      extraOverrides: [
        speechPortFactoryProvider.overrideWith(
          (ref) =>
              () => port,
        ),
      ],
    );
    c.read(routerProvider).push(route);
    await waitFor(tester, find.byKey(Key(voiceTriggerKey)));
    await settle(tester);
    return (database: s.database, container: c);
  }

  Future<void> tapKey(WidgetTester tester, String key) async {
    await tester.ensureVisible(find.byKey(Key(key)));
    await tester.pump();
    await tester.tap(find.byKey(Key(key)));
    await settle(tester);
  }

  Future<void> dictate(WidgetTester tester) async {
    await tapKey(tester, 'voz-hablar');
    await tapKey(tester, 'voz-terminar');
    await settle(tester);
  }

  Future<int> countRows(
    WidgetTester tester,
    AppDatabase db,
    String table,
  ) async =>
      (await tester.runAsync(() async => (await db.database).query(table)))!
          .length;

  testWidgets(
    '#120 compra por voz: confirmar registra y sale sin diálogo de descarte',
    (tester) async {
      final env = await launchForm(
        tester,
        'd2-compra',
        '/compras/nueva',
        'compra-completar-voz',
        const [
          FakeTurn(
            segment:
                'compra de diez litros de Glifosato a 50 bolivianos el litro, '
                'proveedor Agro Norte, todo para Hermana',
            endsOnStop: true,
          ),
        ],
        withSupplier: true,
      );
      await tapKey(tester, 'compra-completar-voz');
      await dictate(tester);
      await tapKey(tester, 'purchase-continue');
      await tapKey(tester, 'purchase-paid-no');
      await tapKey(tester, 'purchase-confirm');
      await tester.pump(const Duration(milliseconds: 500));
      await settle(tester);

      expect(find.text('¿Descartar cambios?'), findsNothing);
      expect(find.byKey(const Key('purchase-confirm')), findsNothing);
      expect(await countRows(tester, env.database, 'purchases'), 1);
    },
  );

  testWidgets(
    '#120 planificación por voz: confirmar registra y sale sin diálogo de descarte',
    (tester) async {
      final env = await launchForm(
        tester,
        'd2-plan',
        '/planificacion/nueva',
        'plan-completar-voz',
        const [
          FakeTurn(
            segment: 'planificar el chaco titular con dos litros por hectárea de Glifosato',
            endsOnStop: true,
          ),
        ],
      );
      await tapKey(tester, 'plan-completar-voz');
      await dictate(tester);
      await tapKey(tester, 'plan-confirm');
      await tester.pump(const Duration(milliseconds: 500));
      await settle(tester);

      expect(find.text('¿Descartar cambios?'), findsNothing);
      expect(find.byKey(const Key('plan-confirm')), findsNothing);
      expect(await countRows(tester, env.database, 'application_plans'), 1);
    },
  );

  testWidgets(
    '#120 planificación por voz: volver antes de confirmar sí pide descarte y no escribe',
    (tester) async {
      final env = await launchForm(
        tester,
        'd2-plan-back',
        '/planificacion/nueva',
        'plan-completar-voz',
        const [
          FakeTurn(
            segment: 'planificar el chaco titular con dos litros por hectárea de Glifosato',
            endsOnStop: true,
          ),
        ],
      );
      await tapKey(tester, 'plan-completar-voz');
      await dictate(tester);
      Navigator.of(tester.element(find.byKey(const Key('plan-confirm'))))
          .maybePop();
      await settle(tester);
      expect(find.text('¿Descartar cambios?'), findsOneWidget);
      await tester.tap(find.text('Descartar cambios'));
      await tester.pump(const Duration(milliseconds: 500));
      await settle(tester);
      expect(find.byKey(const Key('plan-confirm')), findsNothing);
      expect(await countRows(tester, env.database, 'application_plans'), 0);
    },
  );

  testWidgets(
    '#120 aplicación por voz: confirmar registra y sale sin diálogo de descarte',
    (tester) async {
      final env = await launchForm(
        tester,
        'd2-aplicacion',
        '/aplicaciones/nueva',
        'aplicacion-completar-voz',
        const [
          FakeTurn(
            segment: 'apliqué dos litros de Glifosato en el chaco titular en media hectárea',
            endsOnStop: true,
          ),
        ],
        stock: true,
      );
      await tapKey(tester, 'aplicacion-completar-voz');
      await settle(tester);
      await dictate(tester);
      await tapKey(tester, 'application-continue');
      await tapKey(tester, 'application-continue');
      await tapKey(tester, 'application-confirm');
      await tester.pump(const Duration(milliseconds: 500));
      await settle(tester);

      expect(find.text('¿Descartar cambios?'), findsNothing);
      expect(find.byKey(const Key('application-confirm')), findsNothing);
      expect(await countRows(tester, env.database, 'applications'), 1);
    },
  );
}
