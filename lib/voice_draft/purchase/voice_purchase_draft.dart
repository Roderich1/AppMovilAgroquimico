/// Borrador de compra por voz (#11, EVO-017).
///
/// Se convierte en el mismo `PurchaseDraft` que arma el formulario manual y se
/// registra con el mismo caso de uso. El total se calcula con las políticas
/// monetarias del dominio; nunca se toma del dictado.
library;

import '../../domain/campaigns/campaign_calendar.dart'
    show effectiveInstantForDay, localDay;
import '../../domain/models.dart';
import '../../domain/catalogs/product_presentation.dart';
import '../../domain/quantity_units.dart';
import '../../domain/money.dart';
import '../catalog/voice_catalog.dart';
import '../core/draft_field.dart';
import '../core/voice_draft_controller.dart';
import '../text/units.dart';

/// Una cantidad tal como se dijo o se escribió: valor en milésimas y unidad.
final class SpokenQuantity {
  const SpokenQuantity(this.thousandths, this.unit, {this.package});

  factory SpokenQuantity.byPackage(PackageQuantity package) => SpokenQuantity(
    packageQuantity(package.count, package.content.contentBase)!,
    package.content.family.majorUnit == 'KG'
        ? SpokenUnit.kilogram
        : SpokenUnit.liter,
    package: package,
  );

  final PackageQuantity? package;
  final int thousandths;
  final SpokenUnit unit;

  @override
  bool operator ==(Object other) =>
      other is SpokenQuantity &&
      other.thousandths == thousandths &&
      other.unit == unit &&
      other.package == package;

  @override
  int get hashCode => Object.hash(thousandths, unit, package);
}

/// Un precio dicho: centavos por litro o kilo, y la unidad a la que se dijo
/// que corresponde («el litro»), si se dijo.
///
/// Con [total] la cifra es un **importe total** dicho («seiscientos
/// bolivianos en total»), no un precio por unidad: nunca se registra así; la
/// persona elige «Total de la línea» ([VoicePurchaseLine.priceFromLineTotal])
/// y se reparte entre la cantidad.
final class SpokenPrice {
  const SpokenPrice(
    this.minorPerUnit, {
    this.perUnit,
    this.total = false,
    this.forPackage = false,
  });
  final bool forPackage;
  final int minorPerUnit;
  final CatalogUnit? perUnit;
  final bool total;

  @override
  bool operator ==(Object other) =>
      other is SpokenPrice &&
      other.minorPerUnit == minorPerUnit &&
      other.perUnit == perUnit &&
      other.total == total &&
      other.forPackage == forPackage;

  @override
  int get hashCode => Object.hash(minorPerUnit, perUnit, total, forPackage);
}

/// Precio dicho sin decir a qué corresponde («a ciento veinte bolivianos»).
/// No se supone por unidad aunque el producto se mida en litros: la persona
/// elige «Por litro» o «Total de la línea».
const unitNotSaidMessage =
    'No se dijo si es el precio por unidad o el total de la línea: elija una '
    'opción o escriba el precio por unidad.';

/// Entre el importe y «el litro» se oyó una palabra de más («a 120 volviendo
/// el litro», «120 bolivianos en el litro», POCO 2026-11-09). Se pregunta por
/// el precio por unidad; la palabra no se sustituye por ninguna moneda. Si la
/// moneda se dijo, se conserva y aparece en la pregunta; si no, sigue
/// pendiente.
String perUnitQuestionMessage({
  required String word,
  required int minor,
  required String unit,
  CurrencyCode? currency,
}) {
  final amountSymbol = amountText(minor, currency);
  final what = const {'en', 'de', 'del'}.contains(word)
      ? '«$word»'
      : '«$word», que no es una moneda';
  return 'Entre el importe y la unidad se oyó $what. ¿$amountSymbol por '
      '$unit? Elija «Por $unit» o «Total de la línea», o escriba el precio.'
      '${currency == null ? ' La moneda sigue pendiente.' : ''}';
}

