import 'package:agroquimicos/voice_draft/catalog/voice_catalog.dart';
import 'package:agroquimicos/domain/models.dart';
import 'package:agroquimicos/voice_draft/core/draft_field.dart';
import 'package:agroquimicos/voice_draft/purchase/purchase_interpreter.dart';
import 'package:agroquimicos/voice_draft/purchase/voice_purchase_draft.dart';
import 'package:agroquimicos/voice_draft/text/units.dart';
import 'package:flutter_test/flutter_test.dart';

const calcio = CatalogEntry(
  id: 1,
  name: 'Calcio Marino',
  unit: CatalogUnit.liter,
);
const azufre = CatalogEntry(
  id: 2,
  name: 'Azufre Nube 80',
  unit: CatalogUnit.kilogram,
);
const fosfito = CatalogEntry(
  id: 3,
  name: 'Fosfito Claro',
  unit: CatalogUnit.liter,
);
const potasio = CatalogEntry(
  id: 4,
  name: 'Potasio Valle',
  unit: CatalogUnit.liter,
);
const catalog = VoiceCatalog(products: [calcio, azufre, fosfito, potasio]);

PurchaseInterpretation hear(String text) =>
    interpretPurchase(text, VoicePurchaseDraft.start(catalog), catalog);

void main() {
  for (final phrase in [
    '3 litros a 18 bolivianos por litro de calcio marino.',
    'Compa copyright 3 litros a 18 bolivianos por litro. De Calcio Marino.',
    '3 litros por 18 bolivianos por litro Calcio Marino.',
    '3 litros en 18 bolivianos por litro del Calcio Marino.',
  ]) {
    test('producto al final · $phrase', () {
      final result = hear(phrase);
      final line = result.draft.lines.single;
      expect(line.product.value, calcio);
      expect(line.product.status, FieldStatus.resolved);
      expect(line.quantityBase, 3000);
      expect(line.unitPriceMinor, 1800);
      expect(line.currency.value, CurrencyCode.bob);
      expect(result.draft.totalBobMinor, 5400);
      expect(result.unplacedPrice, isNull);
    });
  }

  test('producto final y un segundo producto mantienen precios separados', () {
    final lines = hear(
      '3 litros a 18 bolivianos por litro de Calcio Marino '
      'y medio litro de Potasio Valle a 12 bolivianos por litro.',
    ).draft.lines;
    expect(lines.map((line) => line.product.value), [calcio, potasio]);
    expect(lines.map((line) => line.quantityBase), [3000, 500]);
    expect(lines.map((line) => line.unitPriceMinor), [1800, 1200]);
  });

  test('el orden invertido sigue detectando un total contradictorio', () {
    final line = hear(
      '3 litros a 18 bolivianos por litro de Calcio Marino, '
      'por un total de 51 bolivianos.',
    ).draft.lines.single;
    expect(line.product.value, calcio);
    expect(line.quantityBase, 3000);
    expect(line.price.status, FieldStatus.ambiguous);
    expect(line.unitPriceMinor, isNull);
  });

  test('una cláusula de precio sin producto elegible sigue suelta', () {
    final result = hear(
      '3 litros a 18 bolivianos por litro de insumo desconocido.',
    );
    expect(result.draft.lines, isEmpty);
    expect(result.unplacedPrice, isNotNull);
  });

  test('resuelve las dos variantes medidas con el catálogo de Compra', () {
    final result = hear(
      '2 kilos de Azufre Nuve 80 a 4 bolivianos por kilo '
      'y medio litro de Potasio Valla a 12 bolivianos por litro.',
    );
    expect(result.draft.lines.map((line) => line.product.value), [
      azufre,
      potasio,
    ]);
    expect(result.draft.lines.map((line) => line.unitPriceMinor), [400, 1200]);
    expect(result.draft.totalBobMinor, 1400);
  });

  test('dos candidatos por encima del umbral quedan por revisar', () {
    const vallecito = CatalogEntry(
      id: 5,
      name: 'Potasio Vallo',
      unit: CatalogUnit.liter,
    );
    final local = catalog.copyWith(products: [...catalog.products, vallecito]);
    final line = interpretPurchase(
      '2 litros de Potasio Valla a 12 bolivianos por litro.',
      VoicePurchaseDraft.start(local),
      local,
    ).draft.lines.single;
    expect(line.product.value, isNull);
    expect(line.product.status, FieldStatus.ambiguous);
    expect(line.product.candidates, unorderedEquals([potasio, vallecito]));
  });

  test('la coincidencia exacta tiene prioridad sobre variantes fonéticas', () {
    const valla = CatalogEntry(id: 5, name: 'Potasio Valla');
    expect(
      resolveProductPronunciation('Potasio Valla', [potasio])?.entry,
      potasio,
    );
    final local = catalog.copyWith(products: [...catalog.products, valla]);
    final line = interpretPurchase(
      '2 litros de Potasio Valla a 12 bolivianos por litro.',
      VoicePurchaseDraft.start(local),
      local,
    ).draft.lines.single;
    expect(line.product.value, valla);
  });

  test('las variantes fonéticas conservan las cifras y el orden', () {
    const solution = CatalogEntry(id: 6, name: 'Solución Clara');
    const talla = CatalogEntry(id: 7, name: 'Talla Verde');
    const azul = CatalogEntry(id: 8, name: 'Azucena Azul');
    expect(
      resolveProductPronunciation('Solusión Clara', [solution])?.entry,
      solution,
    );
    expect(resolveProductPronunciation('Taya Verde', [talla])?.entry, talla);
    expect(resolveProductPronunciation('Asucena Azul', [azul])?.entry, azul);
    expect(resolveProductPronunciation('Nuve Azufre 80', [azufre]), isNull);
    expect(resolveProductPronunciation('Azufre Nuve 81', [azufre]), isNull);
    expect(resolveProductPronunciation('Azufre Nuve', [azufre]), isNull);
  });

  for (final product in catalog.products) {
    test('reconoce el nombre exacto del catálogo · ${product.name}', () {
      final unit = product.unit == CatalogUnit.liter ? 'litro' : 'kilo';
      final line = hear(
        'un $unit de ${product.name} a 12 bolivianos por $unit.',
      ).draft.lines.single;
      expect(line.product.value, product);
      expect(line.quantityBase, 1000);
      expect(line.unitPriceMinor, 1200);
    });
  }

  test('coma entre moneda y unidad conserva el precio decimal', () {
    final line = hear(
      'Compré Calcio Marino, 3 litros, a 18,50 bolivianos, el litro.',
    ).draft.lines.single;
    expect(line.product.value, calcio);
    expect(line.quantityBase, 3000);
    expect(line.unitPriceMinor, 1850);
  });

  test('sugiere un producto con una letra omitida sin resolverlo', () {
    final line = hear('2 litros de Fofito Claro a 21 bolivianos por litro.')
        .draft
        .lines
        .single;
    expect(line.product.status, FieldStatus.ambiguous);
    expect(line.product.candidates, contains(fosfito));
    expect(line.price.value?.minorPerUnit, 2100);
  });

  test(
    'retiene el precio adelantado con una única línea y unidad compatible',
    () {
      final result = hear(
        'A 27 bolivianos por litro, compré tres litros de Fofito Claro.',
      );
      final line = result.draft.lines.single;
      expect(line.product.status, FieldStatus.ambiguous);
      expect(line.product.candidates, [fosfito]);
      expect(line.quantity.value?.thousandths, 3000);
      expect(line.price.value?.minorPerUnit, 2700);
    },
  );

  test('el número comercial y un precio real de 84 son independientes', () {
    final line = hear(
      'Compré dos kilos de Azufre Nube 80, a 84 bolivianos, el kilo.',
    ).draft.lines.single;
    expect(line.product.value, azufre);
    expect(line.quantityBase, 2000);
    expect(line.unitPriceMinor, 8400);
  });

  test('si la voz omitió el número comercial pide revisar la asociación', () {
    final lines = hear(
      'Compré dos kilos de Azufre Nube, 84 bolivianos, el kilo, '
      'y medio litro de Potasio Valle a 12 bolivianos, el litro.',
    ).draft.lines;
    expect(lines.first.product.candidates, contains(azufre));
    expect(lines.first.price.status, FieldStatus.ambiguous);
    expect(lines.first.price.value, isNull);
    expect(lines.last.unitPriceMinor, 1200);
  });

  for (final intro in ['total', 'por un total de', 'y pagué']) {
    for (final total in [50, 54]) {
      test('$intro $total compara el total con el precio unitario', () {
        final tail = intro == 'y pagué' ? ' bolivianos en total' : '';
        final result = hear(
          'Compré tres litros de Calcio Marino a 18 bolivianos por litro, '
          '$intro $total$tail.',
        );
        expect(result.otherIntent, isNull);
        final line = result.draft.lines.single;
        expect(line.product.value, calcio);
        expect(line.quantityBase, 3000);
        expect(line.unitPriceMinor, total == 54 ? 1800 : null);
        if (total == 50) expect(line.price.message, contains('no cuadran'));
      });
    }
  }

  test('un pago de deuda separado conserva el rechazo', () {
    final result = hear(
      'Compré dos litros de Calcio Marino y pagué 50 bolivianos de deuda.',
    );
    expect(result.otherIntent, isNotNull);
    expect(result.draft.lines, isEmpty);
  });
}
