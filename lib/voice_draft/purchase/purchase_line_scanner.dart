part of 'purchase_interpreter.dart';

final class _HeardLine {
  _HeardLine(
    this.productHeard, {
    this.otherProductHeard,
    this.explicitNew = false,
    this.open = false,
  });
  final String productHeard;
  final String? otherProductHeard;
  final bool explicitNew;
  final bool open;
  DraftField<SpokenQuantity>? quantity;
  DraftField<SpokenPrice>? price;
  DraftField<CurrencyCode>? currency;
  CatalogUnit? priceUnitHeard;
  final prices = <_PriceClause>[];
  bool priceIsTotal = false;
}

final class _Heard {
  final lines = <_HeardLine>[];
  final loose = <_PriceClause>[];
  var sawMeasure = false;
  int? trailingPayment;
}

const _another = {'otro', 'otra', 'otros', 'otras'};
const _pastPayment = {'pague', 'pagamos'};

SpokenMeasure? _purchaseMeasure(List<String> words, int at) {
  final base = readMeasureAt(words, at);
  if (base == null || base.end != base.unitIndex + 1) return base;
  final end = base.end;
  if (end + 1 >= words.length ||
      words[end] != 'y' ||
      words[end + 1] != 'cuarto') {
    return base;
  }
  if (end + 2 < words.length && unitWord(words[end + 2]) != null) {
    return base;
  }
  final invalid =
      base.invalidMessage ??
      (base.thousandths % 1000 == 0
          ? null
          : 'Se oyó una cantidad decimal seguida de «y cuarto». Revise la cantidad.');
  return SpokenMeasure(
    thousandths: base.thousandths + (invalid == null ? 250 : 0),
    start: base.start,
    unitIndex: base.unitIndex,
    end: end + 2,
    numberHeard: base.numberHeard,
    words: words,
    invalidMessage: invalid,
  );
}

({_PriceClause clause, int body})? _leadingTotal(List<String> words) {
  var start = _afterPurchaseVerb(words) ?? 0;
  if (start == 0 && words.isNotEmpty && _pastPayment.contains(words[0])) {
    start++;
  }
  if (start < words.length && words[start] == 'en') start++;
  final intro = _totalLeadEnd(words, start);
  final clause = _readClause(
    words,
    intro ?? start,
    totalSaidBefore: intro != null,
  );
  if (clause == null || !clause.total || clause.currencyIndex == null) {
    return null;
  }
  var body = clause.end;
  while (body < words.length && words[body] == ',') {
    body++;
  }
  if (body == words.length || words[body] != 'por') return null;
  body++;
  if (readMeasureAt(words, body) == null) return null;
  return (clause: clause, body: body);
}

String? _precedingProduct(
  List<String> words,
  int from,
  int to,
  List<CatalogEntry> products, {
  bool keepUnresolved = false,
}) {
  while (from < to && const {',', 'y'}.contains(words[from])) {
    from++;
  }
  final purchaseLead = _afterPurchaseVerb(words.sublist(from, to));
  var nameStart = from + (purchaseLead ?? 0);
  while (nameStart < to &&
      const {',', 'de', 'del'}.contains(words[nameStart])) {
    nameStart++;
  }
  while (to > nameStart &&
      (words[to - 1] == ',' || _purchaseVerbs.contains(words[to - 1]))) {
    to--;
  }
  if (to <= nameStart) return null;
  final name = words.sublist(nameStart, to).join(' ');
  final resolution = _resolveProduct(name, products);
  if (resolution.state == ResolutionState.resolved) return name;
  final withProduct = words[nameStart] == 'con' && nameStart + 1 < to;
  if (withProduct) {
    nameStart++;
    final withoutPreposition = words.sublist(nameStart, to).join(' ');
    if (_resolveProduct(withoutPreposition, products).state ==
        ResolutionState.resolved) {
      return withoutPreposition;
    }
  }
  // Si se oyó un nombre en la posición del producto, conserva lo que se
  // dijo para revisión. Una medida sola conserva las reglas de asociación.
  if (resolution.state == ResolutionState.missing &&
      keepUnresolved &&
      (withProduct || purchaseLead != null)) {
    return bareName(words.sublist(nameStart, to));
  }
  return resolution.state == ResolutionState.missing ? null : name;
}