/// Un importe en centavos como se muestra en los avisos: «120», «1,50»,
/// con « Bs» o « $us» si se conoce la moneda.
String amountText(int minor, CurrencyCode? currency) {
  final whole = minor ~/ 100;
  final cents = minor % 100;
  final amount = cents == 0
      ? '$whole'
      : '$whole,${cents.toString().padLeft(2, '0')}';
  final symbol = switch (currency) {
    CurrencyCode.bob => ' Bs',
    CurrencyCode.usd => ' \$us',
    null => '',
  };
  return '$amount$symbol';
}

/// Se dijo un importe total.
const totalSaidMessage =
    'Se dijo un importe total: toque «Total de la línea» para calcular el '
    'precio por unidad, o escriba el precio por unidad.';

/// Se dijo un importe total, con la cifra oída a la vista **como candidata**:
/// el campo «Precio por L» no la muestra (no es un precio por unidad), y sin
/// la cifra la persona no podía comprobarla (POCO 2026-11-10, R3).
String totalSaidMessageFor(int minor, CurrencyCode? currency) =>
    'Importe total oído: ${amountText(minor, currency)} (sin confirmar). '
    '$totalSaidMessage';

/// Para repartir un total hace falta la cantidad (y el producto).
const totalNeedsQuantityMessage =
    'Para repartir el total, complete antes el producto y la cantidad; o '
    'escriba el precio por unidad.';

final class VoicePurchaseLine {
  const VoicePurchaseLine({
    required this.key,
    this.explicitAddition = false,
    this.product = const DraftField.missing(message: 'Falta el producto.'),
    this.quantity = const DraftField.missing(message: 'Falta la cantidad.'),
    this.price = const DraftField.missing(message: 'Falta el precio.'),
    this.currency = const DraftField.missing(message: 'Falta la moneda.'),
  });

  /// Identidad estable de la línea durante la sesión.
  final int key;
  final bool explicitAddition;
  final DraftField<CatalogEntry> product;
  final DraftField<SpokenQuantity> quantity;
  final DraftField<SpokenPrice> price;
  final DraftField<CurrencyCode> currency;

  VoicePurchaseLine copyWith({
    DraftField<CatalogEntry>? product,
    DraftField<SpokenQuantity>? quantity,
    DraftField<SpokenPrice>? price,
    DraftField<CurrencyCode>? currency,
  }) => VoicePurchaseLine(
    key: key,
    explicitAddition: explicitAddition,
    product: product ?? this.product,
    quantity: quantity ?? this.quantity,
    price: price ?? this.price,
    currency: currency ?? this.currency,
  );

  CatalogUnit? get _unit => product.value?.unit;

  /// Cantidad en unidad base (ML o G), si el producto y la unidad dicha son
  /// compatibles y la cantidad es un entero de ML o G.
  int? get quantityBase {
    final q = quantity.value;
    final unit = _unit;
    if (!quantity.isResolved || q == null || unit == null) return null;
    if (q.unit.family != unit) return null;
    final base = q.unit.toBase(q.thousandths);
    return base == null || base <= 0 ? null : base;
  }

  PurchasedPackage? get purchasedPackage {
    final package = quantity.value?.package;
    final quoted = price.value;
    if (quantityBase == null ||
        package == null ||
        quoted == null ||
        !price.isResolved ||
        !quoted.forPackage)
      return null;
    final total = quoted.total
        ? quoted.minorPerUnit
        : PurchasedPackage.subtotalFromPrice(
            package.count,
            quoted.minorPerUnit,
          );
    return total == null
        ? null
        : PurchasedPackage(
            content: package.content,
            count: package.count,
            originalSubtotalMinor: total,
          );
  }

  int? get packageCount => quantity.value?.package?.count;
  int? get packageContentBase => quantity.value?.package?.content.contentBase;
  String? get packageLabel => quantity.value?.package?.content.label;

