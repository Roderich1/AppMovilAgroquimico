import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<void> addProductPresentations(Database db) async {
  await db.execute('''
    CREATE TABLE IF NOT EXISTS product_presentations (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      product_id INTEGER NOT NULL REFERENCES products(id),
      label TEXT NOT NULL CHECK(length(trim(label)) > 0),
      content_base INTEGER NOT NULL
        CHECK(typeof(content_base) = 'integer' AND content_base > 0),
      is_default INTEGER NOT NULL DEFAULT 0 CHECK(is_default IN (0, 1)),
      is_active INTEGER NOT NULL DEFAULT 1 CHECK(is_active IN (0, 1)),
      created_at TEXT NOT NULL
    )
  ''');
  await db.execute('''
    CREATE INDEX IF NOT EXISTS idx_product_presentations_product
    ON product_presentations(product_id)
  ''');
  await db.execute('''
    CREATE UNIQUE INDEX IF NOT EXISTS idx_product_presentations_default
    ON product_presentations(product_id) WHERE is_default=1 AND is_active=1
  ''');
  final columns = (await db.rawQuery('PRAGMA table_info(purchase_items)'))
      .map((column) => column['name'])
      .toSet();
  // Las copias parciales antiguas pueden carecer de purchase_items.
  if (columns.isEmpty) return;
  const definitions = {
    'package_label': 'TEXT',
    'package_count': '''INTEGER
      CHECK(package_count IS NULL OR
        (typeof(package_count) = 'integer' AND package_count > 0))''',
    'package_content_base': '''INTEGER
      CHECK(package_content_base IS NULL OR
        (typeof(package_content_base) = 'integer' AND package_content_base > 0))''',
  };
  for (final entry in definitions.entries) {
    if (!columns.contains(entry.key)) {
      await db.execute(
        'ALTER TABLE purchase_items ADD COLUMN ${entry.key} ${entry.value}',
      );
    }
  }
}
