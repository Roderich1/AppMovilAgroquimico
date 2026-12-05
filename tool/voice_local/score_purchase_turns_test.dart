import 'dart:convert';
import 'dart:io';

import 'package:agroquimicos/domain/models.dart';
import 'package:agroquimicos/voice_draft/catalog/voice_catalog.dart';
import 'package:agroquimicos/voice_draft/purchase/purchase_interpreter.dart';
import 'package:agroquimicos/voice_draft/purchase/voice_purchase_draft.dart';
import 'package:agroquimicos/voice_draft/text/units.dart';
import 'package:flutter_test/flutter_test.dart';

// Los seis dictados de purchase_turn_cases.tsv comparten la misma respuesta.
const catalog = VoiceCatalog(
  products: [CatalogEntry(id: 1, name: 'Boro Foliar', unit: CatalogUnit.liter)],
);

List<bool> fields(VoicePurchaseLine? line) => [
  line?.product.value?.id == 1 && line?.product.isResolved == true,
  line?.quantityBase == 2000,
  line?.quantity.value?.unit.family == CatalogUnit.liter,
  line?.currency.value == CurrencyCode.bob && line?.currency.isResolved == true,
  line?.unitPriceMinor == 1200,
];

double percentile(List<num> values, double fraction) {
  values.sort();
  return values[(fraction * values.length).ceil() - 1].toDouble();
}

void main() {
  final input = Platform.environment['AGRO_PURCHASE_VOICE_RESULTS'];
  test('puntúa los campos sobre las transcripciones sintéticas de Whisper', () {
    score(input!);
  }, skip: input == null);
}

void score(String path) {
  final rows = (jsonDecode(File(path).readAsStringSync()) as List)
      .cast<Map<String, dynamic>>();
  for (final beam in [1, 3, 5]) {
    final group = rows.where((r) => r['beam'] == beam).toList();
    final counts = List<int>.filled(5, 0);
    final allFields = <String>[];
    final interpretationUs = <int>[];
    for (final row in group) {
      final clock = Stopwatch()..start();
      final result = interpretPurchase(
        row['text'] as String,
        VoicePurchaseDraft.start(catalog),
        catalog,
      );
      interpretationUs.add(clock.elapsedMicroseconds);
      final evaluated = fields(result.draft.lines.singleOrNull);
      for (final (index, ok) in evaluated.indexed) {
        if (ok) counts[index]++;
      }
      if (evaluated.every((ok) => ok) && result.unplacedPrice == null) {
        allFields.add(row['audio'] as String);
      }
    }
    String stats(String key) {
      final values = group.map((row) => row[key] as num).toList();
      return '${percentile(values, .5).toStringAsFixed(1)}/'
          '${percentile(values, .95).toStringAsFixed(1)}';
    }

    stdout.writeln(
      'Haz $beam (${group.length} audios). Correctos por campo '
      '$counts (producto, cantidad, unidad, moneda, precio); '
      'completos ${allFields.length}. Carga ${stats('loadMs')} ms; '
      'audio ${stats('audioMs')} ms; codificador ${stats('encodeMs')} ms; '
      'inferencia ${stats('inferenceMs')} ms; '
      'interpretación p50 ${percentile(interpretationUs, .5)} µs.',
    );
  }
}
