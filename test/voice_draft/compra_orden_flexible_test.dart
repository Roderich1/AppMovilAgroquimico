import 'package:agroquimicos/domain/models.dart';
import 'package:agroquimicos/voice_draft/catalog/voice_catalog.dart';
import 'package:agroquimicos/voice_draft/core/draft_field.dart';
import 'package:agroquimicos/voice_draft/purchase/purchase_interpreter.dart';
import 'package:agroquimicos/voice_draft/purchase/voice_purchase_draft.dart';
import 'package:agroquimicos/voice_draft/text/units.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const boro = CatalogEntry(
    id: 1,
    name: 'Boro Foliar',
    unit: CatalogUnit.liter,
  );
  const boroPlus = CatalogEntry(
    id: 2,
    name: 'Boro Plus',
    unit: CatalogUnit.liter,
  );
  const eco = CatalogEntry(id: 3, name: 'Eco 100', unit: CatalogUnit.kilogram);
  const catalog = VoiceCatalog(products: [boro, boroPlus, eco]);
  PurchaseInterpretation hear(String text) =>
      interpretPurchase(text, VoicePurchaseDraft.start(catalog), catalog);

  for (final phrase in [
    'Compré dos litros de Boro Foliar a doce bolivianos por litro',
    'Compré dos litros de Boro Foliar a doce bolivianos el litro',
    'Compré Boro Foliar, dos litros, a doce bolivianos el litro',
    'Compré Boro Foliar dos litros a doce bolivianos cada litro',
    'Compré Boro Foliar a doce bolivianos por litro, dos litros',
    'A doce bolivianos por litro, compré Boro Foliar dos litros',
    'Boro Foliar. Dos litros, a 12 bolivianos por el litro',
    'Del Boro Foliar compré dos litros; el precio por litro fue doce bolivianos',
    'Pagué veinticuatro bolivianos en total por dos litros de Boro Foliar, '
        'a doce bolivianos el litro',
    'En total veinticuatro bolivianos por dos litros de Boro Foliar a doce '
        'bolivianos el litro',
  ]) {
    test(phrase, () {
      final result = hear(phrase);
      final line = result.draft.lines.single;
      expect(line.product.value, boro);
      expect(line.quantityBase, 2000);
      expect(line.unitPriceMinor, 1200);
      expect(line.currency.value, CurrencyCode.bob);
      expect(result.unplacedPrice, isNull);
    });
  }

  test(
    'un precio unitario al inicio queda por revisar si hay varios productos',
    () {
      final result = hear(
        'A doce bolivianos por litro, compré dos litros de Boro Foliar '
        'y un litro de Boro Plus',
      );
      expect(result.draft.lines.map((line) => line.product.value), [
        boro,
        boroPlus,
      ]);
      expect(
        result.draft.lines.every((line) => line.unitPriceMinor == null),
        isTrue,
      );
      expect(result.unplacedPrice, isNotNull);
    },
  );

  for (final suffix in ['por kilo', 'el kilo', 'cada kilo', 'por el kilo']) {
    test('nombre numérico y cantidad fraccionaria con $suffix', () {
      final line = hear(
        'Compré Eco cien, un kilo y medio, a 3,5 dólares $suffix',
      ).draft.lines.single;
      expect(line.product.value, eco);
      expect(line.quantityBase, 1500);
      expect(line.unitPriceMinor, 350);
      expect(line.currency.value, CurrencyCode.usd);
    });
  }

  test(
    'la cantidad de Compra incluye un cuarto dicho después de la unidad',
    () {
      final line = hear(
        'Compré Boro Foliar, tres litros y cuarto, a seis bolivianos por litro',
      ).draft.lines.single;
      expect(line.quantityBase, 3250);
      expect(line.unitPriceMinor, 600);

      final ambiguous = hear(
        'Compré Boro Foliar, 1,5 litros y cuarto, a seis bolivianos por litro',
      ).draft.lines.single;
      expect(ambiguous.quantity.status, FieldStatus.invalid);
      expect(ambiguous.quantityBase, isNull);
    },
  );

  test('conserva el producto y la cantidad con precio ausente o ambiguo', () {
    final partial = hear('Compré Boro Foliar, dos litros').draft.lines.single;
    expect(partial.product.value, boro);
    expect(partial.quantityBase, 2000);
    expect(partial.price.status, FieldStatus.missing);
    final unclear = hear('Compré Boro Foliar, dos litros, a doce bolivianos')
        .draft
        .lines
        .single;
    expect(unclear.product.value, boro);
    expect(unclear.quantityBase, 2000);
    expect(unclear.price.status, FieldStatus.ambiguous);
  });

  test('propone elegir entre productos compatibles con el nombre oído', () {
    final line = hear('Compré Boro, dos litros').draft.lines.single;
    expect(line.product.status, FieldStatus.ambiguous);
    expect(line.product.candidates, [boro, boroPlus]);
    expect(line.quantity.value?.thousandths, 2000);
  });

  test('mantiene un producto reconocido como tarjeta parcial', () {
    final line = hear('Compré Boro Foliar').draft.lines.single;
    expect(line.product.value, boro);
    expect(line.quantity.status, FieldStatus.missing);
    expect(line.price.status, FieldStatus.missing);
  });

  test('asocia dos productos con sus cifras en órdenes distintos', () {
    final lines = hear(
      'Compré Boro Foliar, dos litros a doce bolivianos el litro, y '
      'medio kilo de Eco 100 a tres dólares por el kilo',
    ).draft.lines;
    expect(lines.map((line) => line.product.value), [boro, eco]);
    expect(lines.map((line) => line.quantityBase), [2000, 500]);
    expect(lines.map((line) => line.unitPriceMinor), [1200, 300]);
  });

  test('separa el número comercial de la cantidad aunque falte la pausa', () {
    final line = hear('Compré Eco cien dos kilos a 3 dólares el kilo')
        .draft
        .lines
        .single;
    expect(line.product.value, eco);
    expect(line.quantityBase, 2000);
    expect(line.unitPriceMinor, 300);
  });

  test('dos nombres para una misma cantidad requieren elegir el producto', () {
    final line = hear(
      'Boro Foliar dos litros de Boro Plus a 12 bolivianos por litro',
    ).draft.lines.single;
    expect(line.product.status, FieldStatus.ambiguous);
    expect(line.product.candidates, unorderedEquals([boro, boroPlus]));
    expect(line.quantity.value?.thousandths, 2000);
  });

  test(
    'un total al final de varias líneas deja intacto el precio unitario',
    () {
      final result = hear(
        'Compré dos litros de Boro Foliar a doce bolivianos '
        'por litro y un kilo de Eco cien a tres bolivianos por kilo '
        'en total veintisiete bolivianos',
      );
      expect(result.draft.lines.map((line) => line.unitPriceMinor), [
        1200,
        300,
      ]);
      expect(result.unplacedPrice, isNotNull);
    },
  );

  test('un total contradictorio requiere revisar el precio', () {
    final line = hear(
      'Pagué veinticinco bolivianos en total por dos litros de Boro Foliar '
      'a doce bolivianos el litro',
    ).draft.lines.single;
    expect(line.product.value, boro);
    expect(line.quantityBase, 2000);
    expect(line.price.status, FieldStatus.ambiguous);
    expect(line.unitPriceMinor, isNull);
  });

  test('no reparte un total inicial global entre varios productos', () {
    final result = hear(
      'Pagué cuarenta bolivianos en total por dos litros de Boro Foliar y '
      'medio kilo de Eco cien',
    );
    expect(result.draft.lines.map((line) => line.product.value), [boro, eco]);
    expect(
      result.draft.lines.every((line) => line.price.value == null),
      isTrue,
    );
    expect(result.unplacedPrice, isNotNull);
  });

  test(
    'recupera producto y precio explícitos si falta la cifra de la medida',
    () {
      final line = hear(
        'Del Boro Foliar con algunos litros. El precio por litro fue trece bolivianos.',
      ).draft.lines.single;
      expect(line.product.value, boro);
      expect(line.quantity.status, FieldStatus.missing);
      expect(line.unitPriceMinor, 1300);
      expect(line.currency.value, CurrencyCode.bob);
    },
  );

  test(
    'conserva el producto exacto tras una preposición sin adivinar otro',
    () {
      final exact = hear('Con Eco cien, dos kilos, a 4 dólares el kilo')
          .draft
          .lines
          .single;
      expect(exact.product.value, eco);
      expect(exact.quantityBase, 2000);
      final unknown = hear('Con Insumo Ajeno, dos kilos, a 4 dólares el kilo');
      final pending = unknown.draft.lines.single;
      expect(pending.product.isResolved, isFalse);
      expect(pending.quantity.value?.thousandths, 2000);
      expect(pending.price.value?.minorPerUnit, 400);
      expect(pending.currency.value, CurrencyCode.usd);

      final current = hear('Compré Eco cien').draft;
      final combined = interpretPurchase(
        'Con Insumo Ajeno, dos kilos, a 4 dólares el kilo',
        current,
        catalog,
      ).draft.lines;
      expect(combined, hasLength(2));
      expect(combined.first.product.value, eco);
      expect(combined.first.quantity.status, FieldStatus.missing);
      expect(combined.last.product.isResolved, isFalse);
    },
  );

  test('un pago sin datos de un producto sigue fuera del flujo', () {
    final payment = hear('Pagué veinticuatro bolivianos en total al proveedor');
    expect(payment.draft.lines, isEmpty);
    expect(payment.otherIntent, isNotNull);
  });
}
