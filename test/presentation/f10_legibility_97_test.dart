// #97 (RNF-08, A1-F): con la fuente al 100 % y al 130 %, en el ancho del POCO
// (392 dp) y en 360 dp, los títulos de «Sincronización» y «Nueva compra» y el
// nombre de la persona de una asignación se leen enteros: sin cortes dentro de
// una palabra ni puntos suspensivos. Las acciones siguen visibles y con su
// texto; no se reduce la escala.
//
// Se mide con Roboto, la fuente de Material en Android, versionada en
// test/fonts: con la fuente de prueba por defecto cada glifo es un cuadrado
// del tamaño de la letra y «Sincronización» no cabría en ninguna disposición.
import 'dart:io';

import 'package:agroquimicos/app/app.dart';
import 'package:agroquimicos/data/agro_repository.dart';
import 'package:agroquimicos/data/database/app_database.dart';
import 'package:agroquimicos/data/sync/sync_outbox_store.dart';
import 'package:agroquimicos/domain/models.dart';
import 'package:agroquimicos/presentation/screens/purchases/purchase_form_screen.dart';
import 'package:agroquimicos/presentation/screens/union/sync_status_screen.dart';
import 'package:agroquimicos/presentation/widgets/forms/adaptive_entity_picker.dart';
import 'package:agroquimicos/presentation/widgets/layout/common.dart';
import 'package:agroquimicos/services/sync/sync_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../support/f05_sync_fixtures.dart';
import '../support/purchase_form_driver.dart';

