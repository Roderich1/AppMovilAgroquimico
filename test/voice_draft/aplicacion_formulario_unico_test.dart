import 'package:agroquimicos/app/app.dart';
import 'package:agroquimicos/data/database/app_database.dart';
import 'package:agroquimicos/domain/models.dart';
import 'package:agroquimicos/presentation/widgets/forms/adaptive_entity_picker.dart';
import 'package:agroquimicos/voice/port/local_speech_transcription_adapter.dart';
import 'package:agroquimicos/voice/voice_providers.dart';
import 'package:agroquimicos/presentation/screens/applications/application_form_screen.dart'
    show applicationPersonLabel;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../support/f04_mode_ui_harness.dart';
import '../voice/support/fake_speech_transcription_port.dart';

typedef Row = Map<String, Object?>;

/// «Nueva aplicación» con «Completar por voz» (F09, formulario único). Texto
/// inyectado sintético: prueba de integración, no de precisión.
void main() {
  sqfliteFfiInit();

  const full =
      'apliqué dos litros de Glifosato en el chaco titular en media hectárea';

  late FakeSpeechTranscriptionPort port;

  Future<AppDatabase> open(
    WidgetTester tester,
    String name,
    List<FakeTurn>? script, {
    bool stock = true,
    bool withPlan = false,
  }) async {
    await tester.binding.setSurfaceSize(const Size(800, 3000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final s = await activatedHousehold(tester, name);
    await tester.runAsync(() async {
      final h = s.household;
      if (stock) await h.buy(h.titular, 5000);
      await h.repo.addProduct(name: 'Bellator');
      if (withPlan) {
        await h.repo.addPlanMulti(
          farmId: h.titularFarm,
          campaignId: h.campaign,
          areaM2: 10000,
          items: [PlanItemDraft(productId: h.product, doseBasePerHa: 1500)],
        );
      }
    });
    if (script != null) {
      port = FakeSpeechTranscriptionPort(script: script, repeatLast: false);
    }
    final c = await pumpModeApp(
      tester,
      s.database,
      extraOverrides: [
        if (script != null) ...[
          speechPortFactoryProvider.overrideWith(
            (ref) =>
                () => port,
          ),
          wholeTurnPortFactoryProvider.overrideWith(
            (ref) =>
                () => port,
          ),
        ],
      ],
    );
    c.read(routerProvider).push('/aplicaciones/nueva');
    await waitFor(tester, find.byKey(const Key('aplicacion-completar-voz')));
    await settle(tester);
    return s.database;
  }

  Future<void> tapKey(WidgetTester tester, String key) async {
    await tester.ensureVisible(find.byKey(Key(key)));
    await tester.pump();
    await tester.tap(find.byKey(Key(key)));
    await settle(tester);
  }

  Finder picker(String label) => find.byWidgetPredicate(
    (w) => w is AdaptiveEntityPicker<Row> && w.label == label,
  );

  String? picked(WidgetTester tester, String label) => tester
      .widgetList<AdaptiveEntityPicker<Row>>(picker(label))
      .first
      .value?['name']
      ?.toString();

  Future<void> choose(WidgetTester tester, String label, String name) async {
    final w = tester.widgetList<AdaptiveEntityPicker<Row>>(picker(label)).first;
    w.onChanged(w.items.firstWhere((i) => w.labelOf(i) == name));
    await settle(tester);
  }

  String area(WidgetTester tester) => tester
      .widget<TextField>(find.byKey(const Key('application-area')))
      .controller!
      .text;

  bool enabled(WidgetTester tester, String key) =>
      tester.widget<ButtonStyleButton>(find.byKey(Key(key))).onPressed != null;

  Future<int> count(WidgetTester tester, AppDatabase db, String table) async =>
      (await tester.runAsync(() async => (await db.database).query(table)))!
          .length;

  Future<void> dictate(WidgetTester tester) async {
    await tapKey(tester, 'voz-hablar');
    await tapKey(tester, 'voz-terminar');
    // Las existencias del responsable se leen después de poner el chaco.
    await settle(tester);
    await settle(tester);
  }

  Future<void> openPanel(WidgetTester tester) async {
    await tapKey(tester, 'aplicacion-completar-voz');
    // El catálogo de la voz (con los planes pendientes) se lee al abrir.
    await settle(tester);
  }

  testWidgets('voz en una aplicación vacía: chaco, persona, área y la línea '
      'con sus existencias; nada cambia hasta confirmar y se registra una '
      'sola aplicación', (tester) async {
    final db = await open(tester, 'a-vacio', [
      const FakeTurn(segment: full, endsOnStop: true),
    ]);
    await openPanel(tester);
    await dictate(tester);
    expect(picked(tester, applicationPersonLabel), 'Titular');
    expect(picked(tester, 'Chaco'), 'Chaco titular');
    expect(area(tester), '0,5');
    expect(find.byKey(const Key('voz-marca-farm')), findsOneWidget);
    expect(find.byKey(const Key('aplicacion-lineas-paso2')), findsOneWidget);
    final movements = await count(tester, db, 'inventory_movements');
    await tapKey(tester, 'application-continue');
    expect(find.text('Glifosato'), findsWidgets);
    expect(find.text('2 L'), findsOneWidget);
    expect(find.byKey(const Key('voz-marca-quantity@1')), findsOneWidget);
    await tapKey(tester, 'application-continue');
    expect(await count(tester, db, 'applications'), 0);
    expect(await count(tester, db, 'inventory_movements'), movements);
    await tapKey(tester, 'application-confirm');
    await tester.pump(const Duration(milliseconds: 500));
    await settle(tester);
    expect(await count(tester, db, 'applications'), 1);
    expect(await count(tester, db, 'inventory_movements'), movements + 1);
  });

  testWidgets('la ruta normal pide Small con el perfil completo y usa la '
      'pista de aplicaciones en el canal nativo', (tester) async {
    const commands = MethodChannel(
      LocalSpeechTranscriptionAdapter.methodChannelName,
    );
    const events = MethodChannel(
      LocalSpeechTranscriptionAdapter.eventChannelName,
    );
    final messenger = tester.binding.defaultBinaryMessenger;
    final starts = <Map<Object?, Object?>>[];
    messenger.setMockMethodCallHandler(events, (_) async => null);
    messenger.setMockMethodCallHandler(commands, (call) async {
      switch (call.method) {
        case 'describe':
          return {
            'reviewAvailable': true,
            'reviewVariants': ['small'],
            'reviewModels': {'small': 'whisper-small-q5_1'},
          };
        case 'start':
          starts.add((call.arguments as Map).cast<Object?, Object?>());
      }
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(commands, null);
      messenger.setMockMethodCallHandler(events, null);
    });

    final db = await open(tester, 'a-turno-nativo-simulado', null);
    await openPanel(tester);
    await tapKey(tester, 'voz-hablar');
    final start = starts.single;
    expect(start['mode'], 'whole');
    expect(start['variant'], 'small');
    expect(start['beamSize'], 5);
    expect(start['wholeThreads'], 8);
    expect(start['previewIntervalMs'], 0);
    expect(start['wholeVad'], isTrue);
    expect(start['wholeCompactPauses'], isTrue);
    expect(start['wholeVulkan'], isFalse);
    expect(start['wholeCatalogHints'], isTrue);
    final hints = start['hints'] as String;
    expect(hints, startsWith('chaco, hectárea, hectáreas'));
    expect(hints, contains('por hectárea'));
    expect(hints, contains('Glifosato'));
    expect(hints, contains('Chaco titular'));
    expect(hints, isNot(contains('bolivianos')));
    expect(hints, isNot(contains('Proveedor')));
    expect(hints, isNot(contains('Hermana')));

    Future<void> native(Map<String, Object?> event) async {
      await messenger.handlePlatformMessage(
        events.name,
        const StandardMethodCodec().encodeSuccessEnvelope({
          'gen': start['gen'],
          ...event,
        }),
        (_) {},
      );
      await tester.pump();
    }

    await native({'type': 'stage', 'stage': 'listening'});
    await native({'type': 'partial', 'text': 'apliqué diez litros'});
    expect(area(tester), '');
    await tapKey(tester, 'voz-terminar');
    await native({
      'type': 'turnText',
      'outcome': 'ok',
      'text':
          'Apliqué 2 litros. De Glifosato en el chaco titular '
          'en media hectárea.',
    });
    await native({'type': 'ended', 'reason': 'stoppedByUser'});
    await settle(tester);
    expect(area(tester), '0,5');
    expect(picked(tester, 'Chaco'), 'Chaco titular');
    await tapKey(tester, 'application-continue');
    expect(find.text('2 L'), findsOneWidget);
    expect(await count(tester, db, 'applications'), 0);
  });

  testWidgets('producto sin existencias: la línea se muestra pero la voz no '
      'esquiva el aviso; no se registra nada', (tester) async {
    final db = await open(tester, 'a-sin-stock', [
      const FakeTurn(
        segment: 'apliqué un litro de Bellator en el chaco titular',
        endsOnStop: true,
      ),
    ]);
    await openPanel(tester);
    await dictate(tester);
    await tapKey(tester, 'application-continue');
    expect(find.text('Bellator'), findsWidgets);
    await tapKey(tester, 'application-continue');
    if (find.byKey(const Key('application-confirm')).evaluate().isNotEmpty) {
      await tapKey(tester, 'application-confirm');
    }
    expect(await count(tester, db, 'applications'), 0);
    expect(find.textContaining('No alcanza'), findsWidgets);
  });

  testWidgets('chaco de otra persona con una persona ya elegida: no se '
      'cambia solo (vaciaría la mezcla); se pregunta', (tester) async {
    await open(tester, 'a-otra-persona', [
      const FakeTurn(segment: full, endsOnStop: true),
    ]);
    await choose(tester, applicationPersonLabel, 'Hermana');
    await openPanel(tester);
    await dictate(tester);
    expect(picked(tester, applicationPersonLabel), 'Hermana');
    // Su único chaco ya estaba elegido (comportamiento del formulario).
    expect(picked(tester, 'Chaco'), 'Chaco hermana');
    expect(find.byKey(const Key('voz-revisar-farm')), findsOneWidget);
    expect(enabled(tester, 'application-continue'), isFalse);
    expect(find.byKey(const Key('voz-bloqueo-guardar')), findsOneWidget);
  });

  testWidgets('deshacer el dictado retira también la revisión del chaco '
      'ajeno que planteó; la persona y el chaco elegidos siguen', (
    tester,
  ) async {
    await open(tester, 'a-deshacer-revision', [
      const FakeTurn(segment: full, endsOnStop: true),
    ]);
    await choose(tester, applicationPersonLabel, 'Hermana');
    await openPanel(tester);
    await dictate(tester);
    expect(find.byKey(const Key('voz-revisar-farm')), findsOneWidget);
    expect(enabled(tester, 'application-continue'), isFalse);
    await tapKey(tester, 'voz-deshacer');
    expect(find.byKey(const Key('voz-revisar-farm')), findsNothing);
    expect(find.byKey(const Key('voz-bloqueo-guardar')), findsNothing);
    expect(enabled(tester, 'application-continue'), isTrue);
    expect(picked(tester, applicationPersonLabel), 'Hermana');
    expect(picked(tester, 'Chaco'), 'Chaco hermana');
  });

  testWidgets('pedir un plan por voz ofrece los planes pendientes y abre el '
      'recorrido de siempre «Aplicar este plan»', (tester) async {
    await open(tester, 'a-plan', [
      const FakeTurn(
        segment: 'aplicar la planificación del chaco titular',
        endsOnStop: true,
      ),
    ], withPlan: true);
    await openPanel(tester);
    await dictate(tester);
    expect(find.byKey(const Key('voz-revisar-plan')), findsOneWidget);
    await tapKey(tester, 'voz-opcion-plan-0');
    // La frase también puso el chaco: hay cambios, así que se confirma.
    expect(find.text('Abrir el plan'), findsOneWidget);
    await tester.tap(find.text('Abrir el plan'));
    await tester.pump(const Duration(milliseconds: 500));
    await settle(tester);
    expect(find.byKey(const Key('application-plan-farm')), findsOneWidget);
  });

  testWidgets('cancelar el dictado: el resultado tardío no cambia la '
      'aplicación', (tester) async {
    await open(tester, 'a-cancelar', [
      const FakeTurn(segment: full, delay: Duration(seconds: 2)),
    ]);
    await openPanel(tester);
    await tester.tap(find.byKey(const Key('voz-hablar')));
    await tester.pump();
    await tapKey(tester, 'voz-cancelar-dictado');
    await tester.pump(const Duration(seconds: 3));
    await settle(tester);
    expect(picked(tester, 'Chaco'), isNull);
    expect(area(tester), '');
  });
}
