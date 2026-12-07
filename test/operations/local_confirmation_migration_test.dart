import 'package:agroquimicos/data/database/app_database.dart';
import 'package:agroquimicos/data/database/create_schema_v20.dart';
import 'package:agroquimicos/data/database/database_constants.dart';
import 'package:agroquimicos/domain/sync/sync_types.dart';
import 'package:agroquimicos/domain/sync/sync_wire.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../support/f04_mode_fixtures.dart';

const _timestamp = '2026-10-15T12:00:00.000Z';
const _operation = '11111111-1111-4111-8111-111111111111';

Future<void> _restoreV22SyncSchema(Database db) async {
  await db.execute('DROP TABLE need_round_bindings');
  await db.execute('ALTER TABLE declared_needs DROP COLUMN valid_until');
  await db.execute('ALTER TABLE declared_needs DROP COLUMN round_version');
  await db.execute('DROP TABLE declared_need_versions');
  await db.execute('DROP TABLE sync_outbox');
  await db.execute(
    dbSyncOutboxTable
        .replaceAll('      valid_until TEXT,\n', '')
        .replaceAll('      round_version INTEGER,\n', '')
        .replaceFirst(
          "CHECK((resolved_at IS NULL) OR (resolution_head_operation_id IS NOT NULL) OR (last_code = 'ROUND_STALE')),\n      "
              'CHECK(resolved_at IS NOT NULL OR resolution_head_operation_id IS NULL)',
          'CHECK((resolved_at IS NULL) = (resolution_head_operation_id IS NULL))',
        ),
  );
  for (final sql in dbSyncOutboxIndexesAndTriggers) {
    await db.execute(
      sql
          .replaceAll('      OR NEW.valid_until IS NOT OLD.valid_until\n', '')
          .replaceAll(
            '      OR NEW.round_version IS NOT OLD.round_version\n',
            '',
          ),
    );
  }
  await db.execute(dbDeclaredNeedVersionsTable);
  for (final sql in dbDeclaredNeedVersionsTriggers) {
    await db.execute(sql);
  }
}