bool _startsProductThenMeasure(
  List<String> words,
  int from,
  List<CatalogEntry> products,
) {
  for (var i = from; i < words.length && !_stop.contains(words[i]); i++) {
    if (readMeasureAt(words, i) != null &&
        _precedingProduct(words, from, i, products) != null) {
      return true;
    }
  }
  return false;
}

_PriceClause? _looseAt(List<String> words, int i) {
  if (_priceConnectors.contains(words[i]) || words[i] == 'precio') {
    return _readClause(words, i, loose: true);
  }
  if (!_numberThenCurrency(words, i)) return null;
  final before = i > 0 ? words[i - 1] : null;
  final suspicious = before != null && !_looseLead.contains(before);
  return _readClause(
    words,
    i,
    loose: true,
    stray: suspicious ? before : null,
    heardFrom: suspicious ? i - 1 : i,
  );
}

({_PriceClause clause, int body})? _leadingUnitPrice(List<String> words) {
  if (words.isEmpty || !const {'a', 'precio'}.contains(words.first)) {
    return null;
  }
  final clause = _readClause(words, 0);
  if (clause == null ||
      !clause.perUnitSaid ||
      clause.total ||
      clause.currency == null ||
      clause.kindsContradict ||
      clause.inconsistentUnit) {
    return null;
  }
  var body = clause.end;
  while (body < words.length && words[body] == ',') {
    body++;
  }
  if (_afterPurchaseVerb(words.sublist(body)) == null) return null;
  return (clause: clause, body: body);
}

({String name, int end})? _productAfterPrice(
  List<String> words,
  _PriceClause clause,
  List<CatalogEntry> products,
) {
  if (clause.total || clause.kindsContradict) return null;
  var at = clause.end;
  while (at < words.length && words[at] == ',') {
    at++;
  }
  final linked = at < words.length && const {'de', 'del'}.contains(words[at]);
  // Tras una pausa, la preposición enlaza el nombre con la medida anterior.
  if (!linked && at != clause.end) return null;
  if (linked) at++;
  final start = at;
  while (at < words.length &&
      !_stop.contains(words[at]) &&
      !_purchaseVerbs.contains(words[at]) &&
      !_pastPayment.contains(words[at]) &&
      !_numberThenCurrency(words, at) &&
      readMeasureAt(words, at) == null) {
    if (words[at] == 'y' &&
        (readMeasureAt(words, at + 1) != null ||
            _startsProductThenMeasure(words, at + 1, products))) {
      break;
    }
    at++;
  }
  if (at == start) return null;
  final name = words.sublist(start, at).join(' ');
  return _resolveProduct(name, products).state == ResolutionState.missing
      ? null
      : (name: name, end: at);
}

