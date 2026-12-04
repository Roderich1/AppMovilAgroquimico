import 'dart:convert';
import 'dart:io';

import 'package:agroquimicos/domain/models.dart';
import 'package:agroquimicos/voice_draft/catalog/voice_catalog.dart';
import 'package:agroquimicos/voice_draft/purchase/purchase_interpreter.dart';
import 'package:agroquimicos/voice_draft/purchase/voice_purchase_draft.dart';
import 'package:agroquimicos/voice_draft/text/units.dart';
import 'package:flutter_test/flutter_test.dart';

typedef Expected = ({
  int product,
  int base,
  CatalogUnit unit,
  CurrencyCode currency,
  int price,
});

const catalog = VoiceCatalog(
  products: [
    CatalogEntry(id: 1, name: 'Calcio Marino', unit: CatalogUnit.liter),
    CatalogEntry(id: 2, name: 'Azufre Dorado', unit: CatalogUnit.kilogram),
    CatalogEntry(id: 3, name: 'Sulfato Verde', unit: CatalogUnit.kilogram),
  ],
);
const previousCatalog = VoiceCatalog(
  products: [CatalogEntry(id: 1, name: 'Boro Foliar', unit: CatalogUnit.liter)],
);

const expected = <String, Expected>{
  'a01': (
    product: 1,
    base: 3000,
    unit: CatalogUnit.liter,
    currency: CurrencyCode.bob,
    price: 1800,
  ),
  'a02': (
    product: 2,
    base: 2500,
    unit: CatalogUnit.kilogram,
    currency: CurrencyCode.bob,
    price: 800,
  ),
  'a03': (
    product: 3,
    base: 5000,
    unit: CatalogUnit.kilogram,
    currency: CurrencyCode.bob,
    price: 1500,
  ),
  'a04': (
    product: 1,
    base: 1500,
    unit: CatalogUnit.liter,
    currency: CurrencyCode.usd,
    price: 600,
  ),
  'a05': (
    product: 2,
    base: 4000,
    unit: CatalogUnit.kilogram,
    currency: CurrencyCode.bob,
    price: 700,
  ),
  'a06': (
    product: 3,
    base: 500,
    unit: CatalogUnit.kilogram,
    currency: CurrencyCode.bob,
    price: 3000,
  ),
};
const previous = (
  product: 1,
  base: 2000,
  unit: CatalogUnit.liter,
  currency: CurrencyCode.bob,
  price: 1200,
);

Map<String, bool> compare(VoicePurchaseLine? line, Expected e) {
  final quantity = line?.quantity.value;
  return {
    'producto':
        line?.product.isResolved == true &&
        line?.product.value?.id == e.product,
    'cantidad':
        quantity != null &&
        line?.quantity.isResolved == true &&
        quantity.unit.toBase(quantity.thousandths) == e.base,
    'unidad': quantity?.unit.family == e.unit,
    'moneda':
        line?.currency.isResolved == true && line?.currency.value == e.currency,
    'precio':
        line?.price.isResolved == true &&
        line?.price.value?.perUnit == e.unit &&
        line?.price.value?.minorPerUnit == e.price,
  };
}

List<Map<String, dynamic>> readRows(String path) =>
    (jsonDecode(File(path).readAsStringSync()) as List)
        .cast<Map<String, dynamic>>();

String percentile(Iterable<num> numbers, double p) {
  final values = numbers.toList()..sort();
  return values[(values.length * p).ceil() - 1].toStringAsFixed(1);
}

void main() {
  final result = Platform.environment['AGRO_PURCHASE_AUDIO_RESULTS'];
  final old = Platform.environment['AGRO_PURCHASE_AUDIO_PREVIOUS'];
  test('clasifica el ensayo sintético anterior con la revisión actual', () {
    final rows = readRows(old!);
    final incomplete = <String, List<String>>{};
    for (final row in rows.where((r) => r['beam'] == 5)) {
      final interpretation = interpretPurchase(
        row['text'] as String,
        VoicePurchaseDraft.start(previousCatalog),
        previousCatalog,
      );
      final errors = compare(interpretation.draft.lines.singleOrNull, previous)
          .entries
          .where((entry) => !entry.value)
          .map((entry) => entry.key)
          .toList();
      if (errors.isNotEmpty) incomplete[row['audio'] as String] = errors;
    }
    stdout.writeln(
      'Ensayo anterior, campos pendientes: ${jsonEncode(incomplete)}',
    );
  }, skip: old == null);

  test('compara audio, tiempo y campos por condición del ensayo nuevo', () {
    final rows = readRows(result!);
    final warm = rows.where((row) => row['cold'] == false);
    final originalFields = <String, List<String>>{};
    for (final (mode, threads) in [('raw', 4), ('trim', 4), ('trim', 2)]) {
      final group = warm.where(
        (row) => row['mode'] == mode && row['threads'] == threads,
      );
      final durations = <int>[];
      final outcomes = <String, List<String>>{};
      for (final row in group) {
        final id = row['audio'] as String;
        final text = row['text'] as String;
        final clock = Stopwatch()..start();
        final interpretation = interpretPurchase(
          text,
          VoicePurchaseDraft.start(catalog),
          catalog,
        );
        durations.add(clock.elapsedMicroseconds);
        final facts = expected[id.substring(0, 3)];
        outcomes[id] = facts == null
            ? [if (interpretation.draft.lines.isNotEmpty) 'tarjeta']
            : compare(interpretation.draft.lines.singleOrNull, facts).entries
                  .where((entry) => !entry.value)
                  .map((entry) => entry.key)
                  .toList();
        if (id == 'signal_zero' && mode == 'trim') {
          expect(row['processedAudioMs'], 0);
          expect(row['inferenceMs'], 0);
          expect(text, isEmpty);
        }
      }
      final main = outcomes.entries.where(
        (e) =>
            !e.key.endsWith('_low') &&
            !e.key.endsWith('_padding') &&
            !e.key.startsWith('signal'),
      );
      final holdout = main.where(
        (e) => !e.key.startsWith('a01') && !e.key.startsWith('a02'),
      );
      expect(main, isNotEmpty);
      expect(holdout, isNotEmpty);
      if (mode == 'raw') {
        originalFields.addAll(outcomes);
      } else if (threads == 4) {
        for (final entry in outcomes.entries) {
          expect(
            originalFields[entry.key],
            containsAll(entry.value),
            reason: '${entry.key}: el recorte perdió campos',
          );
        }
      }
      String stats(String key) => [
        0.5,
        0.95,
      ].map((p) => percentile(group.map((r) => r[key] as num), p)).join('/');
      stdout.writeln(
        '$mode/$threads audio ${stats('audioMs')} ms · procesado ${stats('processedAudioMs')} ms '
        '· preproceso ${stats('preprocessUs')} µs · inferencia ${stats('inferenceMs')} ms '
        '· interpretación ${percentile(durations, .5)} µs · completos '
        '${main.where((e) => e.value.isEmpty).length}/${main.length} '
        '· reserva ${holdout.where((e) => e.value.isEmpty).length}/${holdout.length}',
      );
      stdout.writeln('Campos por caso: ${jsonEncode(outcomes)}');
    }
    final cold = rows.where((row) => row['cold'] == true);
    for (final mode in ['raw', 'trim']) {
      final group = cold.where((row) => row['mode'] == mode);
      stdout.writeln(
        '$mode en frío (muestras de carga en ms): ${group.map((row) => row['loadMs']).toList()}',
      );
      stdout.writeln(
        '$mode en frío (inferencia en ms): ${group.map((row) => row['inferenceMs']).toList()}',
      );
    }
  }, skip: result == null);
}