  int? get unitPriceMinor {
    final p = price.value;
    if (!price.isResolved || p == null || p.minorPerUnit <= 0) return null;
    if (p.forPackage || quantity.value?.package != null)
      return purchasedPackage?.unitPrice();
    if (p.perUnit != null && _unit != null && p.perUnit != _unit) return null;
    return p.minorPerUnit;
  }

  /// El precio oído, sin unidad clara, se toma **por unidad** del producto:
  /// queda confirmado por la persona. `this` si no hay un precio así.
  VoicePurchaseLine pricePerUnitConfirmed() {
    final p = price.value;
    if (p == null || p.total || price.isResolved) return this;
    return copyWith(
      price: DraftField.resolved(
        SpokenPrice(p.minorPerUnit, perUnit: _unit),
        origin: FieldOrigin.confirmed,
        heard: price.heard,
      ),
    );
  }

  /// El precio oído es el **total de la línea**: se reparte entre la
  /// cantidad. Sólo si la cantidad está completa y la división da centavos
  /// exactos; si la división no es exacta, el precio queda no válido con el
  /// motivo y sin valor (no se redondea). `this` si no hay un precio que
  /// repartir.
  ///
  /// Sin cantidad (o sin producto) no se reparte, pero **la cifra oída se
  /// conserva** como candidata, sin confirmar, para repartirla cuando la
  /// cantidad esté (POCO 2026-11-10, R3 con small: la cantidad faltaba y
  /// tocar «Total de la línea» borraba el importe).
  VoicePurchaseLine priceFromLineTotal() {
    final p = price.value;
    if (p == null || price.isResolved) return this;
    final base = quantityBase;
    if (base == null) {
      return copyWith(
        price: DraftField.ambiguous(
          candidates: const [],
          heard: price.heard ?? '',
          value: p,
          message: totalNeedsQuantityMessage,
        ),
      );
    }
    final scaled = p.minorPerUnit * baseUnitsPerMajor;
    if (scaled % base != 0) {
      return copyWith(
        price: DraftField.invalid(
          message:
              'El total no se reparte en centavos exactos entre la cantidad: '
              'escriba el precio por unidad.',
          heard: price.heard,
          origin: FieldOrigin.manual,
        ),
      );
    }
    return copyWith(
      price: DraftField.resolved(
        SpokenPrice(scaled ~/ base, perUnit: _unit),
        origin: FieldOrigin.confirmed,
        heard: price.heard,
      ),
    );
  }

  List<String> blockers(int index, int? exchangeRateScaled) {
    final n = 'Línea ${index + 1}';
    final out = <String>[];
    out.addAll(_fieldBlocker(n, 'producto', product));
    out.addAll(_fieldBlocker(n, 'cantidad', quantity));
    out.addAll(_fieldBlocker(n, 'precio', price));
    out.addAll(_fieldBlocker(n, 'moneda', currency));
    if (product.isResolved && quantity.isResolved && quantityBase == null) {
      final unit = _unit;
      final q = quantity.value!;
      out.add(
        unit != null && q.unit.family != unit
            ? '$n: la unidad dicha no corresponde al producto, que se mide en '
                  '${unit == CatalogUnit.liter ? 'litros' : 'kilos'}.'
            : '$n: la cantidad debe ser mayor a cero y en ML o G enteros.',
      );
    }
    if (product.isResolved && price.isResolved && unitPriceMinor == null) {
      out.add('$n: el precio no corresponde a la unidad del producto.');
    }
    if (currency.value == CurrencyCode.usd && (exchangeRateScaled ?? 0) <= 0) {
      out.add('$n: una compra en dólares necesita el tipo de cambio.');
    }
    return out;
  }

  /// Subtotal en centavos de boliviano, o `null` si la línea no es válida.
  int? subtotalBobMinor(int? exchangeRateScaled) {
    final base = quantityBase;
    final price = unitPriceMinor;
    final cur = currency.value;
    if (base == null || price == null || !currency.isResolved || cur == null) {
      return null;
    }
    final fx = cur == CurrencyCode.usd ? exchangeRateScaled : null;
    if (cur == CurrencyCode.usd && (fx ?? 0) <= 0) return null;
    final package = purchasedPackage;
    if (package != null) return package.subtotalBob(fx);
    return subtotalMinor(
      quantityBase: base,
      unitPriceMinor: price,
      fxScaled: fx,
    );
  }
}

