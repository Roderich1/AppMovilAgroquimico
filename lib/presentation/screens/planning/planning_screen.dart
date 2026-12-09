import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/app.dart';
import '../../../domain/money.dart';
import '../../../domain/access/operation_mode.dart';
import '../../../app/operation_mode_controller.dart';
import '../../theme/agro_theme.dart';
import '../../widgets/agro_ui.dart';
import '../../widgets/layout/common.dart';
import '../../widgets/layout/rdm_a_list.dart';

class PlanningScreen extends ConsumerStatefulWidget {
  const PlanningScreen({super.key});
  @override
  ConsumerState<PlanningScreen> createState() => _PlanningScreenState();
}

typedef _PlansView = ({
  List<Map<String, Object?>> rows,
  OperationMode mode,
  int? ownerPersonId,
});

class _PlanningScreenState extends ConsumerState<PlanningScreen> {
  late Future<_PlansView> future;
  int? campaignFilter;

  /// La vista operativa muestra **planes pendientes** (UIBUG-045).
  ///
  /// Un plan aplicado ya no se puede volver a usar, así que dejarlo en la
  /// lista principal sólo estorba: con los años serían decenas de filas
  /// muertas. No se borran —son parte de la trazabilidad—; se consultan con
  /// este interruptor.
  bool showApplied = false;

  @override
  void initState() {
    super.initState();
    future = _load();
  }

  Future<_PlansView> _load() async {
    final repo = ref.read(repositoryProvider);
    final (rows, operating) = await (
      repo.plans(includeApplied: showApplied),
      repo.operatingContext(),
    ).wait;
    if (campaignFilter != null &&
        !rows.any((row) => row['campaign_id'] == campaignFilter)) {
      campaignFilter = null;
    }
    return (
      rows: rows,
      mode: operating.mode,
      ownerPersonId: operating.ownerPersonId,
    );
  }

  void refresh() {
    final next = _load();
    setState(() {
      future = next;
    });
  }

  /// Abre el formulario de aplicación precargado con el plan y **recarga al
  /// volver**.
  ///
  /// Sin la recarga la fila seguía diciendo "pendiente" y ofreciendo "Aplicar"
  /// después de haberse aplicado: el estado del plan pasó a decidir qué muestra
  /// esta lista, así que la lista tiene que releerlo. Detectado en el Pixel 8
  /// durante la regresión final.
  Future<void> applyPlan(int planId) async {
    await context.push<bool>('/aplicaciones/nueva?planId=$planId');
    if (mounted) refresh();
  }

  Future<void> deletePlan(Map<String, Object?> first) async {
    final planId = first['plan_id']! as int;
    final farmName = first['farm_name']! as String;
    final plannedDate = first['planned_date'] as String?;
    final when = plannedDate == null
        ? 'Sin fecha prevista'
        : 'Fecha prevista: ${formatDate(plannedDate)}';
    final confirmed = await confirmDestructiveAction(
      context,
      title: '¿Eliminar este plan?',
      detail:
          'Se eliminará este plan pendiente local de $farmName ($when) junto '
          'con sus productos.\n\nNo modifica el inventario, los costos ni las '
          'aplicaciones.',
      confirmLabel: 'Eliminar plan',
    );
    if (!confirmed || !mounted) return;
    try {
      await ref.read(repositoryProvider).deletePendingPlan(planId);
      if (!mounted) return;
      showSuccess(context, 'Plan eliminado.');
      refresh();
    } on Object catch (error) {
      if (!mounted) return;
      showError(context, error);
      refresh();
    }
  }

  Future<void> add() async {
    final active = await ref.read(repositoryProvider).activeCampaign();
    if (!mounted) return;
    if (active == null) {
      showError(context, 'Active una campaña antes de planificar.');
      return;
    }
    final saved = await context.push<bool>('/planificacion/nueva');
    if (saved == true && mounted) refresh();
  }

