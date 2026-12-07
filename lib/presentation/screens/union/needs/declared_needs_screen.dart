import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../domain/quantity_units.dart';
import '../../../widgets/forms/quantity_unit_picker.dart';
import '../../../../domain/money.dart';
import '../../../../domain/sync/needs/declared_need_models.dart';
import '../../../../domain/sync/sync_types.dart';
import '../../../../services/sync/sync_providers.dart';
import '../../../../services/sync/union_refresh.dart';
import '../../../theme/agro_theme.dart';
import '../../../widgets/agro_ui.dart';
import '../../../widgets/layout/common.dart';
import '../../../widgets/layout/rdm_c_page.dart';
import '../sync_status_banner.dart';
import '../union_updates.dart';

/// Necesidad declarada al sindicato (F06-COLL-04, F06 §3): lo que el
/// agricultor solicita expresamente para una campaña. No nace de planes,
/// stock ni consumo, y no cambia el inventario.
class DeclaredNeedsScreen extends ConsumerStatefulWidget {
  const DeclaredNeedsScreen({super.key});
  @override
  ConsumerState<DeclaredNeedsScreen> createState() =>
      _DeclaredNeedsScreenState();
}

class _DeclaredNeedsScreenState extends ConsumerState<DeclaredNeedsScreen> {
  late Future<List<DeclaredNeed>> needs;
  bool _preparingRepublication = false;

  DeclaredNeedGateway get _store => ref.read(declaredNeedGatewayProvider);

  @override
  void initState() {
    super.initState();
    needs = _store.needs();
  }

  void _reload() {
    final next = _store.needs();
    setState(() {
      needs = next;
    });
    ref.invalidate(syncSummaryProvider);
  }

  /// Tras encolar: un ciclo del worker (sin acceso verificado no envía). Al
  /// terminar, la lista se relee desde el listener de `build`.
  void _afterEnqueue() {
    _reload();
    unawaited(ref.read(syncControllerProvider.notifier).kick());
  }

  /// C-01: lo que se guardó está en el teléfono; que el sindicato lo acepte
  /// se ve después en la fila. [what] es lo guardado («Guardada»,
  /// «Cambio guardado»…) y [it] el pronombre con que se acepta.
  String _savedMessage(String what, String it) =>
      '$what en el teléfono. Se enviará al sindicato; aquí verá cuándo '
      '$it acepta.';

  /// Misma acción explícita que en Sincronización (C-02): verifica el acceso
  /// si hace falta y lanza un ciclo. No reanuda nada por sí sola.
  Future<void> _syncNow() async {
    await ref.read(syncControllerProvider.notifier).syncNow();
    if (mounted) _reload();
  }

