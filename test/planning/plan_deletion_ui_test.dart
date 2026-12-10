import 'dart:io';

import 'package:agroquimicos/app/app.dart';
import 'package:agroquimicos/app/operation_mode_controller.dart';
import 'package:agroquimicos/data/agro_repository.dart';
import 'package:agroquimicos/data/database/app_database.dart';
import 'package:agroquimicos/domain/models.dart';
import 'package:agroquimicos/presentation/screens/farms/ind_c_chaco_detail_screen.dart';
import 'package:agroquimicos/presentation/screens/farms/ind_chacos_screen.dart';
import 'package:agroquimicos/presentation/screens/operations/operations_screen.dart';
import 'package:agroquimicos/presentation/screens/planning/planning_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../support/f04_app_access.dart';

void main() {
  sqfliteFfiInit();

  Future<void> settle(WidgetTester tester) async {
    for (var round = 0; round < 6; round++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
      for (var frame = 0; frame < 6; frame++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }
  }

  Future<
    ({
      Directory dir,
      AppDatabase database,
      AgroRepository repo,
      int personId,
      int farmId,
      int productId,
      int firstCampaignId,
      int secondCampaignId,
    })
  >
  seedFixture({bool twoCampaigns = false, bool withApplied = false}) async {
    final dir = await Directory.systemTemp.createTemp('agro_plan_del_ui_');
    final database = AppDatabase(
      factory: databaseFactoryFfi,
      path: p.join(dir.path, 'test.db'),
    );
    try {
      final repo = AgroRepository(database);
      final personId = await repo.addPerson(
        name: 'José',
        role: PersonRole.family,
      );
      final farmId = await repo.addFarm(
        ownerId: personId,
        name: 'Chaco Norte',
        areaM2: 100000,
      );
      final firstCampaignId = await repo.addCampaign(
        name: 'Verano 2026',
        start: DateTime.utc(2026, 1, 1, 12),
      );
      final productId = await repo.addProduct(name: 'Glifosato');
      final supplierId = await repo.addSupplier(name: 'Proveedor');
      await repo.confirmPurchase(
        PurchaseDraft(
          supplierId: supplierId,
          campaignId: firstCampaignId,
          purchaseDate: DateTime.utc(2026, 2, 1, 12),
          items: [
            PurchaseItemDraft(
              productId: productId,
              quantityBase: 200000,
              currency: CurrencyCode.bob,
              originalUnitPriceMinor: 1000,
              allocations: [
                AllocationDraft(personId: personId, quantityBase: 200000),
              ],
            ),
          ],
        ),
      );

      if (withApplied) {
        final appliedPlan = await repo.addPlanMulti(
          farmId: farmId,
          campaignId: firstCampaignId,
          areaM2: 50000,
          plannedDate: DateTime.utc(2026, 2, 10, 12),
          items: [PlanItemDraft(productId: productId, doseBasePerHa: 1000)],
        );
        await repo.confirmApplication(
          ApplicationDraft(
            personId: personId,
            farmId: farmId,
            campaignId: firstCampaignId,
            planId: appliedPlan,
            appliedAt: DateTime.utc(2026, 2, 15, 12),
            lines: [
              ApplicationLineDraft(productId: productId, quantityBase: 5000),
            ],
          ),
        );
      }

      var secondCampaignId = firstCampaignId;
      if (twoCampaigns) {
        await repo.addPlanMulti(
          farmId: farmId,
          campaignId: firstCampaignId,
          areaM2: 100000,
          plannedDate: DateTime.utc(2026, 3, 1, 12),
          items: [PlanItemDraft(productId: productId, doseBasePerHa: 1000)],
        );
        secondCampaignId = await repo.addCampaign(
          name: 'Invierno 2026',
          start: DateTime.utc(2026, 6, 1, 12),
        );
        await repo.activateCampaign(secondCampaignId, closeCurrent: true);
        await repo.addPlanMulti(
          farmId: farmId,
          campaignId: secondCampaignId,
          areaM2: 100000,
          plannedDate: DateTime.utc(2026, 7, 1, 12),
          items: [PlanItemDraft(productId: productId, doseBasePerHa: 2000)],
        );
      }
      return (
        dir: dir,
        database: database,
        repo: repo,
        personId: personId,
        farmId: farmId,
        productId: productId,
        firstCampaignId: firstCampaignId,
        secondCampaignId: secondCampaignId,
      );
    } catch (_) {
      await database.close();
      await dir.delete(recursive: true);
      rethrow;
    }
  }

  Future<void> disposeFixture(AppDatabase database, Directory dir) async {
    await database.close();
    if (await dir.exists()) {
      await dir.delete(recursive: true);
    }
  }

  testWidgets(
    'Planificación: confirma con chaco y fecha, cancelar conserva y borrar hasta el último actualiza la lista; aplicados no muestran menú',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(393, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final fx = (await tester.runAsync(() => seedFixture(withApplied: true)))!;
      addTearDown(() => disposeFixture(fx.database, fx.dir));
      final pendingId = (await tester.runAsync(
        () => fx.repo.addPlanMulti(
          farmId: fx.farmId,
          campaignId: fx.firstCampaignId,
          areaM2: 100000,
          plannedDate: DateTime.utc(2026, 4, 15, 12),
          items: [PlanItemDraft(productId: fx.productId, doseBasePerHa: 1000)],
        ),
      ))!;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            repositoryProvider.overrideWithValue(fx.repo),
            activatedInstallationForTests(),
            personalModeProvider.overrideWithValue(false),
          ],
          child: const MaterialApp(home: Scaffold(body: PlanningScreen())),
        ),
      );
      await settle(tester);

      // Ver planes aplicados también: el aplicado no tiene menú de borrado.
      await tester.tap(find.text('Mostrar planes aplicados'));
      await settle(tester);
      expect(find.byType(PopupMenuButton<String>), findsOneWidget);
      expect(find.byKey(Key('plan-menu-$pendingId')), findsOneWidget);

      await tester.tap(find.text('Mostrar planes aplicados'));
      await settle(tester);

      // Abrir menú -> Eliminar plan -> Cancelar.
      await tester.tap(find.byKey(Key('plan-menu-$pendingId')));
      await settle(tester);
      await tester.tap(find.text('Eliminar plan'));
      await settle(tester);
      expect(find.textContaining('Chaco Norte'), findsWidgets);
      expect(find.textContaining('15/04/2026'), findsWidgets);
      expect(find.textContaining('inventario'), findsOneWidget);
      await tester.tap(find.text('Cancelar'));
      await settle(tester);
      expect(find.byKey(Key('plan-$pendingId')), findsOneWidget);

      // Abrir menú -> Eliminar plan -> Confirmar.
      await tester.tap(find.byKey(Key('plan-menu-$pendingId')));
      await settle(tester);
      await tester.tap(find.text('Eliminar plan'));
      await settle(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Eliminar plan'));
      await settle(tester);

      expect(find.text('No hay planes pendientes.'), findsOneWidget);
      expect(await tester.runAsync(() => fx.repo.plans()), isEmpty);
      expect(await tester.runAsync(() => fx.repo.applications()), hasLength(1));
    },
  );

  testWidgets(
    'Planificación: al eliminar el último plan del campaignFilter activo se restablece a Todas sin error de Dropdown',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(393, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final fx = (await tester.runAsync(
        () => seedFixture(twoCampaigns: true),
      ))!;
      addTearDown(() => disposeFixture(fx.database, fx.dir));
      final allPlans = (await tester.runAsync(() => fx.repo.plans()))!;
      final firstCampaignPlanId =
          allPlans.firstWhere(
                (r) => r['campaign_id'] == fx.firstCampaignId,
              )['plan_id']!
              as int;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            repositoryProvider.overrideWithValue(fx.repo),
            activatedInstallationForTests(),
            personalModeProvider.overrideWithValue(false),
          ],
          child: const MaterialApp(home: Scaffold(body: PlanningScreen())),
        ),
      );
      await settle(tester);

      // Filtrar por Verano 2026.
      await tester.tap(find.byType(DropdownButtonFormField<int?>));
      await settle(tester);
      await tester.tap(find.text('Verano 2026').last);
      await settle(tester);

      expect(find.byType(ExpansionTile), findsOneWidget);
      expect(find.text('Invierno 2026 · 1 producto'), findsNothing);

      // Eliminar el único plan de Verano 2026.
      await tester.tap(find.byKey(Key('plan-menu-$firstCampaignPlanId')));
      await settle(tester);
      await tester.tap(find.text('Eliminar plan'));
      await settle(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Eliminar plan'));
      await settle(tester);

      expect(tester.takeException(), isNull);
      // El filtro volvió a «Todas» y muestra el plan de Invierno 2026.
      expect(find.text('Todas'), findsOneWidget);
      expect(find.text('Invierno 2026 · 1 producto'), findsOneWidget);
    },
  );

  testWidgets(
    'Detalle de chaco permite eliminar plan pendiente y actualiza Chacos al volver',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(900, 2600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final fx = (await tester.runAsync(() => seedFixture()))!;
      addTearDown(() => disposeFixture(fx.database, fx.dir));
      final planId = (await tester.runAsync(
        () => fx.repo.addPlanMulti(
          farmId: fx.farmId,
          campaignId: fx.firstCampaignId,
          areaM2: 100000,
          plannedDate: DateTime.utc(2026, 4, 25, 12),
          items: [PlanItemDraft(productId: fx.productId, doseBasePerHa: 1000)],
        ),
      ))!;

      final router = GoRouter(
        initialLocation: '/chacos',
        routes: [
          GoRoute(
            path: '/chacos',
            builder: (_, _) => const Scaffold(body: ChacosScreen()),
          ),
          GoRoute(
            path: '/chacos/:id',
            builder: (_, state) => Scaffold(
              body: IndCChacoDetailScreen(
                farmId: int.parse(state.pathParameters['id']!),
              ),
            ),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            repositoryProvider.overrideWithValue(fx.repo),
            activatedInstallationForTests(),
            personalModeProvider.overrideWithValue(false),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await settle(tester);

      expect(find.textContaining('1 plan por hacer'), findsOneWidget);

      await tester.tap(find.text('Chaco Norte'));
      await settle(tester);
      expect(find.text('PLAN POR HACER'), findsOneWidget);

      await tester.tap(find.byKey(Key('ind-chaco-plan-menu-$planId')));
      await settle(tester);
      await tester.tap(find.text('Eliminar plan'));
      await settle(tester);
      expect(find.textContaining('Chaco Norte'), findsWidgets);
      expect(find.textContaining('25/04/2026'), findsWidgets);
      await tester.tap(find.widgetWithText(FilledButton, 'Eliminar plan'));
      await settle(tester);

      expect(find.text('PLAN POR HACER'), findsNothing);
      expect(find.byKey(Key('ind-chaco-plan-menu-$planId')), findsNothing);
      expect(await tester.runAsync(() => fx.repo.plans()), isEmpty);

      router.pop();
      await settle(tester);
      expect(find.textContaining('1 plan por hacer'), findsNothing);
    },
  );

  testWidgets(
    'Actividad refresca planes al volver desde activity-open-plans tras eliminar en Planificación',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(900, 2600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final fx = (await tester.runAsync(() => seedFixture()))!;
      addTearDown(() => disposeFixture(fx.database, fx.dir));
      final planId = (await tester.runAsync(
        () => fx.repo.addPlanMulti(
          farmId: fx.farmId,
          campaignId: fx.firstCampaignId,
          areaM2: 100000,
          plannedDate: DateTime.utc(2026, 5, 1, 12),
          items: [PlanItemDraft(productId: fx.productId, doseBasePerHa: 1000)],
        ),
      ))!;

      final router = GoRouter(
        initialLocation: '/operaciones',
        routes: [
          GoRoute(
            path: '/operaciones',
            builder: (_, _) => const Scaffold(body: OperationsScreen()),
          ),
          GoRoute(
            path: '/planificacion',
            builder: (_, _) => const Scaffold(body: PlanningScreen()),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            repositoryProvider.overrideWithValue(fx.repo),
            activatedInstallationForTests(),
            personalModeProvider.overrideWithValue(false),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await settle(tester);

      expect(find.byKey(Key('activity-plan-$planId')), findsOneWidget);

      await tester.tap(find.byKey(const Key('activity-filter-plans')));
      await settle(tester);
      await tester.tap(find.byKey(const Key('activity-open-plans')));
      await settle(tester);

      await tester.tap(find.byKey(Key('plan-menu-$planId')));
      await settle(tester);
      await tester.tap(find.text('Eliminar plan'));
      await settle(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Eliminar plan'));
      await settle(tester);

      router.pop();
      await settle(tester);

      expect(find.byKey(Key('activity-plan-$planId')), findsNothing);
      expect(find.text('No hay planes pendientes.'), findsOneWidget);
    },
  );
}
