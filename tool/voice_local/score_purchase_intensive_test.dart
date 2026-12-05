import 'dart:convert';
import 'dart:io';

import 'package:agroquimicos/domain/models.dart';
import 'package:agroquimicos/voice_draft/catalog/voice_catalog.dart';
import 'package:agroquimicos/voice_draft/purchase/purchase_interpreter.dart';
import 'package:agroquimicos/voice_draft/purchase/voice_purchase_draft.dart';
import 'package:agroquimicos/voice_draft/text/units.dart';
import 'package:flutter_test/flutter_test.dart';

typedef Facts = (int, int, CatalogUnit, CurrencyCode, int);

const catalog = VoiceCatalog(
  products: [
    CatalogEntry(id: 10, name: 'Fosfito Claro', unit: CatalogUnit.liter),
    CatalogEntry(id: 20, name: 'Azufre Nube 80', unit: CatalogUnit.kilogram),
    CatalogEntry(id: 30, name: 'Potasio Valle', unit: CatalogUnit.liter),
  ],
);
const expected = <String, List<Facts>>{
  'e01': [(10, 3000, CatalogUnit.liter, CurrencyCode.bob, 2700)],
  'e02': [(20, 1250, CatalogUnit.kilogram, CurrencyCode.usd, 800)],
  'e03': [(30, 1500, CatalogUnit.liter, CurrencyCode.bob, 900)],
  'e04': [(10, 4000, CatalogUnit.liter, CurrencyCode.bob, 2100)],
  'e05': [
    (20, 2000, CatalogUnit.kilogram, CurrencyCode.bob, 400),
    (30, 500, CatalogUnit.liter, CurrencyCode.bob, 1200),
  ],
};

List<String> missing(VoicePurchaseLine? line, Facts e) {
  final quantity = line?.quantity.value;
  return [
    if (line?.product.isResolved != true || line?.product.value?.id != e.$1)
      'producto',
    if (line?.quantity.isResolved != true ||
        quantity == null ||
        quantity.unit.toBase(quantity.thousandths) != e.$2)
      'cantidad',
    if (quantity?.unit.family != e.$3) 'unidad',
    if (line?.currency.isResolved != true || line?.currency.value != e.$4)
      'moneda',
    if (line?.price.isResolved != true ||
        line?.price.value?.minorPerUnit != e.$5 ||
        line?.price.value?.perUnit != e.$3)
      'precio',
  ];
}

String stats(Iterable<num> observations) {
  final values = observations.toList()..sort();
  if (values.isEmpty) return '-';
  return [
    values[(values.length * .5).ceil() - 1],
    values[(values.length * .95).ceil() - 1],
  ].map((n) => n.toStringAsFixed(1)).join('/');
}

void main() {
  final pcPath = Platform.environment['AGRO_PURCHASE_INTENSIVE_PC'];
  final androidPath = Platform.environment['AGRO_PURCHASE_INTENSIVE_ANDROID'];
  test('compara exactitud por campo y tiempo en la reserva sintética', () {
    final data =
        jsonDecode(File(pcPath!).readAsStringSync()) as Map<String, dynamic>;
    final rows = (data['warm'] as List).cast<Map<String, dynamic>>();
    final groups = <String, List<Map<String, dynamic>>>{};
    for (final row in rows) {
      final audio = row['audio'] as String;
      groups.putIfAbsent(audio.split('-').first, () => []).add(row);
    }
    for (final group in groups.entries) {
      var complete = 0;
      var fields = 0;
      var totalFields = 0;
      var developmentCorrect = false;
      final errors = <String, List<String>>{};
      final interpreters = <int>[];
      for (final row in group.value) {
        final source = (row['audio'] as String).split('-').last;
        final facts = expected[source.substring(0, 3)]!;
        final clock = Stopwatch()..start();
        final result = interpretPurchase(
          row['text'] as String,
          VoicePurchaseDraft.start(catalog),
          catalog,
        );
        interpreters.add(clock.elapsedMicroseconds);
        final lines = result.draft.lines;
        final absent = [
          for (var i = 0; i < facts.length; i++)
            ...missing(
              i < lines.length ? lines[i] : null,
              facts[i],
            ).map((field) => '${i + 1}:$field'),
        ];
        final isDevelopment = source.startsWith('e02_');
        if (!isDevelopment) {
          totalFields += facts.length * 5;
          fields += facts.length * 5 - absent.length;
        }
        if (lines.length != facts.length) absent.add('asociación/líneas');
        if (isDevelopment) {
          developmentCorrect = absent.isEmpty;
        } else if (absent.isEmpty) {
          complete++;
        }
        if (absent.isNotEmpty) errors[source] = absent;
      }
      String measure(String key) =>
          stats(group.value.map((r) => r[key] as num));
      stdout.writeln(
        '${group.key} · reserva $complete/${group.value.length - 1} · campos $fields/$totalFields '
        '· desarrollo e02=${developmentCorrect ? 'completo' : 'pendiente'} '
        '· audio ${measure('audioMs')}/${measure('processedAudioMs')} ms '
        '· preparación ${measure('preprocessUs')} µs · inferencia ${measure('inferenceMs')} ms '
        '· interpretación ${stats(interpreters)} µs · ${jsonEncode(errors)}',
      );
    }
    final cold = data['cold'] as Map;
    stdout.writeln('Carga fría PC ${cold['loadMs']} ms');
    final profiles = groups.containsKey('catalogbase')
        ? ['catalogbase', 'catalogrot']
        : ['reference', 'raw', 'threads2', 'threads6', 'threads8', 'beam3'];
    expect(groups.keys, containsAll(profiles));
  }, skip: pcPath == null);

  test('resume tiempos y campos del motor Android con PCM sintético', () {
    const demo = VoiceCatalog(
      products: [
        CatalogEntry(id: 1, name: 'Calcio Marino', unit: CatalogUnit.liter),
      ],
    );
    const facts = (1, 3000, CatalogUnit.liter, CurrencyCode.bob, 1800);
    final rows = File(androidPath!)
        .readAsLinesSync()
        .where((line) => line.isNotEmpty)
        .map((line) => jsonDecode(line) as Map<String, dynamic>);
    final groups = <String, List<Map<String, dynamic>>>{};
    for (final row in rows) {
      groups.putIfAbsent("${row['label']}/${row['case']}", () => []).add(row);
    }
    for (final group in groups.entries) {
      final rows = group.value;
      String nums(String key) =>
          stats(rows.map((r) => r[key]).whereType<num>());
      final withSpeech =
          group.key.contains('whole_eval') || group.key.contains('low');
      final fields = [
        if (withSpeech)
          for (final r in rows)
            ...missing(
              interpretPurchase(
                r['syntheticText'] as String,
                VoicePurchaseDraft.start(demo),
                demo,
              ).draft.lines.singleOrNull,
              facts,
            ),
      ];
      stdout.writeln(
        '${group.key} n=${rows.length} · ${rows.first['effectiveBackend']} '
        '· hilo solicitado/efectivo ${rows.first['threadsRequested']}/${rows.first['threads']} '
        '· carga ${nums('loadMs')} ms · audio ${nums('processedAudioMs')} ms '
        '· prep ${nums('preprocessUs')} µs · inferencia ${nums('inferenceMs')} ms '
        '· primer texto ${nums('firstPreviewMs')} ms · espera ${nums('previewWaitMs')} ms '
        '· PSS ${nums('memoryPssKb')} kB · térmico ${nums('thermal')} '
        '· VAD ${rows.map((r) => r['vadOutcome']).toSet()} · pendientes $fields',
      );
    }
  }, skip: androidPath == null);
}
