import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../domain/access/installation_access.dart';
import '../domain/access/operation_mode.dart';
import 'installation_access.dart';
import 'local_data_providers.dart';
import 'operation_mode_controller.dart';
import '../domain/reports/report_composer.dart';
import '../presentation/app_shell.dart';
import '../presentation/theme/agro_theme.dart';
import '../presentation/screens/access/access_status_screen.dart';
import '../presentation/screens/applications/applications_screen.dart';
import '../presentation/screens/applications/application_form_screen.dart';
import '../presentation/screens/campaigns/campaigns_screen.dart';
import '../presentation/screens/catalogs/catalogs_screen.dart';
import '../presentation/screens/union/bindings/central_binding_screen.dart';
import '../presentation/screens/backups/remote_backup_screen.dart';
import '../presentation/screens/union/consumption/consumption_publish_screen.dart';
import '../presentation/screens/home/dashboard_screen.dart';
import '../presentation/screens/union/needs/declared_needs_screen.dart';
import '../presentation/screens/access/first_activation_screen.dart';
import '../presentation/screens/access/reauthentication_screen.dart';
import '../presentation/screens/operations/farm_logbook_screen.dart';
import '../presentation/screens/suppliers/ind_b_suppliers_screen.dart';
import '../presentation/screens/farms/ind_c_chaco_costs_screen.dart';
import '../presentation/screens/farms/ind_chacos_screen.dart';
import '../presentation/screens/inventory/inventory_alerts_screen.dart';
import '../presentation/screens/inventory/inventory_detail_screen.dart';
import '../presentation/screens/inventory/inventory_screen.dart';
import '../presentation/screens/union/joint_purchases/joint_purchase_detail_screen.dart';
import '../presentation/screens/union/joint_purchases/joint_purchases_screen.dart';
import '../presentation/screens/settings/more_screen.dart';
import '../presentation/screens/settings/operation_mode_screen.dart';
import '../presentation/screens/operations/operations_screen.dart';
import '../presentation/screens/access/owner_setup_screen.dart';
import '../presentation/screens/people/person_detail_screen.dart';
import '../presentation/screens/people/persons_screen.dart';
import '../presentation/screens/planning/planning_screen.dart';
import '../presentation/screens/planning/plan_form_screen.dart';
import '../presentation/screens/purchases/purchase_detail_screen.dart';
import '../presentation/screens/purchases/purchases_screen.dart';
import '../presentation/screens/purchases/purchase_form_screen.dart';
import '../presentation/screens/reports/reports_screen.dart';
import '../presentation/screens/people/settlements_screen.dart';
import '../presentation/screens/union/sync_status_screen.dart';
import '../presentation/screens/transfers/transfers_screen.dart';
import '../presentation/screens/union/union_screen.dart';
import '../presentation/screens/union/union_updates.dart';
import '../services/sync/union_refresh.dart';
import '../presentation/screens/transfers/transfer_form_screen.dart';
import '../presentation/screens/access/access_recovery_screen.dart';
import '../presentation/screens/access/owner_credential_screen.dart';
import '../presentation/screens/operations/late_operations_screen.dart';
import '../presentation/screens/union/estimation/estimation_screen.dart';
import '../services/estimation/estimation_providers.dart';
import '../services/reports/report_export_service.dart';
import '../services/reports/report_storage.dart';
import '../presentation/voice/voice_entry_screen.dart';
import '../presentation/voice/voice_evidence_consent_screen.dart';
import '../presentation/voice/voice_evidence_hook.dart';

export 'local_data_providers.dart';

/// Dónde se guardan los reportes. Es un proveedor propio para que las pruebas
/// de pantalla puedan escribir en una carpeta temporal.
final reportStorageProvider = Provider<ReportStorage>(
  (ref) => LocalReportStorage(),
);

final reportExportServiceProvider = Provider<ReportExportService>(
  (ref) => ReportExportService(
    ref.watch(repositoryProvider),
    ref.watch(reportStorageProvider),
  ),
);