List<String> _fieldBlocker(String line, String name, DraftField<Object?> f) =>
    switch (f.status) {
      FieldStatus.resolved => const [],
      // Lo oído que no está en el catálogo se nombra: «falta producto» a
      // secas no decía qué se oyó.
      FieldStatus.missing => [
        f.heard == null
            ? '$line: falta $name.'
            : '$line: $name «${f.heard}» no está en el catálogo.',
      ],
      // Un valor por revisar no tiene opciones que elegir: se confirma o se
      // corrige (POCO 2026-11-08).
      FieldStatus.ambiguous when f.review => [
        '$line: $name por revisar${_heardSuffix(f)}. '
            '${f.message ?? 'Confírmelo o corríjalo.'}',
      ],
      FieldStatus.ambiguous => [
        '$line: $name ambiguo («${f.heard ?? ''}»), elija una opción.',
      ],
      FieldStatus.invalid => [
        '$line: $name no válido. ${f.message ?? ''}'.trim(),
      ],
    };

final class VoicePurchaseDraft implements VoiceDraft<VoicePurchaseDraft> {
  const VoicePurchaseDraft({
    required this.campaign,
    required this.recipient,
    this.supplier = const DraftField.missing(message: 'Falta el proveedor.'),
    this.exchangeRate = const DraftField.missing(),
    this.lines = const [],
    this.nextLineKey = 1,
    this.paidInFull,
    this.paymentMethod = PaymentMethod.unspecified,
    this.paymentDay,
    this.holderId,
  });

  /// Borrador inicial: campaña activa y, si sólo hay una persona elegible
  /// (titular en PERSONAL), esa persona como destinataria. Los dos quedan
  /// visibles como propuestos. «¿Ya pagaste al proveedor?» empieza sin
  /// respuesta, como en el formulario.
  factory VoicePurchaseDraft.start(VoiceCatalog catalog) => VoicePurchaseDraft(
    campaign: catalog.activeCampaign == null
        ? const DraftField.missing(message: 'No hay una campaña activa.')
        : DraftField.resolved(
            catalog.activeCampaign!,
            origin: FieldOrigin.preset,
          ),
    recipient: catalog.people.length == 1
        ? DraftField.resolved(catalog.people.single, origin: FieldOrigin.preset)
        : const DraftField.missing(message: 'Indique para quién es la compra.'),
    holderId: catalog.holderId,
  );

  /// Respuesta a «¿Ya pagaste al proveedor?» (X01, como el formulario). Nula
  /// hasta que la persona elige y entonces bloquea: no se registra ningún
  /// pago ni ninguna deuda por defecto. **Sólo se responde a mano**; la voz
  /// no la cambia (los pagos por voz no se atienden).
  final bool? paidInFull;

  /// Medio del pago con «Sí, pagué todo». Empieza en «Sin indicar», que se
  /// guarda tal cual; no se supone efectivo ni transferencia.
  final PaymentMethod paymentMethod;

  /// Día del pago (`aaaa-mm-dd`) elegido a mano; nulo = el día de la compra,
  /// que en la voz es hoy.
  final String? paymentDay;

  /// Titular vigente: paga al proveedor en las dos modalidades. Sin titular
  /// la compra no puede quedar pagada.
  final int? holderId;

  final DraftField<CatalogEntry> supplier;
  final DraftField<CatalogEntry> campaign;

  /// Persona que recibe toda la compra («todo para …»). En PERSONAL es el
  /// titular. El reparto por línea entre varias personas se hace en el
  /// formulario manual (límite declarado).
  final DraftField<CatalogEntry> recipient;

  /// Tipo de cambio escalado por `fxScale`. Sólo cuenta si hay líneas en USD.
  final DraftField<int> exchangeRate;

