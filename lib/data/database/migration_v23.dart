import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'database_constants.dart';

/// v23: añade vigencia (`valid_until`), versión de ronda (`round_version`),
/// la tabla `need_round_bindings`, y ajusta `sync_outbox` para soportar
/// `ROUND_STALE` (idempotente para equivalencia de esquema).
Future<void> upgradeNeedsValidityAndRounds(Database db) async {
  final needCols = (await db.rawQuery('PRAGMA table_info(declared_needs)'))
      .map((row) => row['name'] as String)
      .toSet();
  if (!needCols.contains('valid_until')) {
    await db.execute('ALTER TABLE declared_needs ADD COLUMN valid_until TEXT');
  }
  if (!needCols.contains('round_version')) {
    await db.execute(
      'ALTER TABLE declared_needs ADD COLUMN round_version INTEGER NOT NULL DEFAULT 1',
    );
  }

  await db.execute(dbNeedRoundBindingsTable);

  final outboxCols = (await db.rawQuery('PRAGMA table_info(sync_outbox)'))
      .map((row) => row['name'] as String)
      .toSet();
  if (outboxCols.contains('valid_until')) return;

  for (final table in ['declared_need_versions', 'sync_outbox']) {
    final objects = await db.rawQuery(
      "SELECT type, name FROM sqlite_master WHERE tbl_name = ? "
      "AND type IN ('trigger', 'index') AND sql IS NOT NULL",
      [table],
    );
    for (final object in objects) {
      final type = object['type'] == 'trigger' ? 'TRIGGER' : 'INDEX';
      final name = (object['name'] as String).replaceAll('"', '""');
      await db.execute('DROP $type "$name"');
    }
  }

  await db.execute(
    'ALTER TABLE declared_need_versions RENAME TO v23_declared_need_versions',
  );
  await db.execute('ALTER TABLE sync_outbox RENAME TO v23_sync_outbox');

  await db.execute(dbSyncOutboxTable);
  for (final stmt in dbSyncOutboxIndexesAndTriggers) {
    await db.execute(stmt);
  }
  await db.execute(dbDeclaredNeedVersionsTable);
  for (final stmt in dbDeclaredNeedVersionsTriggers) {
    await db.execute(stmt);
  }

  final outboxRows = await db.rawQuery('SELECT 1 FROM v23_sync_outbox LIMIT 1');
  if (outboxRows.isNotEmpty) {
    await db.execute('''
      INSERT INTO sync_outbox (
        id, operation_id, owner_binding_id, projection_type, action,
        campaign_ref, product_ref, base_unit, quantity_base,
        valid_until, round_version,
        predecessor_operation_id, predecessor_kind, reconciliation_reference,
        status, attempts, next_attempt_at, last_code,
        ack_reconciliation_reference, server_accepted_at,
        resolution_head_operation_id, resolution_head_kind, resolved_at,
        created_at, updated_at, acked_at
      )
      SELECT
        id, operation_id, owner_binding_id, projection_type, action,
        campaign_ref, product_ref, base_unit, quantity_base,
        NULL, NULL,
        predecessor_operation_id, predecessor_kind, reconciliation_reference,
        status, attempts, next_attempt_at, last_code,
        ack_reconciliation_reference, server_accepted_at,
        resolution_head_operation_id, resolution_head_kind, resolved_at,
        created_at, updated_at, acked_at
      FROM v23_sync_outbox
    ''');
  }

  final versionRows = await db.rawQuery(
    'SELECT 1 FROM v23_declared_need_versions LIMIT 1',
  );
  if (versionRows.isNotEmpty) {
    await db.execute(
      'INSERT INTO declared_need_versions SELECT * FROM v23_declared_need_versions',
    );
  }

  await db.execute('DROP TABLE v23_declared_need_versions');
  await db.execute('DROP TABLE v23_sync_outbox');
}
