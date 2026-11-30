// MOB #34: el contenido que se envía al sindicato sólo lleva la whitelist
// F06 (cuatro campos; CANCEL sin cantidad) y nada privado ni contextual.
import 'dart:convert';

import 'package:agroquimicos/domain/sync/bindings/central_references.dart';
import 'package:agroquimicos/domain/sync/sync_types.dart';
import 'package:agroquimicos/domain/sync/sync_wire.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/f04_mode_fixtures.dart' show memberA, tempDbPath;
import '../../support/f05_sync_fixtures.dart';

const op = '11111111-1111-4111-8111-111111111111';

OutboxEntry entryFor(SyncAction action) => OutboxEntry(
  id: 1,
  operationId: op,
  ownerBindingId: 1,
  projectionType: ProjectionType.declaredNeed,
  action: action,
  campaignRef: campaignRef,
  productRef: litreRef,
  baseUnit: BaseUnit.ml,
  quantityBase: action == SyncAction.cancel ? null : '2500',
  predecessorOperationId: action == SyncAction.publish
      ? null
      : '22222222-2222-4222-8222-222222222222',
  predecessorKind: action == SyncAction.publish ? null : PredecessorKind.value,
  reconciliationReference: null,
  status: OutboxStatus.pending,
  attempts: 0,
  createdAt: '2026-10-15T00:00:00.000Z',
);

void main() {
  for (final round in [1, 3]) {
    test('reencadenar conserva vigencia y cantidad de ronda $round', () async {
      final now = DateTime(2026, 10, 15);
      final fixture = await seedSyncFixture(
        path: await tempDbPath('rebase-round-$round'),
        clock: () => now,
      );
      addTearDown(fixture.database.close);
      await fixture.bindings.saveNeedRounds(memberA.tenantId, [
        CentralNeedRound(
          campaignRef: campaignRef,
          productRef: litreRef,
          baseUnit: BaseUnit.ml,
          roundVersion: round,
        ),
      ]);
      final id = await fixture.needs.declare(
        referenceDate: now,
        productId: fixture.litreProductId,
        quantityBase: 1000,
        validUntil: DateTime(2026, 10, 20),
      );
      final parent = await fixture.outbox.markSending(
        (await fixture.outboxEntries()).single,
      );
      if (round == 1) {
        await fixture.needs.updateQuantity(id, 3000);
      } else {
        await fixture.needs.renewValidity(
          id,
          validUntil: DateTime(2026, 10, 25),
        );
      }
      final successor = (await fixture.outboxEntries()).last;
      await fixture.outbox.recordTerminal(
        parent,
        OutboxStatus.rejected,
        'INVALID',
      );
      final rebased = (await fixture.outboxEntries()).last;
      expect(rebased.operationId, successor.operationId);
      expect(rebased.action, SyncAction.publish);
      expect(rebased.predecessorOperationId, isNull);
      expect(rebased.quantityBase, round == 1 ? '3000' : '1000');
      expect(rebased.validUntil, round == 1 ? '2026-10-20' : '2026-10-25');
      expect(rebased.createdAt, successor.createdAt);
      expect(envelopeOf(rebased)['payload'], envelopeOf(successor)['payload']);
      expect(rebased.roundVersion, round);
    });
  }

  for (final attempted in [false, true]) {
    test('reencadenar CANCEL con intento previo: $attempted', () async {
      final fixture = await seedSyncFixture(clock: () => inCampaign);
      addTearDown(fixture.database.close);
      final id = await fixture.needs.declare(
        referenceDate: inCampaign,
        productId: fixture.litreProductId,
        quantityBase: 1000,
        validUntil: DateTime(2026, 10, 20),
      );
      final first = (await fixture.outboxEntries()).single;
      await fixture.outbox.recordAccepted(
        first,
        inCampaign.toUtc().toIso8601String(),
      );
      await fixture.needs.updateQuantity(id, 5000);
      final parent = await fixture.outbox.markSending(
        (await fixture.outboxEntries()).last,
      );
      await fixture.needs.withdraw(id);
      final queued = (await fixture.outboxEntries()).last;
      final cancel = attempted
          ? await fixture.outbox.markSending(queued)
          : queued;
      await fixture.outbox.recordTerminal(
        parent,
        OutboxStatus.rejected,
        'INVALID',
      );
      final successor = (await fixture.outboxEntries()).last;
      expect(successor.operationId, cancel.operationId);
      expect(successor.action, SyncAction.cancel);
      expect(
        successor.predecessorOperationId,
        (attempted ? parent : first).operationId,
      );
      expect((envelopeOf(successor)['payload'] as Map).keys, {
        'campaign_ref',
        'product_ref',
        'base_unit',
      });
      if (attempted) expect(envelopeOf(successor), envelopeOf(cancel));
    });
  }

  group('envelope v1 (§4, F06 §2)', () {
    test(
      'seis claves; payload con exactamente la whitelist de cada acción',
      () {
        final publish = envelopeOf(entryFor(SyncAction.publish));
        expect(publish.keys, {
          'contractVersion',
          'operationId',
          'projectionType',
          'action',
          'causal',
          'payload',
        });
        expect(publish['contractVersion'], 1);
        expect((publish['payload']! as Map).keys, {
          'campaign_ref',
          'product_ref',
          'base_unit',
          'quantity_base',
        });
        // La cantidad viaja como decimal en texto, nunca como número JSON.
        expect((publish['payload']! as Map)['quantity_base'], '2500');
        expect((publish['causal']! as Map).keys, {
          'predecessorOperationId',
          'reconciliationReference',
        });
        final cancel = envelopeOf(entryFor(SyncAction.cancel));
        expect((cancel['payload']! as Map).keys, {
          'campaign_ref',
          'product_ref',
          'base_unit',
        });
      },
    );

    test('nada privado ni contextual viaja en el envelope', () {
      final text = jsonEncode(envelopeOf(entryFor(SyncAction.supersede)));
      for (final forbidden in [
        'tenant',
        'member',
        'account',
        'clientId',
        'person',
        'name',
        'notes',
        'cost',
        'token',
      ]) {
        expect(text.toLowerCase(), isNot(contains(forbidden.toLowerCase())));
      }
    });
  });
}
