// E-10: el detalle del producto lista los movimientos reales de
// `inventory_movements` con fecha, tipo en palabras, persona y cantidad con
// signo; lotes y valor físico quedan plegados; «Comprometido» y «Libre
// proyectado» pasan a «Reservado por planes» y «Quedará libre». Las lecturas
// se hacen una vez al abrir (B-15).
//
// Fixture (Glifosato en L; instantes a mediodía UTC: el día local coincide
// con el día UTC en cualquier zona entre UTC−11 y UTC+11, Bolivia incluida):
//   05/01 Ana compra 10 L a Agro Sur.      10/01 Ana aplica 3 L en Chaco Ana.
//   06/01 Ana compra 3 L a Agro Norte.
//   15/01 Ana pasa 2 L a Beto; se revierte.
//   17/01 Ana aplica 1 L; se revierte.
//   19/01 Beto compra 4 L a Agro Norte; se revierte.
//   21/01 Ana aplica 8 L: 7 L del lote del 05/01 y 1 L del lote del 06/01
//   (dos movimientos, una sola fila en el historial).
//   Las reversiones se fechan al revertir (ahora): van primero.
import 'package:agroquimicos/app/app.dart';
import 'package:agroquimicos/data/agro_repository.dart';
import 'package:agroquimicos/data/database/app_database.dart';
import 'package:agroquimicos/domain/models.dart';
import 'package:agroquimicos/presentation/screens/inventory/inventory_detail_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../support/f04_app_access.dart';
import '../support/f04_mode_fixtures.dart';