_Heard _scan(
  List<String> words,
  List<CatalogEntry> products, {
  ({_PriceClause clause, int body})? leadingTotal,
}) {
  final out = _Heard();
  final unitPrice = leadingTotal == null ? _leadingUnitPrice(words) : null;
  var i = leadingTotal?.body ?? unitPrice?.body ?? 0;
  var segmentStart = i;
  ({String product, _PriceClause clause})? priceBeforeMeasure;
  while (i < words.length) {
    if (_exchangeRateAt(words, i)) {
      final k = _exchangeRateNumber(words, i);
      final n = readNumberAt(words, k);
      i = n != null && n.end > k ? n.end : k;
      segmentStart = i;
      continue;
    }
    var m = _purchaseMeasure(words, i);
    if (m != null && m.unitIndex > i + 1) {
      // Si el número final de un nombre se leyó junto con la cantidad,
      // sólo se separan cuando el catálogo confirma el nombre completo.
      final unitIndex = m.unitIndex;
      for (var j = i + 1; j < unitIndex; j++) {
        final following = _purchaseMeasure(words, j);
        if (following == null || !following.isValid) continue;
        final prefix = _precedingProduct(words, segmentStart, j, products);
        if (prefix != null &&
            _resolveProduct(prefix, products).state ==
                ResolutionState.resolved) {
          final original = _precedingProduct(words, segmentStart, i, products);
          if (original != null &&
              _resolveProduct(original, products).state ==
                  ResolutionState.resolved)
            break;
          m = following;
          break;
        }
      }
    }
    if (m == null) {
      final loose = _looseAt(words, i);
      if (loose != null) {
        final prefix = _precedingProduct(words, segmentStart, i, products);
        var next = loose.end;
        while (next < words.length && words[next] == ',') {
          next++;
        }
        if (prefix != null && readMeasureAt(words, next) != null) {
          priceBeforeMeasure = (product: prefix, clause: loose);
          i = next;
          continue;
        }
        out.loose.add(loose);
        i = loose.end > i ? loose.end : i + 1;
        segmentStart = i;
        continue;
      }
      final n = readNumberAt(words, i);
      // Un nombre comercial puede terminar en número: una lectura numérica
      // dudosa de «cien dos litros» no debe saltarse el inicio de «dos litros».
      final end = n?.end ?? i;
      i = end > i && end < words.length && unitWord(words[end]) == null
          ? end
          : i + 1;
      continue;
    }
    out.sawMeasure = true;
    final unit = unitWord(m.unitWord)!;
    var j = m.end;
    final before =
        priceBeforeMeasure?.product ??
        _precedingProduct(
          words,
          segmentStart,
          m.start,
          products,
          keepUnresolved: true,
        );
    if (j < words.length && (words[j] == 'de' || words[j] == 'del')) j++;
    final nameStart = j;
    while (j < words.length && !_stop.contains(words[j])) {
      if (words[j] == 'y' &&
          (readMeasureAt(words, j + 1) != null ||
              _startsProductThenMeasure(words, j + 1, products))) {
        break;
      }
      if (_numberThenCurrency(words, j)) break;
      if (_totalIntroEnd(words, j) != null) break;
      j++;
    }
    var nameEnd = j;

    _PriceClause? clause;
    var pause = j;
    while (pause < words.length && words[pause] == ',') {
      pause++;
    }
    if (pause + 1 < words.length &&
        const {'el', 'la', 'su'}.contains(words[pause]) &&
        words[pause + 1] == 'precio') {
      pause++;
    }
    final totalIntro = _totalIntroEnd(words, pause);
    if (totalIntro != null) {
      clause = _readClause(words, totalIntro, totalSaidBefore: true);
    } else if (pause < words.length &&
        (_priceConnectors.contains(words[pause]) || words[pause] == 'precio')) {
      if (pause == j && words[j] == 'precio') {
        while (nameEnd > nameStart &&
            const {'el', 'la', 'con', 'su'}.contains(words[nameEnd - 1])) {
          nameEnd--;
        }
      }
      clause = _readClause(words, pause);
    } else if (_numberThenCurrency(words, pause)) {
      String? stray;
      var heardFrom = pause;
      if (pause == j) {
        while (nameEnd - nameStart > 1 && _glue.contains(words[nameEnd - 1])) {
          nameEnd--;
        }
        if (nameEnd - nameStart > 1 &&
            _resolveProduct(
                  words.sublist(nameStart, nameEnd).join(' '),
                  products,
                ).state !=
                ResolutionState.resolved &&
            resolveName(words[nameEnd - 1], products).state ==
                ResolutionState.missing) {
          nameEnd--;
          stray = words[nameEnd];
          heardFrom = nameEnd;
        }
      }
      clause = _readClause(words, pause, stray: stray, heardFrom: heardFrom);
    }
    var after = words.sublist(nameStart, nameEnd).join(' ');
    ({String name, int end})? productAfterPrice;
    if (before == null && after.isEmpty && pause < words.length) {
      if (clause == null && words[pause] == 'en') {
        clause = _readClause(words, pause, allowEnConnector: true);
      }
      if (clause != null && clause.connector) {
        productAfterPrice = _productAfterPrice(words, clause, products);
        if (productAfterPrice != null) after = productAfterPrice.name;
      }
    }
    final suffixNamesProduct =
        after.isNotEmpty &&
        (nameStart > m.end ||
            before == null ||
            _resolveProduct(after, products).state != ResolutionState.missing);

    if (before == null && after.isEmpty && !endsSegment(words, j)) {
      i = j;
      continue;
    }
    final line = _HeardLine(
      suffixNamesProduct ? after : before ?? '',
      otherProductHeard: suffixNamesProduct ? before : null,
      explicitNew: m.start > 0 && _another.contains(words[m.start - 1]),
      open: after.isEmpty && nameStart > m.end,
    );
    line.quantity = measureField<SpokenQuantity>(
      words,
      m,
      (thousandths) => SpokenQuantity(thousandths, unit),
      zeroMessage: 'La cantidad debe ser mayor a cero.',
      invalidHeard: m.numberHeard.isEmpty ? m.heard : m.numberHeard,
    );
    if (priceBeforeMeasure case final earlier?) {
      line.prices.add(earlier.clause);
      priceBeforeMeasure = null;
    }
    if (clause != null) {
      line.prices.add(clause);
      final afterPrice = productAfterPrice?.end ?? clause.end;
      final payment = _trailingPaymentTotal(words, afterPrice);
      final next = payment?.clause ?? _followingClause(words, afterPrice);
      if (line.prices.length == 1 &&
          next != null &&
          (clause.total || _complete(clause))) {
        line.prices.add(next);
        out.trailingPayment = payment?.start;
      }
      j = line.prices.length == 1 ? afterPrice : line.prices.last.end;
    }
    out.lines.add(line);
    i = j > i ? j : i + 1;
    segmentStart = i;
  }
  if (leadingTotal != null) {
    final line = out.lines.singleOrNull;
    if (line != null &&
        line.productHeard.isNotEmpty &&
        line.prices.length < 2) {
      line.prices.insert(0, leadingTotal.clause);
    } else {
      out.loose.insert(0, leadingTotal.clause);
    }
  }
  if (unitPrice != null) {
    final line = out.lines.singleOrNull;
    final product = line == null
        ? null
        : _resolveProduct(line.productHeard, products);
    final units = switch (product?.state) {
      ResolutionState.resolved => [product!.entry?.unit],
      ResolutionState.ambiguous => product!.candidates.map(
        (entry) => entry.unit,
      ),
      _ => const <CatalogUnit?>[],
    };
    if (line != null &&
        units.isNotEmpty &&
        units.every((unit) => unit == unitPrice.clause.perUnit) &&
        line.quantity?.value?.unit.family == unitPrice.clause.perUnit &&
        line.prices.isEmpty &&
        out.loose.isEmpty) {
      line.prices.add(unitPrice.clause);
    } else {
      out.loose.insert(0, unitPrice.clause);
    }
  }
  final lastPrices = out.lines.lastOrNull?.prices;
  if (out.lines.length > 1 &&
      lastPrices != null &&
      lastPrices.length == 2 &&
      !lastPrices.first.total &&
      lastPrices.last.total) {
    out.loose.add(lastPrices.removeLast());
  }
  for (final line in out.lines) {
    if (line.prices.isEmpty) continue;
    final first = line.prices.first;
    if (line.prices.length == 2) {
      final (price, currency) = _combinePrices(
        first,
        line.prices.last,
        line.quantity?.value,
      );
      line.price = price;
      line.currency = currency;
    } else {
      final (price, currency) = _priceFields(first);
      line.price = price;
      line.currency = currency;
      line.priceIsTotal = first.total;
      if (first.unknownBeforeUnit != null) line.priceUnitHeard = first.perUnit;
    }
  }
  if (out.lines.length > 1 && out.lines.last.priceIsTotal) {
    final last = out.lines.last;
    final said = last.price?.value?.minorPerUnit;
    last.price = DraftField.ambiguous(
      candidates: const [],
      heard: last.price?.heard ?? '',
      message:
          'Se oyó un total'
          '${said == null ? '' : ' de ${amountText(said, last.currency?.value)}'} '
          'después de varias líneas: no se sabe si es de esta línea o de toda '
          'la compra. Escriba el precio por unidad de cada línea.',
    );
    last.priceIsTotal = false;
  }
  return out;
}

