import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'database_constants.dart';
import 'schema_v20.dart';

final dbDeclaredNeedVersionsTableV24 = dbDeclaredNeedVersionsTable.replaceFirst(
  'created_at TEXT NOT NULL,',
  'created_at TEXT NOT NULL, valid_until TEXT, '
      'round_version INTEGER CHECK(round_version >= 1),',
);

String allowLocalConfirmation(String statement) => statement.replaceAll(
  "'LOCAL_PIN','ACCOUNT_PASSWORD'",
  "'LOCAL_PIN','ACCOUNT_PASSWORD','LOCAL_CONFIRMATION'",
);

/// Conserva los métodos históricos y los datos exactos de la última versión
/// activa. Las versiones anteriores pueden compartir un ID de operación
/// reescrito antes del primer envío; ese ID no prueba su vigencia ni ronda.
Future<void> upgradeLocalConfirmationAndNeedHistory(Database db) async {
  final historyColumns = await db.rawQuery(
    'PRAGMA table_info(declared_need_versions)',
  );
  if (!historyColumns.any((column) => column['name'] == 'round_version')) {
    await db.execute(
      'ALTER TABLE declared_need_versions ADD COLUMN valid_until TEXT',
    );
    await db.execute(
      'ALTER TABLE declared_need_versions ADD COLUMN round_version INTEGER '
      'CHECK(round_version >= 1)',
    );
    await db.execute('DROP TRIGGER trg_declared_need_versions_no_update');
    await db.execute('''
      UPDATE declared_need_versions
      SET valid_until = (
        SELECT need.valid_until FROM declared_needs need
        WHERE need.id = declared_need_versions.declared_need_id
      ), round_version = (
        SELECT need.round_version FROM declared_needs need
        WHERE need.id = declared_need_versions.declared_need_id
      )
      WHERE status = 'ACTIVE' AND EXISTS (
        SELECT 1 FROM declared_needs need
        WHERE need.id = declared_need_versions.declared_need_id
          AND need.current_version = declared_need_versions.version
      )
    ''');
    await db.execute(dbDeclaredNeedVersionsTriggers.last);
  }

  // Renombra padres antes que hijos para que las claves foráneas sigan
  // apuntando a las tablas anteriores mientras se copian los datos.
  const tables = [
    'reversal_audit',
    'reversal_audit_effects',
    'late_operation_drafts',
    'lot_data_corrections',
    'lot_data_correction_lots',
  ];
  for (final table in tables) {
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
    await db.execute('ALTER TABLE $table RENAME TO v23_$table');
  }
  for (final statement in [
    ...dbReviewAuditSchema,
    ...dbInventoryAlertsSchema,
  ]) {
    await db.execute(allowLocalConfirmation(statement));
  }
  for (final table in tables) {
    final rows = await db.rawQuery('SELECT 1 FROM v23_$table LIMIT 1');
    if (rows.isNotEmpty) {
      await db.execute('INSERT INTO $table SELECT * FROM v23_$table');
    }
  }
  for (final table in tables.reversed) {
    await db.execute('DROP TABLE v23_$table');
  }
}