  Future<bool> _confirmDeclaration(String text, {String? detail}) async =>
      await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Confirmar declaración'),
          content: detail == null
              ? Text(text)
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(text),
                    const SizedBox(height: 8),
                    Text(detail, style: AgroText.detail),
                  ],
                ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Declarar'),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _declare() async {
    final products = await _store.declarableProducts();
    if (!mounted) return;
    if (products.isEmpty) {
      showError(
        context,
        'Vincule primero sus productos con el sindicato para declarar.',
      );
      return;
    }
    final draft = await showDialog<_DeclarationDraft>(
      context: context,
      builder: (_) => _DeclarationDialog(store: _store, products: products),
    );
    if (draft == null || !mounted) return;
    final confirmed = await _confirmDeclaration(
      'Declarar al sindicato: '
      '${formatQuantity(draft.quantityBase, draft.product.baseUnit.majorUnit)} '
      'de ${draft.product.name} para ${draft.campaignName}.',
      detail:
          'Hasta cuándo necesita el producto: '
          '${formatDate(draft.validUntil.toIso8601String())}',
    );
    if (!confirmed || !mounted) return;
    try {
      await _store.declare(
        referenceDate: draft.date,
        productId: draft.product.productId,
        quantityBase: draft.quantityBase,
        validUntil: draft.validUntil,
      );
      if (mounted) showSuccess(context, _savedMessage('Guardada', 'la'));
      _afterEnqueue();
    } on Object catch (error) {
      if (mounted) showError(context, error);
    }
  }

  Future<void> _edit(DeclaredNeed need) async {
    final quantity = await showDialog<int>(
      context: context,
      builder: (_) => _QuantityDialog(
        unit: need.baseUnit.majorUnit,
        initialBase: need.quantityBase,
      ),
    );
    if (quantity == null || !mounted) return;
    DateTime? newValidity;
    if (need.validUntil == null || need.isExpiredOn(DateTime.now())) {
      newValidity = await _pickValidity();
      if (newValidity == null || !mounted) return;
    }
    final confirmed = await _confirmDeclaration(
      'Declarar al sindicato: '
      '${formatQuantity(quantity, need.baseUnit.majorUnit)} de '
      '${need.productName} para ${need.campaignName}. Sustituye el total '
      'anterior; no se suma.',
    );
    if (!confirmed || !mounted) return;
    try {
      await _store.updateQuantity(need.id, quantity, validUntil: newValidity);
      if (mounted) {
        showSuccess(context, _savedMessage('Cambio guardado', 'lo'));
      }
      _afterEnqueue();
    } on Object catch (error) {
      if (mounted) showError(context, error);
    }
  }

  Future<DateTime?> _pickValidity({DateTime? initialDate}) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    return showDatePicker(
      context: context,
      initialDate: initialDate ?? today.add(const Duration(days: 30)),
      firstDate: today,
      lastDate: DateTime(2100),
      helpText: 'Hasta cuándo necesita el producto',
    );
  }

  Future<void> _renew(DeclaredNeed need) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final existingDate = need.validUntil == null
        ? null
        : DateTime.tryParse(need.validUntil!);
    final initial = existingDate != null && !existingDate.isBefore(today)
        ? existingDate.add(const Duration(days: 15))
        : today.add(const Duration(days: 30));
    final picked = await _pickValidity(initialDate: initial);
    if (picked == null || !mounted) return;
    final confirmed = await _confirmDeclaration(
      'Renovar vigencia de ${need.productName} para ${need.campaignName} '
      'hasta ${formatDate(picked.toIso8601String())}.',
    );
    if (!confirmed || !mounted) return;
    try {
      await _store.renewValidity(need.id, validUntil: picked);
      if (mounted) {
        showSuccess(context, _savedMessage('Vigencia renovada', 'la'));
      }
      _afterEnqueue();
    } on Object catch (error) {
      if (mounted) showError(context, error);
    }
  }

  Future<void> _withdraw(DeclaredNeed need) async {
    final confirmed = await confirmDestructiveAction(
      context,
      title: 'Retirar declaración',
      detail:
          'Se retira la necesidad de ${need.productName} para '
          '${need.campaignName} (por ejemplo, si ya compró por su cuenta). '
          'El historial se conserva y la retirada se enviará al sindicato.',
      confirmLabel: 'Retirar declaración',
    );
    if (!confirmed || !mounted) return;
    try {
      await _store.withdraw(need.id);
      if (mounted) {
        showSuccess(context, _savedMessage('Retiro guardado', 'el'));
      }
      _afterEnqueue();
    } on Object catch (error) {
      if (mounted) showError(context, error);
    }
  }

  Future<void> _history(DeclaredNeed need) async {
    final versions = await _store.history(need.id);
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Historial · ${need.productName}'),
        content: SizedBox(
          width: 360,
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final version in versions)
                ListTile(
                  title: Text(
                    version.status == DeclaredNeedStatus.active
                        ? formatQuantity(
                            version.quantityBase!,
                            need.baseUnit.majorUnit,
                          )
                        : 'Anulada',
                  ),
                  subtitle: Text(
                    [
                      'Versión ${version.version} · ${formatDate(version.createdAt)}',
                      'Referencia: ${formatDate(version.referenceDate)}',
                      if (version.roundVersion case final round?)
                        'Ronda $round'
                      else
                        'Ronda sin dato',
                      if (version.status == DeclaredNeedStatus.active)
                        version.validUntil == null
                            ? 'Vigencia sin dato'
                            : 'Vence el ${formatDate(version.validUntil)}',
                    ].join('\n'),
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cerrar'),
          ),
        ],
      ),
    );
  }

  Future<void> _republish(DeclaredNeed need) async {
    final operationId = need.syncOperationId;
    if (_preparingRepublication || operationId == null) return;
    _preparingRepublication = true;
    try {
      final controller = ref.read(syncControllerProvider.notifier);
      await controller.refreshNeedRounds();
      final current = (await _store.needs())
          .where((row) => row.id == need.id)
          .firstOrNull;
      final round = current?.centralRoundVersion;
      if (!mounted) return;
      _reload();
      if (current == null ||
          !current.isPreviousRound ||
          current.syncStatus != OutboxStatus.acked ||
          current.syncOperationId != operationId ||
          current.currentVersion != need.currentVersion ||
          round == null) {
        throw DeclaredNeedException(
          'La declaración cambió. Vuelva a consultarla.',
        );
      }
      final view = await controller.operationView(operationId);
      final contribution = view.contribution;
      if (!mounted) return;
      if (contribution == null ||
          !{'ARCHIVED', 'ACTIVE', 'CANCELLED'}.contains(contribution.status)) {
        throw DeclaredNeedException(
          'El sindicato tiene otra declaración por revisar. Revísela antes de publicar de nuevo.',
        );
      }
      final initial = current.isExpiredOn(DateTime.now())
          ? null
          : DateTime.tryParse(current.validUntil ?? '');
      final validUntil = await _pickValidity(initialDate: initial);
      if (validUntil == null || !mounted) return;
      final amount = formatQuantity(
        current.quantityBase!,
        current.baseUnit.majorUnit,
      );
      final detail = contribution.status == 'ACTIVE'
          ? 'Ya existe una declaración vigente de esta cuenta. Si confirma, '
                'publicará $amount en su lugar.'
          : 'Publicará $amount en la ronda actual.';
      final confirmed = await _confirmDeclaration(
        'Publicar de nuevo «${current.productName}».',
        detail:
            '$detail Vigencia hasta el ${formatDate(validUntil.toIso8601String())}.',
      );
      if (!mounted || !confirmed) return;
      await _store.republishPreviousRound(
        need: current,
        currentRound: round,
        view: view,
        validUntil: validUntil,
      );
      if (!mounted) return;
      showSuccess(context, _savedMessage('Declaración guardada', 'la'));
      _afterEnqueue();
    } on Object catch (error) {
      if (mounted) showError(context, error);
    } finally {
      _preparingRepublication = false;
    }
  }

  Future<void> _resolve(DeclaredNeed need) async {
    final operationId = need.syncOperationId;
    if (operationId == null) return;
    try {
      final controller = ref.read(syncControllerProvider.notifier);
      final view = await controller.operationView(operationId);
      if (need.isRoundStale) {
        await controller.refreshNeedRounds();
      }
      if (!mounted) return;
      final isRoundStale = need.isRoundStale;
      final replacesCurrent = view.contribution?.status == 'ACTIVE';
      final keepLabel = need.status == DeclaredNeedStatus.active
          ? isRoundStale
                ? '${replacesCurrent ? 'Sustituir el valor vigente' : 'Publicar en nueva ronda'} '
                      '(${formatQuantity(need.quantityBase!, need.baseUnit.majorUnit)})'
                : 'Enviar mi valor actual '
                      '(${formatQuantity(need.quantityBase!, need.baseUnit.majorUnit)})'
          : 'Mantener mi anulación';
      final choice = await showDialog<ConflictChoice>(
        context: context,
        builder: (dialogContext) => SimpleDialog(
          title: Text(
            isRoundStale
                ? 'Nueva ronda en el sindicato'
                : 'Conflicto con el sindicato',
          ),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
              child: Text(
                isRoundStale
                    ? 'Se cerró una convocatoria de ${need.productName} antes de '
                          'recibir este envío. Sus datos se conservaron en el '
                          'teléfono; confirme si desea publicarlos en la nueva ronda.'
                    : 'El sindicato tiene otra declaración de esta cuenta para el '
                          'mismo producto y campaña (por ejemplo, desde otro teléfono). '
                          'Usted decide; no se elige por fecha ni por llegada.',
              ),
            ),
            ListTile(
              title: Text(keepLabel),
              onTap: () =>
                  Navigator.pop(dialogContext, ConflictChoice.keepMine),
            ),
            ListTile(
              title: const Text(
                'Retirar mi declaración (ya compré por mi cuenta)',
              ),
              onTap: () =>
                  Navigator.pop(dialogContext, ConflictChoice.withdraw),
            ),
          ],
        ),
      );
      if (choice == null || !mounted) return;
      DateTime? renewedValidUntil;
      if (isRoundStale &&
          choice == ConflictChoice.keepMine &&
          (need.validUntil == null || need.isExpiredOn(DateTime.now()))) {
        renewedValidUntil = await _pickValidity();
        if (renewedValidUntil == null || !mounted) return;
      }
      await _store.resolveConflict(
        needId: need.id,
        choice: choice,
        view: view,
        validUntil: renewedValidUntil,
      );
      if (mounted) {
        showSuccess(context, _savedMessage('Decisión guardada', 'la'));
      }
      _afterEnqueue();
    } on Object catch (error) {
      if (mounted) showError(context, error);
    }
  }

  /// Estado del envío en palabras (C-03): «Guardada, pendiente de envío»,
  /// «Enviada, sin confirmación», «Aceptada por el sindicato: fecha»,
  /// «Rechazada por el sindicato: explicación», «En conflicto: decida
  /// usted», «Pausada: el sindicato no autorizó esta cuenta»… El código
  /// técnico no se
  /// muestra aquí; está en el detalle de Sincronización.
  String _syncLabel(DeclaredNeed need) {
    final status = need.syncStatus;
    if (status == null) return 'Sin envío';
    final phrase = outboxStatusPhrase(
      status,
      attempts: need.syncAttempts,
      feminine: true,
      conflictResolved: need.conflictResolved,
    );
    final candidate = syncCodeExplanation(need.syncCode);
    // La pausa por autorización ya se explica en la frase de estado; una
    // explicación idéntica a la frase tampoco añade nada.
    final explanation = candidate == phrase ? null : candidate;
    return switch (status) {
      OutboxStatus.acked =>
        need.syncAckedAt == null
            ? phrase
            : '$phrase: ${formatDate(need.syncAckedAt)}',
      OutboxStatus.rejected || OutboxStatus.failed =>
        explanation == null ? phrase : '$phrase: $explanation',
      OutboxStatus.conflict || OutboxStatus.authPaused => phrase,
      _ => explanation == null ? phrase : '$phrase · $explanation',
    };
  }

  @override
  Widget build(BuildContext context) {
    // Un ciclo del worker que no salió de esta pantalla (temporizador,
    // reconexión, «Enviar pendientes») también cambia el estado de envío. Lo
    // último de cada ciclo es publicar el resumen nuevo: entonces se relee la
    // lista. Visto en el POCO: la necesidad seguía «Pendiente» después del ACK
    // hasta volver a entrar.
    ref.listen<SyncState>(syncControllerProvider, (previous, next) {
      if (previous != null && !identical(previous.summary, next.summary)) {
        _reload();
      }
    });
    // C-02: el motivo por el que el worker no envía (sin acceso verificado,
    // otra cuenta, 403, 422, sin red) se muestra aquí, no sólo en
    // Sincronización.
    ref.listen(
      unionRefreshProvider.select(
        (feeds) => feeds[UnionFeed.references]?.lastRead,
      ),
      (previous, next) {
        if (next != null && next != previous) _reload();
      },
    );
    return UnionUpdates(
      feeds: const {UnionFeed.references},
      child: _page(ref.watch(syncControllerProvider)),
    );
  }

  Widget _page(SyncState sync) => RdmCPage(
    title: 'Necesidad declarada',
    subtitle:
        'Lo que usted solicita al sindicato para una campaña. No cambia su '
        'inventario.',
    // En la cabecera y no flotante: el «Nuevo» global ya flota abajo.
    action: FilledButton.icon(
      key: const Key('needs-declare'),
      onPressed: _declare,
      style: FilledButton.styleFrom(
        backgroundColor: AgroColors.lime,
        foregroundColor: AgroColors.ink,
        minimumSize: const Size(0, 44),
      ),
      icon: const Icon(Icons.add),
      label: const Text('Declarar'),
    ),
    child: FutureBuilder<List<DeclaredNeed>>(
      future: needs,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return EmptyState(
            icon: Icons.error_outline,
            message: friendlyError(snapshot.error!),
          );
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final list = snapshot.data!;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (sync.message != null) ...[
              SyncNoticeCard(
                message: sync.message!,
                busy: sync.busy,
                onSyncNow: _syncNow,
              ),
              const SizedBox(height: 12),
            ],
            if (list.isEmpty)
              const RdmCEmpty(
                icon: Icons.playlist_add,
                message: 'Todavía no declaró ninguna necesidad.',
              )
            else
              for (final need in list) ...[
                _NeedCard(
                  key: Key('need-${need.id}'),
                  need: need,
                  syncLabel: _syncLabel(need),
                  onEdit: () => _edit(need),
                  onRenew: () => _renew(need),
                  onHistory: () => _history(need),
                  onWithdraw: () => _withdraw(need),
                  onResolve: () => _resolve(need),
                  onRepublish: () => _republish(need),
                ),
                const SizedBox(height: 10),
              ],
            const SizedBox(height: 2),
            RdmCLinkRow(
              key: const Key('needs-open-bindings'),
              text:
                  'Sólo puede declarar productos vinculados con el '
                  'sindicato.',
              semanticsHint: 'Abre Productos y campañas',
              onTap: () => context.push('/sindicato/vinculos'),
            ),
          ],
        );
      },
    ),
  );
}

