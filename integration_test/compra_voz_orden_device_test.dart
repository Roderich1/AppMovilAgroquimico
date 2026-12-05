// Entrada controlada de texto. Usa Android, el formulario real y SQLite.
import 'dart:io';

import 'package:agroquimicos/app/app.dart';
import 'package:agroquimicos/data/access/operation_mode_store.dart';
import 'package:agroquimicos/data/agro_repository.dart';
import 'package:agroquimicos/data/database/app_database.dart';
import 'package:agroquimicos/domain/access/operation_mode.dart';
import 'package:agroquimicos/voice/voice_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;

import '../test/support/f04_app_access.dart';
import '../test/support/f04_mode_ui_harness.dart';
import '../test/support/purchase_form_driver.dart';
import '../test/support_rdm2/a_purchase_sheet.dart';
import '../test/voice/support/fake_speech_transcription_port.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('producto primero, revisión manual y una sola compra en SQLite', (
    tester,
  ) async {
    final folder = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('agro-voz-device-'),
    ))!;
    final database = AppDatabase(path: p.join(folder.path, 'fixture.db'));
    addTearDown(database.close);
    await tester.runAsync(() async {
      await seedActivatedInstallation(database);
      await OperationModeStore(database)
          .apply(OperationMode.personal, confirmed: true);
      final repo = AgroRepository(database);
      await repo.addCampaign(name: 'Campaña sintética', start: DateTime(2026));
      await repo.addProduct(name: 'Boro Foliar');
      await repo.addSupplier(name: 'Agro Norte');
    });

    final port = FakeSpeechTranscriptionPort(
      script: const [
        FakeTurn(
          partials: ['Cuatro litros de Boro Foliar'],
          segment:
              'Compré Boro Foliar, dos litros a doce bolivianos, '
              'proveedor Agro Norte',
          endsOnStop: true,
        ),
      ],
      repeatLast: false,
    );
    final offline = OfflineTransport();
    final app = await pumpModeApp(
      tester,
      database,
      transport: offline,
      extraOverrides: [
        wholeTurnPortFactoryProvider.overrideWith(
          (_) =>
              () => port,
        ),
      ],
    );
    app.read(routerProvider).push('/compras/nueva');
    await waitFor(tester, find.byKey(const Key('compra-completar-voz')));

    Future<void> tap(String key) async {
      await prepareReachableKey(tester, key);
      final action = reachable(find.byKey(Key(key)));
      await tester.ensureVisible(action);
      await tester.pump();
      await tester.tap(action);
      await settle(tester);
    }

    Future<List<Map<String, Object?>>> rows(String table) async => (await tester
        .runAsync(() async => (await database.database).query(table)))!;

    await tap('compra-completar-voz');
    await tap('voz-hablar');
    final provisional = find.byKey(const Key('compra-voz-provisional'));
    await waitFor(tester, provisional);
    expect(
      tester.widget<Text>(provisional).data,
      'Cuatro litros de Boro Foliar',
    );
    expect(await rows('purchases'), isEmpty);
    await tap('voz-terminar');
    expect(provisional, findsNothing);
    expect(find.textContaining('Boro Foliar'), findsWidgets);
    expect(await rows('purchases'), isEmpty);

    await openPurchaseLine(tester);
    final quantity = reachable(
      find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            widget.decoration?.labelText == 'Cantidad comprada',
      ),
    );
    expect(tester.widget<TextField>(quantity).controller!.text, '2');
    final price = reachable(
      find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            widget.decoration?.labelText == 'Precio por L',
      ),
    );
    expect(tester.widget<TextField>(price).controller!.text, isEmpty);
    await tester.ensureVisible(price);
    await tester.enterText(price, '13');
    await settle(tester);

    await closePurchaseLine(tester);
    if (find.byKey(const Key('voz-panel-cerrar')).evaluate().isNotEmpty) {
      await tap('voz-panel-cerrar');
    }
    await tap('purchase-continue');
    await tap('purchase-paid-no');
    expect(await rows('purchases'), isEmpty);
    await tap('purchase-confirm');

    expect(await rows('purchases'), hasLength(1));
    final item = (await rows('purchase_items')).single;
    expect(item['quantity_base'], 2000);
    expect(item['original_unit_price_minor'], 1300);
    expect(await rows('inventory_lots'), hasLength(1));
    expect(port.startRequests, hasLength(1));
    expect(offline.requests, 0);
  });
}
