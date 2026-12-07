import 'dart:io';

import 'package:agroquimicos/data/agro_repository.dart';
import 'package:agroquimicos/data/backup/backup_encryption.dart';
import 'package:agroquimicos/data/backup/backup_service.dart';
import 'package:agroquimicos/data/database/app_database.dart';
import 'package:agroquimicos/data/database/create_schema_v20.dart';
import 'package:agroquimicos/domain/catalogs/product_presentation.dart';
import 'package:agroquimicos/domain/models.dart';
import 'package:agroquimicos/domain/money.dart';
import 'package:agroquimicos/domain/quantity_units.dart';
import 'package:agroquimicos/domain/sync/sync_types.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  test('captura exacta y formatos por familia', () {
    expect(QuantityUnit.liter.parse('1,25').base, 1250);
    expect(QuantityUnit.milliliter.parse('250').base, 250);
    expect(QuantityUnit.cubicCentimeter.parse('250,5').isValid, isFalse);
    expect(
      QuantityUnit.gram.parse('9.223.372.036.854.775.807').base,
      9223372036854775807,
    );
    expect(QuantityUnit.compatible('KG'), [
      QuantityUnit.kilogram,
      QuantityUnit.gram,
    ]);
    expect(formatQuantity(250, 'L'), '250 mL');
    expect(formatQuantity(300, 'KG'), '300 g');
    expect(formatQuantity(1500, 'L'), '1,5 L');
    expect(formatQuantity(-1500, 'L'), '-1,5 L');
    expect(packageQuantity(9223372036854775807, 2), isNull);
  });

  test('v24 real restaura y migra con esquema idéntico al de instalación nueva', () async {
    final folder = await Directory.systemTemp.createTemp('agro_v25_');
    addTearDown(() => folder.delete(recursive: true));
    String path(String file) => p.join(folder.path, file);
    final legacy = await databaseFactoryFfi.openDatabase(
      path('old.db'),
      options: OpenDatabaseOptions(
        version: 24,
        onCreate: (db, _) async {
          await createSchemaV20(
            db,
            voiceEvidenceSchema: AppDatabase.voiceEvidenceSchema,
            localConfirmationAndNeedHistory: true,
          );
          for (final field in ['server_note_at', 'clarification_reply']) {
            await db.execute(
              'ALTER TABLE product_identification_requests ADD COLUMN $field TEXT',
            );
          }
        },
      ),
    );
    final product = await legacy.insert('products', {
      'name': 'Glifosato',
      'unit': 'L',
      'base_unit': 'ML',
    });
    final campaign = await legacy.insert('campaigns', {
      'name': 'Temporada',
      'start_date': '2026-01-01',
    });
    final supplier = await legacy.insert('suppliers', {'name': 'Proveedor'});
    final purchase = await legacy.insert('purchases', {
      'supplier_id': supplier,
      'campaign_id': campaign,
      'purchase_date': '2026-01-12',
      'total_bob_minor': 123,
      'status': 'CONFIRMED',
    });
    await legacy.insert('purchase_items', {
      'product_id': product,
      'purchase_id': purchase,
      'quantity_base': 321,
      'currency_code': 'BOB',
      'original_unit_price_minor': 383,
      'converted_unit_price_bob_minor': 383,
      'original_subtotal_minor': 123,
      'subtotal_bob_minor': 123,
    });
    await legacy.close();

    final fresh = AppDatabase(
      factory: databaseFactoryFfi,
      path: path('fresh.db'),
    );
    addTearDown(fresh.close);
    final reference = await fresh.database;
    final schema = await reference.rawQuery(
      'SELECT type,name,tbl_name,sql FROM sqlite_master ORDER BY type,name',
    );
    final backup = BackupService(
      fresh,
      invoicesDir: () async => Directory(path('invoices')),
    );
    expect((await backup.validate(path('old.db'))).schemaVersion, 24);
    await backup.restore(path('old.db'));
    final migrated = await fresh.database;
    expect(
      await migrated.rawQuery(
        'SELECT type,name,tbl_name,sql FROM sqlite_master ORDER BY type,name',
      ),
      schema,
    );
    expect(await migrated.query('product_presentations'), isEmpty);
    final item = (await migrated.query('purchase_items')).single;
    expect(item['quantity_base'], 321);
    expect(item['subtotal_bob_minor'], 123);
    expect(item['package_label'], isNull);
    expect(item['package_count'], isNull);
    expect(item['package_content_base'], isNull);
    expect(await migrated.rawQuery('PRAGMA foreign_key_check'), isEmpty);
  });

  test('compra por envase conserva cantidad, costo PEPS y factura tras respaldo cifrado', () async {
    final folder = await Directory.systemTemp.createTemp('agro_pack_backup_');
    addTearDown(() => folder.delete(recursive: true));
    String path(String file) => p.join(folder.path, file);
    final source = AppDatabase(
      factory: databaseFactoryFfi,
      path: path('source.db'),
    );
    final destination = AppDatabase(
      factory: databaseFactoryFfi,
      path: path('destination.db'),
    );
    addTearDown(source.close);
    addTearDown(destination.close);
    final repo = AgroRepository(source);
    final person = await repo.addPerson(
      name: 'Familia',
      role: PersonRole.family,
    );
    final campaign = await repo.addCampaign(
      name: 'Temporada',
      start: DateTime.utc(2026),
    );
    final supplier = await repo.addSupplier(name: 'Proveedor');
    final product = await repo.addProduct(name: 'Urea', unit: 'KG');
    const content = PackageContent('Bolsa 40 kg', 40000, BaseUnit.g);
    await repo.saveProductPresentation(
      productId: product,
      content: content,
      isDefault: true,
    );
    await expectLater(
      repo.saveProductPresentation(
        productId: product,
        content: const PackageContent('Bidón', 20000, BaseUnit.ml),
      ),
      throwsA(isA<BusinessRuleException>()),
    );
    final pack = PurchasedPackage(
      content: content,
      count: 3,
      originalSubtotalMinor: 22000,
    );
    await repo.confirmPurchase(
      PurchaseDraft(
        supplierId: supplier,
        campaignId: campaign,
        purchaseDate: DateTime.utc(2026, 1, 12),
        items: [
          PurchaseItemDraft(
            productId: product,
            package: pack,
            quantityBase: 120000,
            currency: CurrencyCode.bob,
            originalUnitPriceMinor: 183,
            allocations: [
              AllocationDraft(personId: person, quantityBase: 120000),
            ],
          ),
        ],
      ),
    );
    final from = BackupService(
      source,
      invoicesDir: () async => Directory(path('invoices')),
    );
    final to = BackupService(
      destination,
      invoicesDir: () async => Directory(path('restored-invoices')),
    );
    final key = BackupRecoveryKey.generate();
    const cipher = BackupEncryption();
    final encrypted = File(path('private.encrypted'));
    await from.withPrivateContainer(
      (plain, _) => cipher.encryptFile(plain, encrypted, key),
    );
    final decrypted = File(path('private.agrobackup'));
    await cipher.decryptFile(
      encrypted,
      decrypted,
      keyFor: (_) async => key,
      maxPlaintextBytes: 4000000,
    );
    await to.restore(decrypted.path);

    final restored = await destination.database;
    final row = (await restored.query('product_presentations')).single;
    expect(row['label'], 'Bolsa 40 kg');
    expect(row['is_default'], 1);
    final item = (await restored.query('purchase_items')).single;
    expect(item['quantity_base'], 120000);
    expect(item['subtotal_bob_minor'], 22000);
    expect(item['package_count'], 3);
    expect(item['package_content_base'], 40000);
    final lot = (await restored.query('inventory_lots')).single;
    expect(lot['unit_cost_bob_minor_per_major_unit'], 183);
    expect(await restored.rawQuery('PRAGMA foreign_key_check'), isEmpty);
  });
}