void main() {
  sqfliteFfiInit();

  late AppDatabase database;
  late AgroRepository repo;
  late int ana, beto, glifosato, farmAna;

  DateTime day(int d) => DateTime.utc(2026, 1, d, 12);

  Future<int> buy(int person, int supplier, int qty, int d) =>
      repo.confirmPurchase(
        PurchaseDraft(
          supplierId: supplier,
          campaignId: 1,
          purchaseDate: day(d),
          items: [
            PurchaseItemDraft(
              productId: glifosato,
              quantityBase: qty,
              currency: CurrencyCode.bob,
              originalUnitPriceMinor: 10000,
              allocations: [
                AllocationDraft(personId: person, quantityBase: qty),
              ],
            ),
          ],
        ),
      );

  Future<int> apply(int qty, int d) => repo.confirmApplication(
    ApplicationDraft(
      personId: ana,
      farmId: farmAna,
      campaignId: 1,
      appliedAt: day(d),
      lines: [ApplicationLineDraft(productId: glifosato, quantityBase: qty)],
    ),
  );

  /// Sólo la compra y la primera aplicación.
  Future<void> seedBasic() async {
    repo = AgroRepository(database);
    ana = await repo.addPerson(name: 'Ana', role: PersonRole.family);
    beto = await repo.addPerson(name: 'Beto', role: PersonRole.family);
    final sur = await repo.addSupplier(name: 'Agro Sur');
    await repo.addCampaign(name: 'Verano', start: DateTime.utc(2026, 1, 1));
    glifosato = await repo.addProduct(name: 'Glifosato');
    farmAna = await repo.addFarm(
      ownerId: ana,
      name: 'Chaco Ana',
      areaM2: 10000,
    );
    await buy(ana, sur, 10000, 5);
    await apply(3000, 10);
  }

  /// Además: segunda compra, pase y su reversión, aplicación revertida,
  /// compra revertida y una aplicación que consume de dos lotes.
  Future<void> seedAll() async {
    await seedBasic();
    final norte = await repo.addSupplier(name: 'Agro Norte');
    await buy(ana, norte, 3000, 6);
    final t1 = await repo.transferProductsFifo(
      fromPersonId: ana,
      toPersonId: beto,
      items: [TransferItemDraft(productId: glifosato, quantityBase: 2000)],
      date: day(15),
    );
    await repo.reverseTransferUnauditedForTesting(t1, reason: 'Equivocado');
    final a2 = await apply(1000, 17);
    await repo.reverseApplicationUnauditedForTesting(a2, reason: 'Error');
    final c2 = await buy(beto, norte, 4000, 19);
    await repo.reversePurchaseUnauditedForTesting(c2, reason: 'Devuelta');
    await apply(8000, 21);
  }

  group('repositorio', () {
    setUp(() async {
      database = openDb(inMemoryDatabasePath);
      await seedAll();
    });

    test('productMovements: del más reciente al más antiguo, con chaco, '
        'contraparte y proveedor según la referencia; una aplicación sobre '
        'dos lotes es una fila', () async {
      final rows = await repo.productMovements(glifosato);
      // 13 movimientos guardados (la aplicación del 21/01 son dos), 12 filas.
      expect(
        (await (await database.database).rawQuery(
          'SELECT COUNT(*) n FROM inventory_movements WHERE product_id=?',
          [glifosato],
        )).single['n'],
        13,
      );
      expect(rows, hasLength(12));
      final view = [
        for (final r in rows)
          (
            r['type'],
            r['owner_name'],
            r['quantity_signed'],
            r['farm_name'],
            r['counterpart_name'],
            r['supplier_name'],
          ),
      ];
      expect(view.take(5), [
        ('PURCHASE_REVERSAL', 'Beto', -4000, null, null, 'Agro Norte'),
        ('APPLICATION_REVERSAL', 'Ana', 1000, 'Chaco Ana', null, null),
        ('TRANSFER_REVERSAL_OUT', 'Beto', -2000, null, 'Ana', null),
        ('TRANSFER_REVERSAL_IN', 'Ana', 2000, null, 'Beto', null),
        ('APPLICATION_OUT', 'Ana', -8000, 'Chaco Ana', null, null),
      ]);
      expect(view.skip(5).toList(), [
        ('PURCHASE_IN', 'Beto', 4000, null, null, 'Agro Norte'),
        ('APPLICATION_OUT', 'Ana', -1000, 'Chaco Ana', null, null),
        ('TRANSFER_IN', 'Beto', 2000, null, 'Ana', null),
        ('TRANSFER_OUT', 'Ana', -2000, null, 'Beto', null),
        ('APPLICATION_OUT', 'Ana', -3000, 'Chaco Ana', null, null),
        ('PURCHASE_IN', 'Ana', 3000, null, null, 'Agro Norte'),
        ('PURCHASE_IN', 'Ana', 10000, null, null, 'Agro Sur'),
      ]);
      expect(rows.map((r) => r['movement_date']).skip(4), [
        '2026-01-21T12:00:00.000Z',
        '2026-01-19T12:00:00.000Z',
        '2026-01-17T12:00:00.000Z',
        '2026-01-15T12:00:00.000Z',
        '2026-01-15T12:00:00.000Z',
        '2026-01-10T12:00:00.000Z',
        '2026-01-06T12:00:00.000Z',
        '2026-01-05T12:00:00.000Z',
      ]);
      expect(await repo.productMovements(glifosato, limit: 3), hasLength(3));
      // Filtros aplicados antes del LIMIT: cada categoría conserva sus
      // reversiones.
      final purchases = await repo.productMovements(
        glifosato,
        limit: 2,
        filter: ProductMovementFilter.purchases,
      );
      expect(purchases.map((r) => r['type']).toList(), [
        'PURCHASE_REVERSAL',
        'PURCHASE_IN',
      ]);
      final applications = await repo.productMovements(
        glifosato,
        limit: 2,
        filter: ProductMovementFilter.applications,
      );
      expect(applications.map((r) => r['type']).toList(), [
        'APPLICATION_REVERSAL',
        'APPLICATION_OUT',
      ]);
      final transfers = await repo.productMovements(
        glifosato,
        limit: 10,
        filter: ProductMovementFilter.transfers,
      );
      expect(transfers.map((r) => r['type']).toList(), [
        'TRANSFER_REVERSAL_OUT',
        'TRANSFER_REVERSAL_IN',
        'TRANSFER_IN',
        'TRANSFER_OUT',
      ]);
      // Otro producto no se mezcla.
      final otro = await repo.addProduct(name: 'Otro');
      expect(await repo.productMovements(otro), isEmpty);
    });

    test('consultar no escribe', () async {
      final db = await database.database;
      final before = await dumpTables(db);
      await repo.productMovements(glifosato);
      expect(await dumpTables(db), before);
    });
  });

  group('pantalla', () {
    Future<void> settle(WidgetTester tester) async {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      for (var frame = 0; frame < 8; frame++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    Future<void> waitFor(WidgetTester tester, Finder finder) async {
      for (var round = 0; round < 60; round++) {
        if (finder.evaluate().isNotEmpty) return;
        await settle(tester);
      }
    }

    Future<void> mount(
      WidgetTester tester,
      Future<void> Function() seed,
    ) async {
      await tester.runAsync(() async {
        database = AppDatabase(
          factory: databaseFactoryFfi,
          path: inMemoryDatabasePath,
        );
        await seed();
      });
      addTearDown(database.close);
      tester.view.physicalSize = const Size(900, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            repositoryProvider.overrideWithValue(repo),
            activatedInstallationForTests(),
          ],
          child: MaterialApp(
            home: Scaffold(body: InventoryDetailScreen(productId: glifosato)),
          ),
        ),
      );
      await waitFor(tester, find.byKey(const Key('inventory-totals')));
    }

    testWidgets('con una compra y una aplicación, las pestañas Resumen, '
        'Movimientos y Lotes separan cada vista', (tester) async {
      await mount(tester, seedBasic);
      // En Resumen no hay planes; las cifras netas están visibles de entrada.
      expect(find.byKey(const Key('inventory-plans')), findsNothing);
      expect(find.text('Quedarán'), findsNothing);
      expect(find.text('Reservado por planes'), findsNothing);
      expect(find.text('Comprometido'), findsNothing);
      expect(find.text('Libre proyectado'), findsNothing);
      expect(find.byKey(const Key('inventory-lot-0')), findsNothing);

      // Pestaña «Movimientos».
      await tester.tap(find.byKey(const Key('inventory-tab-movements')));
      await waitFor(tester, find.byKey(const Key('inventory-movements')));
      await settle(tester);
      final list = find.byKey(const Key('inventory-movements'));
      expect(
        find.descendant(of: list, matching: find.byType(ListTile)),
        findsNWidgets(2),
      );
      final tiles = tester
          .widgetList<ListTile>(
            find.descendant(of: list, matching: find.byType(ListTile)),
          )
          .toList();
      expect((tiles[0].title! as Text).data, 'Aplicación en Chaco Ana');
      expect((tiles[0].subtitle! as Text).data, '10/01/2026 · Ana');
      expect((tiles[0].trailing! as Text).data, '-3 L');
      expect((tiles[1].title! as Text).data, 'Compra');
      expect((tiles[1].subtitle! as Text).data, '05/01/2026 · Ana · Agro Sur');
      expect((tiles[1].trailing! as Text).data, '+10 L');

      // Pestaña «Lotes».
      await tester.tap(find.byKey(const Key('inventory-tab-lots')));
      await waitFor(tester, find.byKey(const Key('inventory-lots')));
      await settle(tester);
      Finder inLot(String text) => find.descendant(
        of: find.byKey(const Key('inventory-lot-0')),
        matching: find.text(text),
      );
      expect(inLot('Ana'), findsOneWidget);
      expect(inLot('7 L'), findsOneWidget);
      expect(find.textContaining('Lote #'), findsNothing);
    });

    testWidgets('todos los tipos en palabras, filtros antes de paginar y '
        '«Ver más» cuando hay más de veinte', (tester) async {
      await mount(tester, () async {
        await seedAll();
        // Doce aplicaciones más: 24 filas en total.
        for (var i = 0; i < 12; i++) {
          await apply(100, 21 + (i % 10));
        }
      });
      await tester.tap(find.byKey(const Key('inventory-tab-movements')));
      await waitFor(tester, find.byKey(const Key('inventory-movements')));
      await settle(tester);
      final list = find.byKey(const Key('inventory-movements'));
      Iterable<String> titles() => tester
          .widgetList<ListTile>(
            find.descendant(of: list, matching: find.byType(ListTile)),
          )
          .map((t) => (t.title! as Text).data!);
      expect(titles(), hasLength(20));
      expect(find.byKey(const Key('inventory-history-more')), findsOneWidget);
      await tester.ensureVisible(
        find.byKey(const Key('inventory-history-more')),
      );
      await tester.tap(find.byKey(const Key('inventory-history-more')));
      await settle(tester);
      expect(titles(), hasLength(24));
      expect(find.byKey(const Key('inventory-history-more')), findsNothing);
      expect(
        titles().toSet(),
        containsAll([
          'Compra',
          'Compra revertida',
          'Aplicación en Chaco Ana',
          'Aplicación revertida en Chaco Ana',
          'Pase a Beto',
          'Recibido de Ana',
          'Pase revertido: vuelve de Beto',
          'Pase revertido: devuelto a Ana',
        ]),
      );

      // Filtrar «Compras» consulta antes de paginar: aunque las 20 filas más
      // recientes incluyan aplicaciones posteriores, «Compras» trae todas las
      // compras de la base (incluidas las antiguas que habían quedado en la
      // segunda página de «Todo») y conserva las reversiones.
      await tester.tap(
        find.byKey(const Key('inventory-movements-filter-purchases')),
      );
      await settle(tester);
      expect(titles().toList(), [
        'Compra revertida',
        'Compra',
        'Compra',
        'Compra',
      ]);

      // «Lotes › Todos» incluye el lote agotado con la etiqueta «Agotado»,
      // mientras que la compra revertida no aparece como lote.
      await tester.tap(find.byKey(const Key('inventory-tab-lots')));
      await waitFor(tester, find.byKey(const Key('inventory-lots')));
      await settle(tester);
      expect(find.text('Agotado'), findsNothing);
      await tester.tap(find.byKey(const Key('inventory-lots-filter-all')));
      await tester.pump();
      await waitFor(tester, find.text('Agotado'));
      expect(find.text('Agotado'), findsOneWidget);
      expect(find.text('0 L'), findsOneWidget);
    });

    testWidgets('Ver más añade la siguiente página de lotes', (tester) async {
      await mount(tester, () async {
        await seedBasic();
        final supplier = await repo.addSupplier(name: 'Agro paginado');
        for (var i = 0; i < 21; i++) {
          await buy(ana, supplier, 1000, 25);
        }
      });
      await tester.tap(find.byKey(const Key('inventory-tab-lots')));
      final more = find.byKey(const Key('inventory-lots-more'));
      await waitFor(tester, more);
      expect(find.byKey(const Key('inventory-lot-19')), findsOneWidget);
      expect(find.byKey(const Key('inventory-lot-20')), findsNothing);
      await tester.ensureVisible(more);
      await tester.pump();
      await tester.tap(more);
      await waitFor(tester, find.byKey(const Key('inventory-lot-21')));
      expect(find.byKey(const Key('inventory-lot-0')), findsOneWidget);
      expect(more, findsNothing);
    });
  });
}