void main() {
  sqfliteFfiInit();
  for (final from in [22, 23]) {
    test(
      'v$from al esquema actual conserva auditoría, vínculos, envíos e historial',
      () async {
        final path = await tempDbPath('confirmation-v$from');
        final old = await databaseFactoryFfi.openDatabase(
          path,
          options: OpenDatabaseOptions(
            version: from,
            onConfigure: (db) => db.execute('PRAGMA foreign_keys=ON'),
            onCreate: (db, _) async {
              await createSchemaV20(
                db,
                voiceEvidenceSchema: AppDatabase.voiceEvidenceSchema,
              );
              if (from == 22) await _restoreV22SyncSchema(db);
            },
          ),
        );
        final person = await old.insert('persons', {
          'name': 'Titular de fixture',
          'role': 'ADMIN',
          'settlement_policy': 'APPLIED',
          'created_at': _timestamp,
        });
        final owner = await old.insert('owner_bindings', {
          'person_id': person,
          'member_id': 'member-a',
          'tenant_id': 'tenant-a',
          'owner_role': 'ADMIN',
          'bound_at': _timestamp,
        });
        final campaign = await old.insert('campaigns', {
          'name': 'QA',
          'start_date': '2026-01-01',
        });
        final product = await old.insert('products', {
          'name': 'QA',
          'unit': 'L',
          'base_unit': 'ML',
        });
        final pending = <String, Object?>{
          'operation_id': _operation,
          'owner_binding_id': owner,
          'projection_type': 'DECLARED_NEED',
          'action': 'PUBLISH',
          'campaign_ref': 'campaign-qa',
          'product_ref': 'product-qa',
          'base_unit': 'ML',
          'quantity_base': '1200',
          if (from == 23) ...{'valid_until': '2026-10-25', 'round_version': 3},
          'status': 'OUTCOME_UNKNOWN',
          'attempts': 1,
          'created_at': _timestamp,
          'updated_at': _timestamp,
        };
        await old.insert('sync_outbox', pending);
        final need = await old.insert('declared_needs', {
          'owner_binding_id': owner,
          'campaign_id': campaign,
          'product_id': product,
          'status': 'ACTIVE',
          'quantity_base': 1200,
          'reference_date': '2026-10-15',
          if (from == 23) ...{'valid_until': '2026-10-25', 'round_version': 3},
          'current_version': 2,
          'updated_at': _timestamp,
        });
        for (final version in [1, 2]) {
          await old.insert('declared_need_versions', {
            'declared_need_id': need,
            'version': version,
            'status': 'ACTIVE',
            'quantity_base': version == 1 ? 1000 : 1200,
            'reference_date': '2026-10-15',
            'operation_id': _operation,
            'created_at': _timestamp,
          });
        }
        final audit = {
          'reversal_ref': '22222222-2222-4222-8222-222222222222',
          'operation_type': 'TRANSFER',
          'operation_id': 1,
          'reason': 'Duplicado',
          'actor_person_id': person,
          'actor_binding_id': owner,
          'actor_member_id': 'member-a',
          'actor_tenant_id': 'tenant-a',
          'actor_method': from == 22 ? 'LOCAL_PIN' : 'ACCOUNT_PASSWORD',
          'credential_enrolment_ref': 'record-qa',
          'recorded_at': _timestamp,
        };
        final auditId = await old.insert('reversal_audit', audit);
        await old.insert('reversal_audit_effects', {
          'audit_id': auditId,
          'table_name': 'inventory_movements',
          'row_id': 9,
        });
        final oldOutbox = (await old.query('sync_outbox')).single;
        final oldVersions = await old.query(
          'declared_need_versions',
          orderBy: 'version',
        );
        final oldAudit = (await old.query('reversal_audit')).single;
        final oldEffects = (await old.query('reversal_audit_effects')).single;
        await old.close();

        final upgraded = openDb(path);
        addTearDown(upgraded.close);
        final opened = await Future.wait([
          upgraded.database,
          upgraded.database,
        ]);
        expect(identical(opened.first, opened.last), isTrue);
        final db = opened.first;
        await db.rawQuery('PRAGMA journal_mode=WAL');
        expect(
          (await db.rawQuery('PRAGMA wal_checkpoint(TRUNCATE)')).single['busy'],
          0,
        );
        expect(await db.getVersion(), AppDatabase.schemaVersion);
        expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
        expect(await db.rawQuery('PRAGMA integrity_check'), [
          {'integrity_check': 'ok'},
        ]);
        final outgoing = (await db.query('sync_outbox')).single;
        expect(
          envelopeOf(OutboxEntry.fromRow(outgoing)),
          envelopeOf(OutboxEntry.fromRow(oldOutbox)),
        );
        expect(outgoing['attempts'], oldOutbox['attempts']);
        expect(outgoing['status'], oldOutbox['status']);
        expect((await db.query('reversal_audit')).single, oldAudit);
        expect((await db.query('reversal_audit_effects')).single, oldEffects);
        expect(await db.query('declared_need_versions', orderBy: 'version'), [
          {...oldVersions.first, 'valid_until': null, 'round_version': null},
          {
            ...oldVersions.last,
            'valid_until': from == 23 ? '2026-10-25' : null,
            'round_version': from == 23 ? 3 : 1,
          },
        ]);
        await expectLater(
          db.update('declared_need_versions', {'valid_until': '2026-10-28'}),
          throwsA(isA<DatabaseException>()),
        );
        await db.insert('reversal_audit', {
          ...audit,
          'reversal_ref': '33333333-3333-4333-8333-333333333333',
          'operation_id': 2,
          'actor_method': 'LOCAL_CONFIRMATION',
        });
      },
    );
  }
}
