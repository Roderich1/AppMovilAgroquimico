import 'package:agroquimicos/data/sync/declared_need_store.dart';
import 'package:agroquimicos/domain/sync/bindings/central_references.dart';
import 'package:agroquimicos/domain/sync/sync_types.dart';
import 'package:agroquimicos/domain/sync/sync_wire.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/f04_mode_fixtures.dart'
    show memberA, memberAOtherTenant, openDb, tempDbPath;
import '../../support/f05_sync_fixtures.dart';

const _otherPhoneOperation = '11111111-1111-4111-8111-111111111111';

CentralNeedRound _round(int version) => CentralNeedRound(
  campaignRef: campaignRef,
  productRef: litreRef,
  baseUnit: BaseUnit.ml,
  roundVersion: version,
);

void main() {
  for (final alreadyPublished in [false, true]) {
    test(
      'ronda nueva con valor vigente de otro teléfono: $alreadyPublished',
      () async {
        var now = inCampaign;
        final path = await tempDbPath('need-round-history');
        var fixture = await seedSyncFixture(path: path, clock: () => now);
        final needId = await fixture.needs.declare(
          referenceDate: now,
          productId: fixture.litreProductId,
          quantityBase: 1000,
          validUntil: DateTime(2026, 10, 20),
        );
        await fixture.needs.updateQuantity(
          needId,
          1500,
          validUntil: DateTime(2026, 10, 21),
        );
        final outgoing = (await fixture.outboxEntries()).single;
        await fixture.outbox.markSending(outgoing);
        await fixture.outbox.recordAccepted(outgoing, '2026-10-15T12:00:00Z');
        final accepted = (await fixture.outboxRows()).single;
        final initialHistory = await fixture.needs.history(needId);
        expect(initialHistory.map((row) => row.validUntil), [
          '2026-10-21',
          '2026-10-20',
        ]);
        expect(initialHistory.map((row) => row.quantityBase), [1500, 1000]);
        expect(initialHistory.map((row) => row.operationId).toSet(), {
          outgoing.operationId,
        });
        expect(
          (await fixture.needs.needs()).single.centralRoundVersion,
          isNull,
        );

        await fixture.bindings.saveNeedRounds(memberAOtherTenant.tenantId, [
          _round(8),
        ]);
        expect((await fixture.needs.needs()).single.isPreviousRound, isFalse);
        await fixture.bindings.saveNeedRounds(memberA.tenantId, [_round(2)]);
        await fixture.database.close();
        fixture = reopenFixture(fixture, openDb(path), clock: () => now);
        addTearDown(fixture.database.close);

        now = DateTime(2026, 10, 22);
        final previous = (await fixture.needs.needs()).single;
        expect(previous.isPreviousRound, isTrue);
        expect(previous.isExpiredOn(now), isTrue);
        expect(previous.syncStatus, OutboxStatus.acked);
        expect(previous.quantityBase, 1500);
        expect((await fixture.outboxRows()).single, accepted);
        await expectLater(
          fixture.needs.updateQuantity(needId, 4000),
          throwsA(isA<DeclaredNeedException>()),
        );
        final view = OperationView(
          SyncAck(
            operationId: outgoing.operationId,
            outcome: AckOutcome.applied,
            code: 'OK',
            serverAcceptedAt: '2026-10-15T12:00:00Z',
            reconciliationReference: null,
          ),
          ContributionView(
            status: alreadyPublished ? 'ACTIVE' : 'ARCHIVED',
            headOperationId: alreadyPublished
                ? _otherPhoneOperation
                : outgoing.operationId,
            reconciliationReference: null,
          ),
        );
        await expectLater(
          fixture.needs.republishPreviousRound(
            need: previous,
            currentRound: 2,
            view: view,
            validUntil: DateTime(2026, 10, 21),
          ),
          throwsA(isA<DeclaredNeedException>()),
        );
        await fixture.needs.republishPreviousRound(
          need: previous,
          currentRound: 2,
          view: view,
          validUntil: DateTime(2026, 10, 30),
        );
        final outbox = await fixture.outboxRows();
        expect(outbox.first, accepted);
        final newEntry = OutboxEntry.fromRow(outbox.last);
        expect(newEntry.operationId, isNot(outgoing.operationId));
        expect(
          newEntry.action,
          alreadyPublished ? SyncAction.supersede : SyncAction.publish,
        );
        expect(
          newEntry.predecessorOperationId,
          alreadyPublished ? _otherPhoneOperation : null,
        );
        expect(newEntry.roundVersion, 2);
        expect(newEntry.validUntil, '2026-10-30');
        expect(newEntry.quantityBase, '1500');
        expect(
          (await fixture.outbox.readyToSend(
            activeBindingId: fixture.ownerBindingId,
            now: now,
          )).single.operationId,
          newEntry.operationId,
        );
        final history = await fixture.needs.history(needId);
        expect(history.map((row) => row.roundVersion), [2, 1, 1]);
        expect(history.map((row) => row.validUntil), [
          '2026-10-30',
          '2026-10-21',
          '2026-10-20',
        ]);
        expect(history.map((row) => row.referenceDate).toSet(), {'2026-10-15'});
      },
    );
  }

  test(
    'actualizar referencias no cambia ni envía un pendiente de otra ronda',
    () async {
      final fixture = await seedSyncFixture(clock: () => inCampaign);
      addTearDown(fixture.database.close);
      await fixture.bindings.saveNeedRounds(memberA.tenantId, [_round(2)]);
      final id = await fixture.needs.declare(
        referenceDate: inCampaign,
        productId: fixture.litreProductId,
        quantityBase: 1000,
        validUntil: inCampaign,
      );
      final pending = (await fixture.outboxRows()).single;
      await fixture.bindings.saveNeedRounds(memberA.tenantId, [_round(3)]);
      final need = (await fixture.needs.needs()).single;
      expect(need.roundVersion, 2);
      expect(need.centralRoundVersion, 3);
      expect(need.isPreviousRound, isTrue);
      expect(need.isExpiredOn(inCampaign), isFalse);
      expect(need.syncStatus, OutboxStatus.pending);
      expect((await fixture.outboxRows()).single, pending);
      expect((await fixture.needs.history(id)).single.roundVersion, 2);
    },
  );
}