  final List<VoicePurchaseLine> lines;
  final int nextLineKey;

  bool get _usesUsd =>
      lines.any((line) => line.currency.value == CurrencyCode.usd);

  int? get _fx => exchangeRate.isResolved ? exchangeRate.value : null;

  VoicePurchaseDraft copyWith({
    DraftField<CatalogEntry>? supplier,
    DraftField<CatalogEntry>? campaign,
    DraftField<CatalogEntry>? recipient,
    DraftField<int>? exchangeRate,
    List<VoicePurchaseLine>? lines,
    int? nextLineKey,
  }) => VoicePurchaseDraft(
    supplier: supplier ?? this.supplier,
    campaign: campaign ?? this.campaign,
    recipient: recipient ?? this.recipient,
    exchangeRate: exchangeRate ?? this.exchangeRate,
    lines: lines ?? this.lines,
    nextLineKey: nextLineKey ?? this.nextLineKey,
    paidInFull: paidInFull,
    paymentMethod: paymentMethod,
    paymentDay: paymentDay,
    holderId: holderId,
  );

  /// Respuesta a «¿Ya pagaste al proveedor?»; `null` la deja sin responder.
  VoicePurchaseDraft withPaidInFull(bool? paid) => _withPayment(paid: paid);

  VoicePurchaseDraft withPaymentMethod(PaymentMethod method) =>
      _withPayment(method: method);

  /// Día del pago, `aaaa-mm-dd`.
  VoicePurchaseDraft withPaymentDay(String day) => _withPayment(day: day);

  VoicePurchaseDraft _withPayment({
    Object? paid = _keep,
    PaymentMethod? method,
    String? day,
  }) => VoicePurchaseDraft(
    supplier: supplier,
    campaign: campaign,
    recipient: recipient,
    exchangeRate: exchangeRate,
    lines: lines,
    nextLineKey: nextLineKey,
    paidInFull: identical(paid, _keep) ? paidInFull : paid as bool?,
    paymentMethod: method ?? paymentMethod,
    paymentDay: day ?? paymentDay,
    holderId: holderId,
  );

  /// El pago que acompaña a la compra, como lo arma el formulario
  /// (`confirmPurchase(paidInFull:)`): con «Sí, pagué todo», el medio
  /// mostrado y el día mostrado (hoy: el instante real [at]); con «No,
  /// todavía no», ninguno. Sólo con un borrador sin bloqueos.
  ProviderPaymentDetails? providerPayment({required DateTime at}) {
    if (blockers.isNotEmpty) {
      throw StateError('El borrador tiene bloqueos y no se puede convertir.');
    }
    if (paidInFull != true) return null;
    return ProviderPaymentDetails(
      method: paymentMethod,
      date: effectiveInstantForDay(paymentDay ?? localDay(at), at),
    );
  }

  /// Añade una línea vacía para completarla a mano.
  VoicePurchaseDraft addEmptyLine() => copyWith(
    lines: [
      ...lines,
      VoicePurchaseLine(key: nextLineKey),
    ],
    nextLineKey: nextLineKey + 1,
  );

  VoicePurchaseDraft removeLine(int key) => copyWith(
    lines: [
      for (final l in lines)
        if (l.key != key) l,
    ],
  );

  VoicePurchaseDraft updateLine(
    int key,
    VoicePurchaseLine Function(VoicePurchaseLine line) update,
  ) => copyWith(lines: [for (final l in lines) l.key == key ? update(l) : l]);