void main() {
  sqfliteFfiInit();

  const widths = [360.0, 392.0];
  const scales = [1.0, 1.3];

  setUpAll(() async {
    // Roboto versionada en test/fonts (Apache 2.0; ver NOTICE.md): la caché
    // del SDK en CI no garantiza `material_fonts` antes de las pruebas.
    final loader = FontLoader('Roboto');
    for (final name in ['regular', 'medium', 'bold']) {
      final bytes = File('test/fonts/roboto-$name.ttf').readAsBytesSync();
      loader.addFont(Future.value(ByteData.sublistView(bytes)));
    }
    await loader.load();
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 30; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  Widget scaled(double scale, Widget home) => MaterialApp(
    theme: ThemeData(fontFamily: 'Roboto', useMaterial3: true),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(scale)),
      child: child!,
    ),
    home: home,
  );

  /// El texto ocupa una sola línea (no se parte, ni dentro de una palabra) y
  /// no se trunca con puntos suspensivos.
  void expectWhole(WidgetTester tester, Finder text, String reason) {
    final paragraph = tester.renderObject<RenderParagraph>(text);
    final length = paragraph.text.toPlainText().length;
    final lines = {
      for (final box in paragraph.getBoxesForSelection(
        TextSelection(baseOffset: 0, extentOffset: length),
      ))
        box.top.round(),
    };
    expect(paragraph.didExceedMaxLines, isFalse, reason: '$reason: truncado');
    expect(lines, hasLength(1), reason: '$reason: partido en varias líneas');
  }

  /// Sin puntos suspensivos y sin partir ninguna palabra: un título grande o
  /// un nombre largo pueden ocupar dos líneas con la letra ampliada.
  void expectWordsWhole(WidgetTester tester, Finder text, String reason) {
    final paragraph = tester.renderObject<RenderParagraph>(text);
    final plain = paragraph.text.toPlainText();
    expect(paragraph.didExceedMaxLines, isFalse, reason: '$reason: truncado');
    for (final word in RegExp(r'\S+').allMatches(plain)) {
      final tops = {
        for (final box in paragraph.getBoxesForSelection(
          TextSelection(baseOffset: word.start, extentOffset: word.end),
        ))
          box.top.round(),
      };
      expect(
        tops,
        hasLength(1),
        reason: '$reason: «${word.group(0)}» partida en dos líneas',
      );
    }
  }

  void expectOnScreen(WidgetTester tester, Finder finder, double width) {
    final rect = tester.getRect(finder);
    expect(rect.left, greaterThanOrEqualTo(0));
    expect(rect.right, lessThanOrEqualTo(width));
  }

  testWidgets('PageFrame: si título y acción caben en una línea, la acción '
      'queda a la derecha', (tester) async {
    await tester.binding.setSurfaceSize(const Size(700, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      scaled(
        1.0,
        Scaffold(
          body: PageFrame(
            title: 'Sincronización',
            subtitle: 'Subtítulo',
            action: FilledButton(
              onPressed: () {},
              child: const Text('Sincronizar ahora'),
            ),
            child: const SizedBox(),
          ),
        ),
      ),
    );
    await tester.pump();
    final title = tester.getRect(find.text('Sincronización'));
    final action = tester.getRect(find.byType(FilledButton));
    expect(action.top, lessThan(title.bottom), reason: 'misma línea');
    expect(action.right, moreOrLessEquals(700 - 16, epsilon: 1));
  });

  for (final width in widths) {
    for (final scale in scales) {
      final label = '${width.toInt()} dp, fuente ${(scale * 100).round()} %';

      testWidgets('Envíos: título entero y «Enviar pendientes» '
          'visible ($label)', (tester) async {
        await tester.binding.setSurfaceSize(Size(width, 1400));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final seeded = (await tester.runAsync(
          () => seedSyncFixture(path: inMemoryDatabasePath),
        ))!;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              databaseProvider.overrideWithValue(seeded.database),
              syncOutboxStoreProvider.overrideWithValue(
                SyncOutboxStore(seeded.database),
              ),
            ],
            child: scaled(scale, const Scaffold(body: SyncStatusScreen())),
          ),
        );
        await settle(tester);
        expectWhole(tester, find.text('Envíos'), 'título');
        expectWhole(tester, find.text('Enviar pendientes'), 'acción');
        expectOnScreen(tester, find.text('Enviar pendientes'), width);
        await tester.runAsync(seeded.database.close);
      });

      testWidgets('Nueva compra: título entero, «Continuar» visible y '
          'el nombre de la asignación sin truncar ($label)', (tester) async {
        await tester.binding.setSurfaceSize(Size(width, 1400));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final repo = (await tester.runAsync(() async {
          final database = AppDatabase(
            factory: databaseFactoryFfi,
            path: inMemoryDatabasePath,
          );
          final repo = AgroRepository(database);
          await repo.addPerson(
            name: 'Titular F1 Mamani',
            role: PersonRole.family,
          );
          await repo.addPerson(name: 'Administrador', role: PersonRole.admin);
          await repo.addCampaign(
            name: 'Invierno 2026',
            start: DateTime.utc(2026, 1, 1),
          );
          await repo.addProduct(name: 'Glifosato');
          await repo.addSupplier(name: 'Chicho');
          return repo;
        }))!;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [repositoryProvider.overrideWithValue(repo)],
            child: scaled(scale, const PurchaseFormScreen()),
          ),
        );
        await settle(tester);
        // Rediseño: el título es la pregunta grande «¿Qué compró?».
        expectWordsWhole(tester, find.text('¿Qué compró?'), 'título');
        // Paso 1 de 2 (piloto X01): la acción fija es «Continuar».
        expectWhole(tester, find.text('Continuar'), 'acción');
        expectOnScreen(tester, find.text('Continuar'), width);

        // El selector de persona aparece al elegir «Una persona» (pilotos
        // X01/X02), en la hoja del producto.
        await openPurchaseLine(tester);
        await tester.ensureVisible(
          find.byKey(const Key('purchase-alloc-single-0')),
        );
        await tester.pump();
        await tester.tap(find.byKey(const Key('purchase-alloc-single-0')));
        await settle(tester);

        final person = find.byWidgetPredicate(
          (w) =>
              w is AdaptiveEntityPicker<Map<String, Object?>> &&
              w.label == 'Persona',
        );
        final picker = tester
            .widget<AdaptiveEntityPicker<Map<String, Object?>>>(person);
        picker.onChanged(
          picker.items.firstWhere((p) => p['name'] == 'Titular F1 Mamani'),
        );
        await settle(tester);
        expectWordsWhole(
          tester,
          find.descendant(of: person, matching: find.text('Titular F1 Mamani')),
          'persona',
        );
        await tester.runAsync(repo.appDatabase.close);
      });
    }
  }
}
