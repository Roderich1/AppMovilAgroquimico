import 'package:agroquimicos/domain/catalogs/product_presentation.dart';
import 'package:agroquimicos/domain/sync/sync_types.dart';
import 'package:agroquimicos/voice_draft/application/application_interpreter.dart';
import 'package:agroquimicos/voice_draft/application/voice_application_draft.dart';
import 'package:agroquimicos/voice_draft/catalog/voice_catalog.dart';
import 'package:agroquimicos/voice_draft/plan/plan_interpreter.dart';
import 'package:agroquimicos/voice_draft/plan/voice_plan_draft.dart';
import 'package:agroquimicos/voice_draft/purchase/purchase_interpreter.dart';
import 'package:agroquimicos/voice_draft/purchase/voice_purchase_draft.dart';
import 'package:agroquimicos/voice_draft/text/units.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const big = ProductPresentation(
    id: 1,
    content: PackageContent('Bidón 20 L', 20000, BaseUnit.ml),
    isDefault: true,
    isActive: true,
  );
  const small = ProductPresentation(
    id: 2,
    content: PackageContent('Bidón 5 L', 5000, BaseUnit.ml),
    isDefault: false,
    isActive: true,
  );
  const medium = ProductPresentation(
    id: 3,
    content: PackageContent('Bidón 10 L', 10000, BaseUnit.ml),
    isDefault: false,
    isActive: true,
  );
  const urea = CatalogEntry(id: 2, name: 'Urea', unit: CatalogUnit.kilogram);
  VoiceCatalog catalog([
    List<ProductPresentation> presentations = const [big, small],
  ]) => VoiceCatalog(
    products: [
      CatalogEntry(
        id: 1,
        name: 'Glifosato',
        unit: CatalogUnit.liter,
        presentations: presentations,
      ),
      urea,
    ],
    suppliers: const [],
    people: const [],
  );
  VoicePurchaseLine purchase(String text, {VoiceCatalog? withCatalog}) {
    final available = withCatalog ?? catalog();
    return interpretPurchase(
      text,
      VoicePurchaseDraft.start(available),
      available,
    ).draft.lines.single;
  }

  test('dicta contenido separado de un precio explícito por envase', () {
    final line = purchase(
      'Compré dos bidones de veinte litros de Glifosato '
      'a ciento ochenta bolivianos cada bidón',
    );
    expect(line.product.value?.id, 1);
    expect(line.packageLabel, 'Bidón 20 L');
    expect(line.packageCount, 2);
    expect(line.packageContentBase, 20000);
    expect(line.quantityBase, 40000);
    expect(line.unitPriceMinor, 900);
    expect(line.subtotalBobMinor(null), 36000);
  });

  test(
    'total de bolsas conserva el importe de factura al redondear el costo',
    () {
      final line = purchase(
        'Compré tres bolsas de cuarenta kilos de Urea '
        'por un total de doscientos veinte bolivianos',
      );
      expect(line.packageCount, 3);
      expect(line.quantityBase, 120000);
      expect(line.unitPriceMinor, 183);
      expect(line.subtotalBobMinor(null), 22000);
      expect(line.price.value?.total, isTrue);
    },
  );

  test('importe sin denominador conserva la cifra y pide revisión', () {
    final line = purchase(
      'tres bolsas de cuarenta kilos de Urea a doscientos veinte',
    );
    expect(line.quantityBase, 120000);
    expect(line.price.value?.minorPerUnit, 22000);
    expect(line.price.isResolved, isFalse);
  });

  test(
    'presentación predeterminada, coincidencia única, ambigüedad y familia',
    () {
      expect(purchase('Compré dos bidones de Glifosato').quantityBase, 40000);
      expect(
        purchase(
          'dos bidones de Glifosato',
          withCatalog: catalog([small]),
        ).quantityBase,
        10000,
      );
      final ambiguous = purchase(
        'dos bidones de Glifosato',
        withCatalog: catalog([small, medium]),
      );
      expect(ambiguous.quantityBase, isNull);
      expect(ambiguous.quantity.message, contains('varios tamaños'));
      expect(purchase('Compré dos frascos de Glifosato').quantityBase, isNull);
      final incompatible = purchase(
        'Compré dos bolsas de cuarenta kilos de Glifosato',
      );
      expect(incompatible.quantityBase, isNull);
      expect(incompatible.quantity.message, contains('incompatible'));
    },
  );

  test('el contenido de envases y las cantidades libres pueden coexistir', () {
    final c = catalog();
    final lines = interpretPurchase(
      'Compré 250 centímetros cúbicos de Glifosato '
      'y dos bolsas de cuarenta kilos de Urea a veinte bolivianos cada bolsa',
      VoicePurchaseDraft.start(c),
      c,
    ).draft.lines;
    expect(lines.map((line) => line.quantityBase), [250, 80000]);
  });

  test('la dosis dictada se convierte a mL/ha y g/ha en aplicación y plan', () {
    final c = catalog();
    for (final (spoken, name, base) in [
      ('250 mililitros', 'Glifosato', 250),
      ('500 cc', 'Glifosato', 500),
      ('300 gramos', 'Urea', 300),
    ]) {
      final application = interpretApplication(
        'Apliqué $spoken por hectárea de $name',
        VoiceApplicationDraft.start(c),
        c,
      ).draft.lines.single;
      expect(application.doseBasePerHa, base);
      expect(application.quantityBase, isNull);
      final plan = interpretPlan(
        'Planificar $spoken por hectárea de $name',
        VoicePlanDraft.start(c),
        c,
      ).draft.lines.single;
      expect(plan.doseBasePerHa, base);
      expect(plan.requiredBase(15000), (base * 3) ~/ 2);
    }
  });
}
