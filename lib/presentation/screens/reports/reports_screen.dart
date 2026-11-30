import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/app.dart';
import '../../../domain/access/operation_mode.dart';
import '../../../domain/read_models.dart';
import '../../../domain/reports/report_composer.dart';
import '../../../app/operation_mode_controller.dart';
import '../../../services/reports/report_export_service.dart';
import '../../../services/reports/report_storage.dart';
import '../../providers/agro_providers.dart';
import '../../theme/agro_theme.dart';
import '../../widgets/agro_ui.dart';
import '../../widgets/layout/common.dart';
import '../../widgets/layout/rdm_c_page.dart';

/// Selección y exportación de reportes (Lote H).
///
/// La pantalla no compone ni genera nada: elige qué pedir y se lo pasa a
/// [ReportExportService]. Los cinco reportes y los dos formatos salen de los
/// mismos enums que usa el servicio, así que no puede aparecer aquí una opción
/// que el servicio no sepa atender.
typedef _Filters = ({
  List<CampaignRead> campaigns,
  List<PersonRead> people,
  OperationMode mode,
  int? ownerId,
});

class ReportsScreen extends ConsumerStatefulWidget {
  const ReportsScreen({
    super.key,
    this.initialKind,
    this.initialPersonId,
    this.initialCampaignId,
  });