  @override
  List<String> get blockers {
    final out = <String>[];
    out.addAll(_headBlocker('el proveedor', supplier));
    out.addAll(_headBlocker('la campaña', campaign));
    out.addAll(_headBlocker('la persona que recibe la compra', recipient));
    if (lines.isEmpty) out.add('Añada al menos un producto.');
    final seen = <int>{};
    for (var i = 0; i < lines.length; i++) {
      out.addAll(lines[i].blockers(i, _fx));
      final id = lines[i].product.value?.id;
      if (lines[i].product.isResolved && id != null && !seen.add(id)) {
        out.add(
          'Línea ${i + 1}: el producto está repetido; únalo en una línea.',
        );
      }
    }
    if (_usesUsd && exchangeRate.review) {
      out.add(
        'Tipo de cambio por revisar${_heardSuffix(exchangeRate)}. '
        '${exchangeRate.message ?? 'Confírmelo o corríjalo.'}',
      );
    } else if (_usesUsd && !exchangeRate.isResolved) {
      out.add('Falta el tipo de cambio para las líneas en dólares.');
    }
    // Mismos mensajes que el formulario al confirmar.
    if (paidInFull == null) {
      out.add('Indica si ya pagaste al proveedor.');
    } else if (paidInFull! && holderId == null) {
      out.add('No hay un titular vinculado: la compra no puede quedar pagada.');
    }
    return out;
  }

  /// Total calculado, o `null` mientras alguna línea no sea válida.
  int? get totalBobMinor {
    if (lines.isEmpty) return null;
    var total = 0;
    for (final line in lines) {
      final sub = line.subtotalBobMinor(_fx);
      if (sub == null) return null;
      total += sub;
    }
    return total;
  }

  /// El mismo `PurchaseDraft` que arma el formulario manual al confirmar.
  /// Sólo con un borrador sin bloqueos.
  ///
  /// [at] es el instante de la confirmación, igual que `DateTime.now()` en el
  /// formulario. La fecha **no** se fija al abrir el borrador: el repositorio
  /// guarda fecha y hora, y el FIFO ordena los lotes por ese instante. Una
  /// compra fechada a medianoche se consumiría antes que otra registrada a
  /// mano más temprano ese mismo día (revisión de A, B-100-1).
  ///
  /// Sin factura dictada, `invoiceNumber` es la cadena vacía, como el
  /// formulario con el campo vacío (`invoiceNumber.text.trim()`).
  PurchaseDraft toDomain({required DateTime at}) {
    if (blockers.isNotEmpty) {
      throw StateError('El borrador tiene bloqueos y no se puede convertir.');
    }
    final recipientId = recipient.value!.id;
    return PurchaseDraft(
      supplierId: supplier.value!.id,
      campaignId: campaign.value!.id,
      purchaseDate: at,
      invoiceNumber: '',
      exchangeRateSource: _usesUsd
          ? ExchangeRateSource.agreedWithSupplier
          : null,
      items: [
        for (final line in lines)
          PurchaseItemDraft(
            productId: line.product.value!.id,
            quantityBase: line.quantityBase!,
            currency: line.currency.value!,
            originalUnitPriceMinor: line.unitPriceMinor!,
            package: line.purchasedPackage,
            exchangeRateScaled: line.currency.value == CurrencyCode.usd
                ? _fx
                : null,
            allocations: [
              AllocationDraft(
                personId: recipientId,
                quantityBase: line.quantityBase!,
              ),
            ],
          ),
      ],
    );
  }
}

List<String> _headBlocker(String name, DraftField<Object?> f) =>
    switch (f.status) {
      FieldStatus.resolved => const [],
      FieldStatus.missing => [f.message ?? 'Falta $name.'],
      FieldStatus.ambiguous when f.review => [
        'Revise $name${_heardSuffix(f)}. '
            '${f.message ?? 'Confírmelo o corríjalo.'}',
      ],
      FieldStatus.ambiguous => [
        'Elija $name: «${f.heard ?? ''}» tiene varias opciones o no es exacto.',
      ],
      FieldStatus.invalid => ['Revise $name. ${f.message ?? ''}'.trim()],
    };

/// Marca de «no cambiar» para un campo que admite nulo.
const Object _keep = Object();

/// « («lo oído»)» si se oyó algo; nada si el campo viene sin texto (por
/// ejemplo, marcado por el desacuerdo entre reconocedores).
String _heardSuffix(DraftField<Object?> f) =>
    (f.heard ?? '').trim().isEmpty ? '' : ' («${f.heard!.trim()}»)';
