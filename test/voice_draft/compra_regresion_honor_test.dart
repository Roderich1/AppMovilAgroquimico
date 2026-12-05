import 'package:agroquimicos/voice_draft/catalog/voice_catalog.dart';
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