({int start, _PriceClause clause})? _trailingPaymentTotal(
  List<String> words,
  int from,
) {
  var p = from;
  while (p < words.length && const {',', 'y'}.contains(words[p])) {
    p++;
  }
  if (p == words.length || !_pastPayment.contains(words[p])) return null;
  final intro = _totalLeadEnd(words, p + 1);
  final clause = _readClause(
    words,
    intro ?? p + 1,
    totalSaidBefore: intro != null,
  );
  if (clause == null ||
      !clause.total ||
      clause.kindsContradict ||
      words.skip(clause.end).any((word) => word != ',')) {
    return null;
  }
  return (start: p, clause: clause);
}

_PriceClause? _followingClause(List<String> words, int from) {
  var p = from;
  while (p < words.length &&
      const {
        ',',
        'y',
        'con',
        'que',
        'es',
        'son',
        'o',
        'sea',
      }.contains(words[p])) {
    p++;
  }
  if (p >= words.length) return null;
  var t = p;
  if (t < words.length && const {'en', 'para', 'por'}.contains(words[t])) t++;
  final afterTotal = _totalLeadEnd(words, t);
  if (afterTotal != null) {
    return _readClause(words, afterTotal, totalSaidBefore: true);
  }
  if (_priceConnectors.contains(words[p]) || words[p] == 'precio') {
    return _readClause(words, p, loose: true);
  }
  if (_numberThenCurrency(words, p)) return _readClause(words, p, loose: true);
  return null;
}