  @override
  Widget build(BuildContext context) {
    final liveMode = ref.watch(operationModeProvider);
    return RdmAListPage(
      title: 'Planificación',
      // Desde B1 no hay «+ Registrar» flotante aquí: el botón dice qué crea.
      action: RdmARegisterButton(
        key: const Key('planning-new'),
        label: 'Nuevo plan',
        onPressed: add,
      ),
      child: FutureBuilder<_PlansView>(
        future: future,
        builder: (context, s) {
          if (s.hasError) {
            return EmptyState(
              icon: Icons.error_outline,
              message: friendlyError(s.error!),
            );
          }
          if (!s.hasData)
            return const Center(child: CircularProgressIndicator());
          final loaded = s.data!;
          final personal = (liveMode ?? loaded.mode) == OperationMode.personal;
          final ownerPersonId = loaded.ownerPersonId;
          final groups = <int, List<Map<String, Object?>>>{};
          for (final row in loaded.rows) {
            groups.putIfAbsent(row['plan_id'] as int, () => []).add(row);
          }
          final campaigns = {
            for (final row in loaded.rows)
              row['campaign_id'] as int: row['campaign_name'] as String,
          };
          final effectiveCampaignFilter =
              campaignFilter != null && campaigns.containsKey(campaignFilter)
              ? campaignFilter
              : null;
          final visible = groups.entries
              .where(
                (e) =>
                    effectiveCampaignFilter == null ||
                    e.value.first['campaign_id'] == effectiveCampaignFilter,
              )
              .toList();
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // La necesidad declarada al sindicato es otra cosa que un plan
              // (F06 §3): una intención expresa, no un cálculo de dosis.
              AgroGroup(
                children: [
                  ValueRow(
                    key: const Key('open-declared-needs'),
                    label: 'Para el sindicato',
                    value: 'Necesidad declarada',
                    onTap: () => context.push('/planificacion/necesidades'),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<int?>(
                key: ValueKey<int?>(effectiveCampaignFilter),
                initialValue: effectiveCampaignFilter,
                decoration: const InputDecoration(labelText: 'Campaña'),
                items: [
                  const DropdownMenuItem(child: Text('Todas')),
                  for (final e in campaigns.entries)
                    DropdownMenuItem(value: e.key, child: Text(e.value)),
                ],
                onChanged: (v) => setState(() => campaignFilter = v),
              ),
              const SizedBox(height: 8),
              // Acceso secundario y discreto al histórico: no compite con la
              // lista, pero el plan aplicado sigue siendo consultable.
              Align(
                alignment: Alignment.centerLeft,
                child: FilterChip(
                  selected: showApplied,
                  onSelected: (value) {
                    showApplied = value;
                    refresh();
                  },
                  // Elegido lleva la marca (no sólo el color) en vez del icono.
                  avatar: showApplied
                      ? null
                      : const Icon(Icons.history, size: 18),
                  label: const Text('Mostrar planes aplicados'),
                ),
              ),
              const SizedBox(height: 12),
              if (visible.isEmpty)
                RdmAEmpty(
                  icon: Icons.event_note_outlined,
                  message: showApplied
                      ? 'No hay planes registrados.'
                      : 'No hay planes pendientes.',
                )
              else
                for (final entry in visible)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _PlanCard(
                      key: Key('plan-${entry.key}'),
                      rows: entry.value,
                      hideOwner:
                          personal &&
                          ownerPersonId != null &&
                          entry.value.first['owner_person_id'] == ownerPersonId,
                      onApply: () => applyPlan(entry.key),
                      onDelete: () => deletePlan(entry.value.first),
                    ),
                  ),
            ],
          );
        },
      ),
    );
  }
}

/// Un plan: chaco y responsable, campaña, productos y si está pendiente o
/// aplicado. Se despliega para ver cada producto con su dosis y cantidad y,
/// si sigue pendiente, «Aplicar este plan».
class _PlanCard extends StatelessWidget {
  const _PlanCard({
    super.key,
    required this.rows,
    required this.hideOwner,
    required this.onApply,
    required this.onDelete,
  });

  final List<Map<String, Object?>> rows;
  final bool hideOwner;
  final VoidCallback onApply;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final first = rows.first;
    final applied = first['plan_status'] == 'APPLIED';
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Theme(
        // Sin las líneas que ExpansionTile dibuja al abrirse.
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: const EdgeInsets.fromLTRB(16, 6, 12, 6),
          iconColor: AgroColors.ink,
          collapsedIconColor: AgroColors.muted,
          title: Row(
            children: [
              Expanded(
                child: Text(
                  hideOwner
                      ? '${first['farm_name']}'
                      : '${first['farm_name']} · ${first['owner_name']}',
                  style: AgroText.value,
                ),
              ),
              if (!applied)
                PopupMenuButton<String>(
                  key: Key('plan-menu-${first['plan_id']}'),
                  tooltip: 'Opciones del plan',
                  icon: const Icon(Icons.more_vert, color: AgroColors.muted),
                  onSelected: (value) {
                    if (value == 'delete') onDelete();
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(
                      value: 'delete',
                      child: Text('Eliminar plan'),
                    ),
                  ],
                ),
            ],
          ),
          // El estado va en palabras y en la etiqueta; el indicador de
          // expansión queda libre (UIBUG-046).
          subtitle: Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${first['campaign_name']} · ${rdmAProducts(rows.length)}',
                  style: AgroText.detail,
                ),
                const SizedBox(height: 6),
                // Un plan consumido se marca en la propia fila: no hace falta
                // desplegarla para saber que ya no está en juego.
                StatusBadge(
                  label: applied ? 'Aplicado' : 'Pendiente',
                  tone: applied ? BadgeTone.neutral : BadgeTone.ok,
                ),
              ],
            ),
          ),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
          children: [
            for (final row in rows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: AmountAside(
                  amount: formatQuantity(
                    row['required_quantity_base'] as int,
                    row['unit'] as String,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        row['product_name'] as String,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: AgroColors.ink,
                        ),
                      ),
                      Text(
                        'Área ${formatHectares(row['area_m2'] as int)} · '
                        'dosis ${formatQuantity(row['dose_base_per_ha'] as int, row['unit'] as String)}/ha',
                        style: AgroText.detail,
                      ),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 8),
            // Un plan aplicado no ofrece la acción: no es que se intente y
            // falle, es que ya no procede (UIBUG-045). El repositorio la
            // rechaza además por su cuenta.
            if (applied)
              const Text(
                'Ya aplicado. Para repetir la aplicación, cree un plan nuevo.',
                style: AgroText.detail,
              )
            else
              // Al volver del formulario hay que recargar: el plan acaba de
              // consumirse y una lista sin refrescar seguiría ofreciendo
              // «Aplicar» sobre algo ya aplicado.
              PrimaryActionButton(
                label: 'Aplicar este plan',
                icon: Icons.spa_outlined,
                iconFirst: true,
                onPressed: onApply,
              ),
          ],
        ),
      ),
    );
  }
}
