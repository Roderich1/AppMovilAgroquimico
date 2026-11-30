import 'dart:convert';

import 'package:agroquimicos/data/sync/central_binding_store.dart';
import 'package:agroquimicos/data/sync/declared_need_store.dart';
import 'package:agroquimicos/domain/sync/bindings/central_references.dart';
import 'package:agroquimicos/domain/sync/sync_types.dart';
import 'package:agroquimicos/domain/sync/sync_wire.dart';
import 'package:agroquimicos/app/local_data_providers.dart'
    show databaseProvider, repositoryProvider;
import 'package:agroquimicos/presentation/screens/union/needs/declared_needs_screen.dart';
import 'package:agroquimicos/services/auth/api_endpoint_config.dart';
import 'package:agroquimicos/services/auth/auth_http_client.dart';
import 'package:agroquimicos/services/sync/sync_access.dart';
import 'package:agroquimicos/services/sync/sync_api.dart';
import 'package:agroquimicos/services/sync/sync_providers.dart';
import 'package:agroquimicos/services/sync/sync_worker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../support/f04_mode_fixtures.dart';
import '../../support/f05_sync_fixtures.dart';

Future<void> _waitForDbScreen(WidgetTester tester, Finder target) async {
  for (var frame = 0; frame < 100 && target.evaluate().isEmpty; frame++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }
  expect(target, findsOneWidget);
}