  /// Permite abrir la pantalla ya situada en un reporte y con sus filtros
  /// puestos, como hace el estado de cuenta desde Liquidación.
  final ReportKind? initialKind;
  final int? initialPersonId;
  final int? initialCampaignId;

  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends ConsumerState<ReportsScreen> {
  late Future<_Filters> _filters;
  late ReportKind _kind;
  ReportFormat _format = ReportFormat.pdf;
  int? _campaignId;
  int? _personId;
  bool _campaignInitialized = false;

  /// Exportación en curso. Mientras no es `null` la pantalla está ocupada y
  /// ofrece cancelar.
  ReportCancellation? _running;
  String? _location;
  OperationMode? _loadedMode;

  @override
  void initState() {
    super.initState();
    _kind = widget.initialKind ?? ReportKind.inventory;
    _personId = widget.initialPersonId;
    if (widget.initialCampaignId != null) {
      _campaignId = widget.initialCampaignId;
      // Quien abrió la pantalla ya eligió campaña: no se sustituye por la
      // activa al terminar de cargar.
      _campaignInitialized = true;
    }
    _filters = _load();
  }

  Future<_Filters> _load() async {
    final repo = ref.read(agroGatewayProvider);
    final campaigns = await repo.campaignsTyped();
    final people = await repo.peopleTyped();
    final operating = await ref.read(repositoryProvider).operatingContext();
    if (!_campaignInitialized) {
      final active = campaigns.where((row) => row.isActive);
      _campaignId = active.isEmpty ? null : active.first.id;
      _campaignInitialized = true;
    }
    _location = await ref.read(reportStorageProvider).describeLocation();
    if (mounted && _loadedMode != operating.mode) {
      setState(() => _loadedMode = operating.mode);
    } else {
      _loadedMode = operating.mode;
    }
    return (
      campaigns: campaigns,
      people: people,
      mode: operating.mode,
      ownerId: operating.ownerPersonId,
    );
  }

  /// Filtros efectivos: un reporte que no admite campaña la ignora aunque la
  /// pantalla recuerde una selección anterior.
  ReportRequest _request() => ReportRequest(
    kind: _kind,
    format: _format,
    campaignId: _kind.supportsCampaignFilter ? _campaignId : null,
    personId: _kind.requiresPerson ? _personId : null,
  );

  /// Qué falta para poder exportar, o `null` si no falta nada.
  String? _blocker() {
    if (_kind.requiresCampaign && _campaignId == null) {
      return 'Elija una campaña para el resumen de campaña.';
    }
    if (_kind.requiresPerson && _personId == null) {
      return 'Elija la persona cuyo estado de cuenta quiere exportar.';
    }
    return null;
  }

  bool get _isPersonal =>
      (ref.read(operationModeProvider) ?? _loadedMode) ==
      OperationMode.personal;

  Future<void> _export() async {
    if (_running != null) return;
    final blocker = _blocker();
    if (blocker != null) {
      showError(context, blocker);
      return;
    }
    // La advertencia de datos sensibles va ANTES de escribir el archivo, no
    // después: una vez guardado ya está en el teléfono sin cifrar
    // (09_SECURITY_AND_PRIVACY).
    final confirmed = await _confirmSensitiveData(_isPersonal);
    if (!confirmed || !mounted) return;

    final cancellation = ReportCancellation();
    setState(() => _running = cancellation);

    StoredReport? stored;
    Object? failure;
    var wasCancelled = false;
    try {
      stored = await ref
          .read(reportExportServiceProvider)
          .export(_request(), cancellation: cancellation);
    } on ReportCancelledException {
      wasCancelled = true;
    } catch (error) {
      failure = error;
    }
    if (!mounted) return;

    // El estado "generando" termina ANTES de dar el resultado: si no, el
    // diálogo de éxito se abría con la barra de progreso y el botón "Cancelar"
    // todavía vivos por detrás, diciendo que seguía en marcha algo que ya
    // había acabado.
    setState(() => _running = null);

    if (wasCancelled) {
      showSuccess(
        context,
        'Exportación cancelada. No se guardó ningún archivo.',
      );
      return;
    }
    if (failure != null) {
      showError(context, failure);
      return;
    }
    await _showSaved(stored!);
  }

  Future<bool> _confirmSensitiveData(bool personal) async =>
      await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          // `scrollable` desplaza icono, título y texto juntos. En horizontal
          // y al 130 % no cabían ni las tres frases del aviso ni el armazón
          // del propio diálogo, que desbordaba 2,3 px por abajo. Un aviso de
          // consentimiento recortado deja al usuario aceptando algo que no ha
          // podido leer. Se vio en el Pixel 8.
          scrollable: true,
          title: const Row(
            children: [
              Icon(Icons.lock_open_outlined),
              SizedBox(width: 10),
              Expanded(child: Text('El archivo no va cifrado')),
            ],
          ),
          content: Text(
            'El ${_format.label} de "${_kind.label}" contiene información '
            '${personal ? 'sensible: precios, costos y pagos.' : 'sensible: precios, deudas, pagos y nombres de personas.'}\n\n'
            'Se guarda sin cifrar en la carpeta de la aplicación. Cualquiera '
            'que abra el archivo verá esos datos.\n\n'
            'La aplicación no lo envía a ningún sitio: si lo comparte, lo '
            'hace usted.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Exportar igualmente'),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _showSaved(StoredReport stored) => showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      // Mismo criterio que el aviso: la ruta de destino es larga y al 130 % en
      // horizontal no cabe. Desplazarla es preferible a recortarla, porque es
      // justo el dato que el usuario necesita para encontrar el archivo.
      scrollable: true,
      title: const Row(
        children: [
          Icon(Icons.check_circle_outline),
          SizedBox(width: 10),
          Expanded(child: Text('Reporte guardado')),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            stored.fileName,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          const Text('Carpeta:'),
          SelectableText(stored.directory),
        ],
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: const Text('Entendido'),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final liveMode = ref.watch(operationModeProvider);
    ref.listen(operationModeProvider, (_, next) {
      if (next == OperationMode.personal &&
          _kind == ReportKind.accountStatement &&
          widget.initialKind != ReportKind.accountStatement) {
        setState(() => _kind = ReportKind.inventory);
      }
    });
    final personal = (liveMode ?? _loadedMode) == OperationMode.personal;
    return RdmCPage(
      title: 'Reportes',
      subtitle: personal
          ? 'Exporta inventario y costos a Excel o PDF.'
          : 'Exporta inventario, costos y cuentas a Excel o PDF.',
      child: FutureBuilder<_Filters>(
        future: _filters,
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
          final data = snapshot.data!;
          final effectivePersonal =
              (liveMode ?? data.mode) == OperationMode.personal;
          final availableKinds = [
            for (final kind in ReportKind.values)
              if (!effectivePersonal ||
                  kind != ReportKind.accountStatement ||
                  widget.initialKind == ReportKind.accountStatement)
                kind,
          ];
          final busy = _running != null;
          final blocker = _blocker();
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _sectionTitle(context, '¿Qué quiere exportar?'),
              // Rediseño (lámina «Reportes»): cada reporte es una tarjeta que
              // se elige; el grupo de opciones exclusivas es el de antes.
              RadioGroup<ReportKind>(
                groupValue: _kind,
                // `RadioGroup` exige un manejador no nulo, así que la guarda
                // de "ocupado" va dentro: durante una exportación no se puede
                // cambiar lo que se está exportando.
                onChanged: (value) {
                  if (busy || value == null) return;
                  setState(() => _kind = value);
                },
                child: Column(
                  children: [
                    for (final kind in availableKinds)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Material(
                          color: AgroColors.surface,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(20),
                            side: BorderSide(
                              color: kind == _kind
                                  ? AgroColors.ink
                                  : Colors.transparent,
                              width: 2,
                            ),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: RadioListTile<ReportKind>(
                            value: kind,
                            controlAffinity: ListTileControlAffinity.trailing,
                            title: Text(kind.label, style: AgroText.value),
                            subtitle: Text(kind.description),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              // `Material`, no un `Container`: los desplegables lo necesitan
              // aunque la pantalla se abra sin `Scaffold`.
              Material(
                color: AgroColors.surface,
                borderRadius: BorderRadius.circular(20),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    children: [
                      if (_kind.supportsCampaignFilter)
                        DropdownButtonFormField<int?>(
                          initialValue: _campaignId,
                          // Sin `isExpanded` el desplegable se dimensiona por su
                          // elemento más ancho y un nombre largo desborda el
                          // campo por la derecha. Se vio en el Pixel 8.
                          isExpanded: true,
                          decoration: InputDecoration(
                            labelText: _kind.requiresCampaign
                                ? 'Campaña (obligatoria)'
                                : 'Campaña',
                          ),
                          items: [
                            // El resumen de campaña no admite "todas": es un
                            // corte de un periodo contable concreto.
                            if (!_kind.requiresCampaign)
                              const DropdownMenuItem<int?>(
                                child: Text('Todas las campañas'),
                              ),
                            for (final campaign in data.campaigns)
                              DropdownMenuItem<int?>(
                                value: campaign.id,
                                child: Text(
                                  '${campaign.name} · '
                                  '${campaignStatusLabel(campaign.status)}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                          onChanged: busy
                              ? null
                              : (value) => setState(() => _campaignId = value),
                        )
                      else
                        const ListTile(
                          dense: true,
                          leading: Icon(Icons.all_inclusive),
                          title: Text('Inventario global'),
                          subtitle: Text(
                            'El stock es del almacén, no de una campaña.',
                          ),
                        ),
                      if (_kind.requiresPerson) ...[
                        const SizedBox(height: 12),
                        DropdownButtonFormField<int?>(
                          initialValue: _personId,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Persona (obligatoria)',
                          ),
                          items: [
                            for (final person in data.people)
                              DropdownMenuItem<int?>(
                                value: person.id,
                                child: Text(
                                  '${person.name} · '
                                  '${personRoleLabel(person.role, isOwner: person.id == data.ownerId)}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                          onChanged: busy
                              ? null
                              : (value) => setState(() => _personId = value),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              // Formato: dos opciones, como en la lámina; su descripción
              // (qué trae cada archivo) queda debajo.
              Row(
                children: [
                  Expanded(child: Text('Formato', style: AgroText.question)),
                  const SizedBox(width: 12),
                  Flexible(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 220),
                      child: SegmentToggle<ReportFormat>(
                        semanticLabel: 'Formato',
                        options: [
                          for (final format in ReportFormat.values)
                            ToggleOption(format, format.label),
                        ],
                        selected: _format,
                        onChanged: busy
                            ? null
                            : (value) => setState(() => _format = value),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(_format.description, style: AgroText.detail),
              const SizedBox(height: 16),
              const NoticeBox(
                tone: NoticeTone.warning,
                icon: Icons.lock_open_outlined,
                text:
                    'El archivo contiene información sensible y NO va '
                    'cifrado. Se guarda en el teléfono; la aplicación no lo '
                    'envía a ningún sitio.',
              ),
              if (_location != null) ...[
                const SizedBox(height: 10),
                Text('Se guardará en: $_location', style: AgroText.detail),
              ],
              if (blocker != null) ...[
                const SizedBox(height: 10),
                Text(
                  blocker,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
              const SizedBox(height: 16),
              if (busy) ...[
                const LinearProgressIndicator(),
                const SizedBox(height: 10),
                Text(
                  'Generando ${_kind.label} en ${_format.label}…',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: () => _running?.cancel(),
                  icon: const Icon(Icons.close),
                  label: const Text('Cancelar'),
                ),
              ] else
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(56),
                  ),
                  onPressed: blocker != null ? null : _export,
                  icon: const Icon(Icons.save_alt_outlined),
                  label: Text('Exportar ${_format.label}'),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _sectionTitle(BuildContext context, String text) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Semantics(header: true, child: Text(text, style: AgroText.h2)),
  );
}