/// Rutas que se pueden abrir aunque la instalación no pueda operar.
const _accessRoutes = {
  '/acceso',
  '/activar',
  '/titular',
  '/reauth',
  '/recuperar',
};

/// Compuerta de navegación de la política de activación (#76). La compuerta
/// de dominio está en el repositorio; ésta sólo evita mostrar pantallas que
/// fallarían.
String? accessRedirect(InstallationAccessState? access, String path) {
  if (access == null) return _accessRoutes.contains(path) ? null : '/acceso';
  if (access.allowsFarmerOperations) return path == '/acceso' ? '/' : null;
  // Activación incompleta: el único paso pendiente es elegir el titular.
  if (access == InstallationAccessState.activationPendingOwner) {
    return path == '/titular' ? null : '/titular';
  }
  // Resto de estados bloqueados: la pantalla de acceso y, si corresponde, la
  // activación o la reautenticación. El titular no se elige en estos estados.
  return _accessRoutes.contains(path) && path != '/titular' ? null : '/acceso';
}

final routerProvider = Provider<GoRouter>((ref) {
  final accessChanges = ValueNotifier<InstallationAccessState?>(
    ref.read(installationAccessProvider),
  );
  ref.listen(
    installationAccessProvider,
    (_, next) => accessChanges.value = next,
  );
  ref.onDispose(accessChanges.dispose);
  // La modalidad se crea con el router para que se lea en paralelo con el
  // acceso al arrancar, antes de mostrar el shell (#26).
  final modeChanges = ValueNotifier<OperationMode?>(
    ref.read(operationModeProvider),
  );
  ref.listen(operationModeProvider, (_, next) => modeChanges.value = next);
  ref.onDispose(modeChanges.dispose);
  // F12-EST-07-MOB (#164): descarta la copia de la estimación al cerrar la
  // sesión o al cambiar la identidad, mientras viva la aplicación.
  ref.watch(estimationCopyGuardProvider);
  Future.microtask(ref.read(operationModeProvider.notifier).reload);
  return GoRouter(
    initialLocation: '/',
    refreshListenable: Listenable.merge([accessChanges, modeChanges]),
    redirect: (_, state) =>
        accessRedirect(ref.read(installationAccessProvider), state.uri.path) ??
        operationModeRedirect(ref.read(operationModeProvider), state.uri.path),
    routes: [
      ShellRoute(
        builder: (context, state, child) => Consumer(
          builder: (context, ref, _) => AppShell(
            location: state.uri.path,
            transfersEnabled:
                ref.watch(operationModeProvider) != OperationMode.personal,
            personalMode:
                ref.watch(operationModeProvider) == OperationMode.personal,
            child: child,
          ),
        ),
        routes: [
          GoRoute(path: '/', builder: (_, __) => const DashboardScreen()),
          GoRoute(
            path: '/operaciones',
            builder: (_, __) => const OperationsScreen(),
          ),
          // «Más»: funciones poco frecuentes, bajo Operaciones (piloto X01).
          GoRoute(path: '/mas', builder: (_, __) => const MoreScreen()),
          GoRoute(
            path: '/acerca-de',
            builder: (_, __) => const AboutAgrocuentasScreen(),
          ),
          GoRoute(
            path: '/catalogos',
            builder: (_, __) => const CatalogsScreen(),
          ),
          // Campañas con pantalla propia, accesible desde Operaciones; las
          // reglas son las mismas que en Catálogos (campaign_actions.dart).
          GoRoute(
            path: '/campanas',
            builder: (_, __) => const CampaignsScreen(),
          ),
          GoRoute(
            path: '/planificacion',
            builder: (_, __) => const PlanningScreen(),
          ),
          GoRoute(
            path: '/compras',
            builder: (_, __) => const PurchasesScreen(),
          ),
          // A2: detalle de sólo lectura. `detalle/` evita que el patrón
          // capture `/compras/nueva`, que es una ruta de fuera del shell.
          GoRoute(
            path: '/compras/detalle/:id',
            builder: (_, state) => PurchaseDetailScreen(
              purchaseId: int.parse(state.pathParameters['id']!),
            ),
          ),
          GoRoute(
            path: '/aplicaciones',
            builder: (_, __) => const ApplicationsScreen(),
          ),
          // Modo individual (I-05): compras, pagos y saldo por proveedor.
          GoRoute(
            path: indProvidersPath,
            builder: (_, __) => const SuppliersBalanceScreen(),
          ),
          GoRoute(
            path: '/liquidacion',
            builder: (_, __) => const SettlementsScreen(),
          ),
          GoRoute(
            path: '/inventario',
            builder: (_, __) => const InventoryScreen(),
          ),
          GoRoute(
            path: '/reportes',
            builder: (_, state) => ReportsScreen(
              initialKind: reportKindFromRoute(
                state.uri.queryParameters['tipo'],
              ),
              initialPersonId: int.tryParse(
                state.uri.queryParameters['persona'] ?? '',
              ),
              initialCampaignId: int.tryParse(
                state.uri.queryParameters['campana'] ?? '',
              ),
            ),
          ),
          // Antes de '/inventario/:id', que tomaría «avisos» como un id.
          GoRoute(
            path: '/inventario/avisos',
            builder: (_, __) => const InventoryAlertsScreen(),
          ),
          // F12-EST-07-MOB (#164), también antes de '/inventario/:id'.
          GoRoute(
            path: '/inventario/estimacion',
            builder: (_, __) => const EstimationScreen(),
          ),
          GoRoute(
            path: '/inventario/:id',
            builder: (_, state) => InventoryDetailScreen(
              productId: int.parse(state.pathParameters['id']!),
            ),
          ),
          GoRoute(path: '/personas', builder: (_, __) => const PersonsScreen()),
          GoRoute(
            path: '/personas/:id',
            builder: (_, state) => PersonDetailScreen(
              personId: int.parse(state.pathParameters['id']!),
            ),
          ),
          // Modo individual (lámina I-40): lista de chacos del titular. En el
          // modo con varias personas los chacos siguen bajo Personas.
          GoRoute(path: '/chacos', builder: (_, __) => const ChacosScreen()),
          // Costos por chaco, producto y campaña (I-42). Antes de
          // '/chacos/:id', que tomaría «costos» como un id.
          GoRoute(
            path: '/chacos/costos',
            builder: (_, state) => IndCChacoCostsScreen(
              initialCampaignId: int.tryParse(
                state.uri.queryParameters['campana'] ?? '',
              ),
            ),
          ),
          GoRoute(
            path: '/chacos/:id',
            builder: (_, state) => FarmLogbookScreen(
              farmId: int.parse(state.pathParameters['id']!),
            ),
          ),
          GoRoute(
            path: '/transferencias',
            builder: (_, __) => const TransfersScreen(),
          ),
          GoRoute(
            path: '/planificacion/necesidades',
            builder: (_, __) => const DeclaredNeedsScreen(),
          ),
          GoRoute(
            path: '/sincronizacion',
            builder: (_, __) => const SyncStatusScreen(),
          ),
          // Rediseño: pestaña «Sindicato» (envíos, convocatorias, lo que se
          // comparte). Sólo navega a las pantallas de siempre.
          GoRoute(
            path: '/sindicato',
            builder: (_, __) => const UnionUpdates(
              feeds: {UnionFeed.calls},
              child: UnionScreen(),
            ),
          ),
          GoRoute(
            path: '/sindicato/vinculos',
            builder: (_, __) => const UnionUpdates(
              feeds: {UnionFeed.references, UnionFeed.identification},
              child: CentralBindingScreen(),
            ),
          ),
          GoRoute(
            path: '/sincronizacion/consumo',
            builder: (_, __) => const ConsumptionPublishScreen(),
          ),
          // E2: compras conjuntas, desde Operaciones › Más y el aviso de
          // Inicio.
          GoRoute(
            path: '/compras-conjuntas',
            builder: (_, __) => const UnionUpdates(
              feeds: {UnionFeed.calls},
              child: JointPurchasesScreen(),
            ),
          ),
          GoRoute(
            path: '/compras-conjuntas/:id',
            builder: (_, state) => UnionUpdates(
              feeds: const {UnionFeed.calls},
              child: JointPurchaseDetailScreen(
                callId: state.pathParameters['id']!,
              ),
            ),
          ),
          GoRoute(
            path: '/respaldo-remoto',
            builder: (_, __) => const RemoteBackupScreen(),
          ),
          // F09. «Registrar por voz» vive DENTRO del shell, como los
          // subdestinos de Operaciones. Sus opciones abren el formulario
          // normal con el panel de voz visible (formulario único).
          GoRoute(
            path: voiceEntryPath,
            builder: (_, __) => const VoiceEntryScreen(),
          ),
          // Evidencia de dictado (#167): sólo en una compilación de
          // evaluación; en las demás la ruta no existe.
          if (voiceEvidenceEnabled)
            GoRoute(
              path: voiceEvidenceConsentPath,
              builder: (_, __) => const VoiceEvidenceConsentScreen(),
            ),
        ],
      ),
      // F09 (formulario único): los atajos de voz abren el MISMO formulario
      // con el panel «Completar por voz» visible; el micrófono no se abre
      // hasta pulsar «Hablar».
      GoRoute(
        path: voicePurchasePath,
        builder: (_, __) => const PurchaseFormScreen(voice: true),
      ),
      GoRoute(
        path: voicePlanPath,
        builder: (_, __) => const PlanFormScreen(voice: true),
      ),
      GoRoute(
        path: voiceApplicationPath,
        builder: (_, __) => const ApplicationFormScreen(voice: true),
      ),
      GoRoute(path: '/acceso', builder: (_, __) => const AccessStatusScreen()),
      GoRoute(path: '/titular', builder: (_, __) => const OwnerSetupScreen()),
      GoRoute(path: '/modo', builder: (_, __) => const OperationModeScreen()),
      GoRoute(
        path: '/activar',
        builder: (_, __) => const FirstActivationScreen(),
      ),
      GoRoute(
        path: '/reauth',
        builder: (_, __) => const ReauthenticationScreen(),
      ),
      GoRoute(
        path: '/recuperar',
        builder: (_, __) => const AccessRecoveryScreen(),
      ),
      GoRoute(
        path: '/titular/pin',
        builder: (_, __) => const OwnerCredentialScreen(),
      ),
      GoRoute(
        path: '/operaciones/tardias',
        builder: (_, __) => const LateOperationsScreen(),
      ),
      GoRoute(
        path: '/transferencias/nueva',
        builder: (_, __) => const TransferFormScreen(),
      ),
      GoRoute(
        path: '/compras/nueva',
        builder: (_, state) =>
            PurchaseFormScreen(voice: state.uri.queryParameters['voz'] == '1'),
      ),
      GoRoute(
        path: '/aplicaciones/nueva',
        builder: (_, state) => ApplicationFormScreen(
          planId: int.tryParse(state.uri.queryParameters['planId'] ?? ''),
          voice: state.uri.queryParameters['voz'] == '1',
        ),
      ),
      GoRoute(
        path: '/planificacion/nueva',
        builder: (_, state) =>
            PlanFormScreen(voice: state.uri.queryParameters['voz'] == '1'),
      ),
    ],
  );
});

class AgroApp extends ConsumerWidget {
  const AgroApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => MaterialApp.router(
    title: 'Agrocuentas',
    debugShowCheckedModeBanner: false,
    // E-13: los widgets del sistema (selector de fecha, tooltips, botones
    // «Aceptar»/«Cancelar») en español en cualquier teléfono. Sólo textos:
    // las fechas se siguen interpretando y mostrando con `formatDate` /
    // `localDay`, y las unidades y la zona horaria no cambian.
    locale: const Locale('es'),
    supportedLocales: const [Locale('es')],
    localizationsDelegates: const [
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    // Rediseño móvil (2026-11-12): paleta, tipografías y componentes del
    // prototipo. Sólo presentación.
    theme: buildAgroTheme(),
    routerConfig: ref.watch(routerProvider),
  );
}