void main() {
  sqfliteFfiInit();

  test('declare con validUntil guarda vigencia, valida que no sea pasada y envía valid_until y round_version en el envelope', () async {
    var now = DateTime.utc(2026, 10, 15, 14);
    final fixture = await seedSyncFixture(clock: () => now);
    final futureValidUntil = DateTime(2026, 11, 20);
    final pastValidUntil = DateTime(2026, 10, 10);

    await expectLater(
      fixture.needs.declare(
        referenceDate: inCampaign,
        productId: fixture.litreProductId,
        quantityBase: 25000,
        validUntil: pastValidUntil,
      ),
      throwsA(isA<DeclaredNeedException>()),
    );

    final needId = await fixture.needs.declare(
      referenceDate: inCampaign,
      productId: fixture.litreProductId,
      quantityBase: 25000,
      validUntil: futureValidUntil,
    );

    final list = await fixture.needs.needs();
    expect(list, hasLength(1));
    final need = list.single;
    expect(need.id, needId);
    expect(need.validUntil, '2026-11-20');
    expect(need.referenceDate, '2026-10-15');
    expect(need.roundVersion, 1);
    expect(need.isExpiredOn(DateTime(2026, 11, 20)), isFalse);
    expect(need.isExpiredOn(DateTime(2026, 11, 21)), isTrue);

    final entry = (await fixture.outboxEntries()).single;
    expect(entry.validUntil, '2026-11-20');
    expect(entry.roundVersion, 1);
    final payload = envelopeOf(entry)['payload']! as Map<String, Object?>;
    expect(payload['valid_until'], '2026-11-20');
    expect(payload['round_version'], 1);
    expect(payload['quantity_base'], '25000');
  });

  test('renovar vigencia envía SUPERSEDE con nueva fecha y conserva historial; retirar envía CANCEL sin valid_until', () async {
    final now = DateTime.utc(2026, 10, 15, 14);
    final fixture = await seedSyncFixture(clock: () => now);
    final needId = await fixture.needs.declare(
      referenceDate: inCampaign,
      productId: fixture.litreProductId,
      quantityBase: 10000,
      validUntil: DateTime(2026, 11, 1),
    );
    final firstEntry = (await fixture.outboxEntries()).single;
    await fixture.outbox.markSending(firstEntry);
    await fixture.outbox.recordAccepted(firstEntry, '2026-10-15T12:00:00.000Z');

    await fixture.needs.renewValidity(
      needId,
      validUntil: DateTime(2026, 12, 15),
    );
    final needs = await fixture.needs.needs();
    expect(needs.single.validUntil, '2026-12-15');
    final entries = await fixture.outboxEntries();
    expect(entries, hasLength(2));
    final renewEntry = entries.last;
    expect(renewEntry.action, SyncAction.supersede);
    expect(renewEntry.validUntil, '2026-12-15');
    expect(renewEntry.roundVersion, 1);
    final versions = await fixture.needs.history(needId);
    expect(versions, hasLength(2));

    await fixture.outbox.markSending(renewEntry);
    await fixture.outbox.recordAccepted(renewEntry, '2026-10-15T12:05:00.000Z');

    await fixture.needs.withdraw(needId);
    final cancelEntry = (await fixture.outboxEntries()).last;
    expect(cancelEntry.action, SyncAction.cancel);
    final cancelPayload =
        envelopeOf(cancelEntry)['payload']! as Map<String, Object?>;
    expect(cancelPayload.containsKey('valid_until'), isFalse);
    expect(cancelPayload.containsKey('round_version'), isFalse);
    expect(
      (await fixture.needs.needs()).single.status,
      DeclaredNeedStatus.cancelled,
    );
  });

  test('GET /need-rounds guarda ronda vigente y ROUND_STALE preserva borrador local y permite publicar en nueva ronda (incluso con head null)', () async {
    final now = DateTime.utc(2026, 10, 15, 14);
    final fixture = await seedSyncFixture(clock: () => now);
    const disputeRef = '6a1b2c3d-4e5f-4a6b-8c7d-9e0f1a2b3c4d';
    final db = await fixture.database.database;

    final endpoint = SyncApi(
      AuthHttpClient(
        config: ApiEndpointConfig(Uri.parse('https://sindicato.example')),
        client: MockClient((request) async {
          expect(request.method, 'GET');
          expect(request.url.path, '/api/v1/sync/v1/need-rounds');
          expect(request.headers['authorization'], 'Bearer token-sintetico');
          return http.Response(
            jsonEncode({
              'contractVersion': 1,
              'rounds': [
                {
                  'campaign_ref': campaignRef,
                  'product_ref': kiloRef,
                  'canonical_product_ref': kiloRef,
                  'base_unit': 'G',
                  'round_version': 2,
                  'last_reset_at': null,
                },
              ],
            }),
            200,
          );
        }),
      ),
    );
    final rounds = await endpoint.needRounds('token-sintetico');
    await fixture.bindings.saveNeedRounds(memberA.tenantId, rounds);
    expect(
      await CentralBindingStore.roundVersionFor(
        db,
        tenantId: memberA.tenantId,
        campaignRef: campaignRef,
        productRef: kiloRef,
        baseUnit: BaseUnit.g,
      ),
      2,
    );

    // El teléfono tenía ronda 1 cacheada para litro y recibe CONFLICT ROUND_STALE.
    final needId = await fixture.needs.declare(
      referenceDate: inCampaign,
      productId: fixture.litreProductId,
      quantityBase: 68000,
      validUntil: DateTime(2026, 11, 30),
    );
    final staleEntry = (await fixture.outboxEntries()).single;
    final access = SyncAccessHolder()
      ..accept('token-sintetico', memberA.memberId, memberA.tenantId);
    final worker = SyncWorker(
      outbox: fixture.outbox,
      owners: fixture.owners,
      api: () => SyncApi(
        AuthHttpClient(
          config: ApiEndpointConfig(Uri.parse('https://sindicato.example')),
          client: MockClient(
            (req) async => http.Response(
              ackJson(
                staleEntry.operationId,
                outcome: 'CONFLICT',
                code: 'ROUND_STALE',
                reference: disputeRef,
              ),
              200,
            ),
          ),
        ),
      ),
      access: access,
    );
    final report = await worker.run();
    expect(report.conflicts, 1);

    final staleNeed = (await fixture.needs.needs()).single;
    expect(staleNeed.isRoundStale, isTrue);
    expect(staleNeed.quantityBase, 68000);
    expect(staleNeed.validUntil, '2026-11-30');

    // El intento atrasado no abre una disputa sobre la contribución central.
    final view = OperationView.validate({
      'ack': jsonDecode(
        ackJson(
          staleEntry.operationId,
          outcome: 'CONFLICT',
          code: 'ROUND_STALE',
          reference: disputeRef,
        ),
      ),
      'contribution': {
        'status': 'ARCHIVED',
        'headOperationId': null,
        'reconciliationReference': null,
      },
    }, staleEntry.operationId)!;

    await expectLater(
      fixture.needs.resolveConflict(
        needId: needId,
        choice: ConflictChoice.keepMine,
        view: view,
      ),
      throwsA(isA<DeclaredNeedException>()),
    );
    expect((await fixture.outboxEntries()).single.resolvedAt, isNull);

    await fixture.bindings.saveNeedRounds(memberA.tenantId, const [
      CentralNeedRound(
        campaignRef: campaignRef,
        productRef: litreRef,
        baseUnit: BaseUnit.ml,
        roundVersion: 2,
      ),
    ]);

    await fixture.needs.resolveConflict(
      needId: needId,
      choice: ConflictChoice.keepMine,
      view: view,
    );

    final resolvedNeed = (await fixture.needs.needs()).single;
    expect(resolvedNeed.roundVersion, 2);
    expect(resolvedNeed.quantityBase, 68000);
    expect(resolvedNeed.validUntil, '2026-11-30');
    expect(resolvedNeed.needsResolution, isFalse);

    final outbox = await fixture.outboxEntries();
    expect(outbox, hasLength(2));
    expect(outbox.first.resolvedAt, isNotNull);
    final republished = outbox.last;
    expect(republished.action, SyncAction.publish);
    expect(republished.predecessorOperationId, isNull);
    expect(republished.reconciliationReference, isNull);
    expect(republished.roundVersion, 2);
    expect(republished.validUntil, '2026-11-30');
  });

  testWidgets(
    'pantalla muestra selector Hasta cuándo necesita el producto, estado de vigencia vencida y Renovar vigencia',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(420, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final now = DateTime.now();
      final expiredDay = now.subtract(const Duration(days: 5));
      var currentClock = expiredDay;
      final fixture = (await tester.runAsync(
        () => seedSyncFixture(
          path: inMemoryDatabasePath,
          clock: () => currentClock,
        ),
      ))!;

      await tester.runAsync(() async {
        await fixture.needs.declare(
          referenceDate: inCampaign,
          productId: fixture.litreProductId,
          quantityBase: 15000,
          validUntil: expiredDay.add(const Duration(days: 1)),
        );
      });
      currentClock = now;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(fixture.database),
            repositoryProvider.overrideWithValue(fixture.repo),
            declaredNeedStoreProvider.overrideWithValue(fixture.needs),
            centralBindingStoreProvider.overrideWithValue(fixture.bindings),
            syncOutboxStoreProvider.overrideWithValue(fixture.outbox),
          ],
          child: const MaterialApp(home: Scaffold(body: DeclaredNeedsScreen())),
        ),
      );
      await _waitForDbScreen(tester, find.textContaining('Vigencia vencida:'));
      expect(find.text('Renovar vigencia'), findsOneWidget);

      await tester.tap(find.widgetWithText(FilledButton, 'Declarar'));
      await _waitForDbScreen(
        tester,
        find.byKey(const Key('needs-valid-until-picker')),
      );
      expect(
        find.textContaining('Hasta cuándo necesita el producto:'),
        findsOneWidget,
      );
    },
  );
}