/// Una necesidad: producto, campaña, cantidad grande, estado del envío en
/// palabras y sus acciones. Un conflicto sin decidir se muestra como acción,
/// no escondido en el menú.
class _NeedCard extends StatelessWidget {
  const _NeedCard({
    super.key,
    required this.need,
    required this.syncLabel,
    required this.onEdit,
    required this.onRenew,
    required this.onHistory,
    required this.onWithdraw,
    required this.onResolve,
    required this.onRepublish,
  });

  final DeclaredNeed need;
  final String syncLabel;
  final VoidCallback onEdit;
  final VoidCallback onRenew;
  final VoidCallback onHistory;
  final VoidCallback onWithdraw;
  final VoidCallback onResolve;
  final VoidCallback onRepublish;

  @override
  Widget build(BuildContext context) {
    final active = need.status == DeclaredNeedStatus.active;
    final expired = active && need.isExpiredOn(DateTime.now());
    final previousRound = active && need.isPreviousRound;
    return Material(
      color: AgroColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: need.needsResolution
            ? const BorderSide(color: AgroColors.caution, width: 2)
            : BorderSide.none,
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 6, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: AmountAside(
                amount: active
                    ? formatQuantity(
                        need.quantityBase!,
                        need.baseUnit.majorUnit,
                      )
                    : null,
                amountStyle: AgroText.total,
                amountKey: Key('need-amount-${need.id}'),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(need.productName, style: AgroText.value),
                    Text(need.campaignName, style: AgroText.detail),
                    if (!active) Text('Retirada', style: AgroText.question),
                    if (previousRound)
                      Text('Ronda anterior', style: AgroText.question)
                    else if (active &&
                        need.centralRoundVersion != need.roundVersion)
                      Text('Ronda sin confirmar', style: AgroText.detail),
                    if (active && need.validUntil != null)
                      Text(
                        expired
                            ? 'Vigencia vencida: ${formatDate(need.validUntil)}'
                            : 'Vence el ${formatDate(need.validUntil)}',
                        style: expired
                            ? AgroText.detail.copyWith(
                                color: AgroColors.caution,
                              )
                            : AgroText.detail,
                      ),
                    const SizedBox(height: 8),
                    StatusBadge(
                      label: syncLabel,
                      tone: rdmCOutboxTone(need.syncStatus),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Expanded(
                  child: Wrap(
                    spacing: 4,
                    children: [
                      if (need.needsResolution)
                        TextButton(
                          onPressed: onResolve,
                          child: Text(
                            need.isRoundStale
                                ? 'Confirmar nueva ronda'
                                : 'Resolver conflicto',
                          ),
                        ),
                      if (previousRound &&
                          need.syncStatus == OutboxStatus.acked)
                        TextButton(
                          onPressed: onRepublish,
                          child: const Text('Publicar en la ronda actual'),
                        ),
                      if (!previousRound)
                        TextButton(
                          onPressed: onEdit,
                          child: Text(
                            // Sin «…»: en la tarjeta parecía un rótulo recortado
                            // (revisión C-2).
                            active ? 'Cambiar cantidad' : 'Declarar de nuevo',
                          ),
                        ),
                      if (active && !previousRound && !need.needsResolution)
                        TextButton(
                          key: Key('need-renew-${need.id}'),
                          onPressed: onRenew,
                          child: const Text('Renovar vigencia'),
                        ),
                      TextButton(
                        onPressed: onHistory,
                        child: const Text('Historial'),
                      ),
                    ],
                  ),
                ),
                if (active && !previousRound)
                  RdmCOptionsMenu(
                    tooltip: 'Opciones de la necesidad',
                    onSelected: (_) => onWithdraw(),
                    items: const [
                      PopupMenuItem(
                        value: 'withdraw',
                        child: Text('Retirar declaración (ya compré)'),
                      ),
                    ],
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _DeclarationDraft {
  const _DeclarationDraft(
    this.date,
    this.validUntil,
    this.campaignName,
    this.product,
    this.quantityBase,
  );
  final DateTime date;
  final DateTime validUntil;
  final String campaignName;
  final DeclarableProduct product;
  final int quantityBase;
}

/// Fecha de referencia → campaña (exactamente una, vinculada); vigencia;
/// producto vinculado; cantidad total en L o KG.
class _DeclarationDialog extends StatefulWidget {
  const _DeclarationDialog({required this.store, required this.products});
  final DeclaredNeedGateway store;
  final List<DeclarableProduct> products;

  @override
  State<_DeclarationDialog> createState() => _DeclarationDialogState();
}

class _DeclarationDialogState extends State<_DeclarationDialog> {
  DateTime date = DateTime.now();
  late DateTime validUntil = () {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day).add(const Duration(days: 30));
  }();
  CampaignForDate? campaign;
  DeclarableProduct? product;
  final quantity = TextEditingController();
  QuantityUnit entryUnit = QuantityUnit.liter;
  String? quantityError;

  @override
  void initState() {
    super.initState();
    _resolveCampaign();
  }

  @override
  void dispose() {
    quantity.dispose();
    super.dispose();
  }

  Future<void> _resolveCampaign() async {
    final resolved = await widget.store.campaignFor(date);
    if (mounted) setState(() => campaign = resolved);
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: date,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked == null) return;
    setState(() {
      date = picked;
      campaign = null;
    });
    await _resolveCampaign();
  }

  Future<void> _pickValidUntil() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final picked = await showDatePicker(
      context: context,
      initialDate: validUntil.isBefore(today) ? today : validUntil,
      firstDate: today,
      lastDate: DateTime(2100),
      helpText: 'Hasta cuándo necesita el producto',
    );
    if (picked == null) return;
    setState(() => validUntil = picked);
  }

  void _submit() {
    final chosen = product;
    final resolved = campaign;
    if (chosen == null || resolved == null || !resolved.isUsable) return;
    final parsed = entryUnit.parse(quantity.text);
    if (!parsed.isValid) {
      setState(() => quantityError = parsed.message);
      return;
    }
    Navigator.pop(
      context,
      _DeclarationDraft(date, validUntil, resolved.name!, chosen, parsed.base!),
    );
  }

  @override
  Widget build(BuildContext context) {
    final resolved = campaign;
    return AlertDialog(
      title: const Text('Declarar necesidad'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.event),
              title: Text(
                'Fecha de referencia: ${formatDate(date.toIso8601String())}',
              ),
              subtitle: Text(
                resolved == null ? 'Buscando la campaña…' : resolved.message,
              ),
              onTap: _pickDate,
            ),
            ListTile(
              key: const Key('needs-valid-until-picker'),
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.schedule),
              title: Text(
                'Hasta cuándo necesita el producto: '
                '${formatDate(validUntil.toIso8601String())}',
              ),
              subtitle: const Text(
                'Obligatorio: después de esta fecha dejará de contar.',
              ),
              onTap: _pickValidUntil,
            ),
            DropdownButtonFormField<DeclarableProduct>(
              initialValue: product,
              decoration: const InputDecoration(labelText: 'Producto'),
              items: [
                for (final option in widget.products)
                  DropdownMenuItem(value: option, child: Text(option.name)),
              ],
              onChanged: (value) => setState(() {
                if (value != null && value.baseUnit != entryUnit.family) {
                  if (product != null) quantity.clear();
                  entryUnit = QuantityUnit.major(value.baseUnit.majorUnit);
                }
                product = value;
                quantityError = null;
              }),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: quantity,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: 'Cantidad total',
                suffixIcon: product == null
                    ? null
                    : QuantityUnitPicker(
                        unit: entryUnit,
                        onChanged: (next) => setState(() {
                          convertQuantityInput(quantity, entryUnit, next);
                          entryUnit = next;
                          quantityError = null;
                        }),
                      ),
                helperText: 'Cero es una declaración válida.',
                errorText: quantityError,
              ),
              onChanged: (_) => setState(() => quantityError = null),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: product != null && resolved != null && resolved.isUsable
              ? _submit
              : null,
          child: const Text('Continuar'),
        ),
      ],
    );
  }
}

class _QuantityDialog extends StatefulWidget {
  const _QuantityDialog({required this.unit, this.initialBase});
  final String unit;
  final int? initialBase;
  @override
  State<_QuantityDialog> createState() => _QuantityDialogState();
}

class _QuantityDialogState extends State<_QuantityDialog> {
  late QuantityUnit entryUnit = QuantityUnit.major(widget.unit);
  late final TextEditingController controller = TextEditingController(
    text: widget.initialBase == null
        ? ''
        : entryUnit.input(widget.initialBase!),
  );
  String? error;

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Nueva cantidad total'),
    content: TextField(
      controller: controller,
      autofocus: true,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(
        labelText: 'Cantidad total',
        suffixIcon: QuantityUnitPicker(
          unit: entryUnit,
          onChanged: (next) => setState(() {
            convertQuantityInput(controller, entryUnit, next);
            entryUnit = next;
            error = null;
          }),
        ),
        errorText: error,
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancelar'),
      ),
      FilledButton(
        onPressed: () {
          final parsed = entryUnit.parse(controller.text);
          if (!parsed.isValid) {
            setState(() => error = parsed.message);
            return;
          }
          Navigator.pop(context, parsed.base);
        },
        child: const Text('Continuar'),
      ),
    ],
  );
}