bool _complete(_PriceClause c) =>
    c.kindsContradict || c.currency != null || c.form != _PerUnit.none;

(DraftField<SpokenPrice>, DraftField<CurrencyCode>?) _combinePrices(
  _PriceClause a,
  _PriceClause b,
  SpokenQuantity? quantity,
) {
  final (pa, ca) = _priceFields(a);
  final (pb, cb) = _priceFields(b);
  final currenciesClash =
      a.currency != null && b.currency != null && a.currency != b.currency;
  final currency = currenciesClash
      ? null
      : (ca?.isResolved == true ? ca : cb ?? ca);
  final heard = '${a.heard} · ${b.heard}';
  (DraftField<SpokenPrice>, DraftField<CurrencyCode>?) contradiction() => (
    DraftField.ambiguous(
      candidates: const [],
      heard: heard,
      message:
          'Se oyeron dos importes que no cuadran entre sí'
          '${currenciesClash ? ' (en monedas distintas)' : ''}: escriba el '
          'precio por unidad.',
    ),
    currency,
  );
  if (!a.number.isValid ||
      !b.number.isValid ||
      currenciesClash ||
      a.kindsContradict ||
      b.kindsContradict ||
      a.inconsistentUnit ||
      b.inconsistentUnit) {
    return contradiction();
  }
  if (a.total == b.total) {
    return a.number.thousandths == b.number.thousandths
        ? (pa, currency)
        : contradiction();
  }
  final unit = a.total ? b : a;
  final total = a.total ? a : b;
  final unitField = a.total ? pb : pa;
  final perUnitClear = unit.form == _PerUnit.clean && unit.perUnit != null;
  final fits =
      perUnitClear &&
      quantity != null &&
      quantity.unit.family == unit.perUnit &&
      quantity.thousandths * unit.number.thousandths ==
          total.number.thousandths * 1000;
  return fits ? (unitField, currency) : contradiction();
}
