import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/local_data_providers.dart'
    show databaseProvider, repositoryProvider;
import '../../data/access/farmer_operation_gate.dart';
import '../../data/access/owner_binding_store.dart';
import '../../data/sync/central_binding_store.dart';
import '../../data/sync/consumption_publisher.dart';
import '../../data/sync/declared_need_store.dart';
import '../../data/sync/identification_request_store.dart';
import '../../data/sync/joint_purchase_store.dart';
import '../../data/sync/sync_outbox_store.dart';
import '../../domain/sync/bindings/central_references.dart';
import '../../domain/sync/sync_wire.dart' show OperationView;
import '../../app/installation_access.dart' show installationAccessProvider;
import '../auth/auth_api_exception.dart';
import '../auth/existing_session_providers.dart'
    show runtimeSessionTransitionProvider;
import '../auth/first_activation_providers.dart';
import '../auth/remote_session_coordinator.dart' show RemoteSessionPhase;
import '../auth/remote_session_providers.dart';
import 'identification/identification_api.dart';
import 'identification/identification_request_sender.dart';
import 'joint_purchases/joint_purchase_api.dart';
import 'joint_purchases/joint_purchase_sender.dart';
import 'sync_access.dart';
import 'sync_api.dart';
import 'sync_read.dart';
import 'sync_worker.dart';

FarmerOperationGate _gate(Ref ref) =>
    FarmerOperationGate(() => ref.read(installationAccessProvider));

ReadIsCurrent _readGuard(Ref ref, VerifiedAccess access) {
  final db = ref.read(databaseProvider);
  final generation = db.replacement.generation;
  final session = ref.read(runtimeSessionTransitionProvider);
  return () =>
      ref.mounted &&
      !db.replacement.isReplacing &&
      db.replacement.generation == generation &&
      identical(ref.read(databaseProvider), db) &&
      identical(ref.read(runtimeSessionTransitionProvider), session) &&
      identical(ref.read(syncAccessHolderProvider).forUnionReads, access);
}

final syncOutboxStoreProvider = Provider<SyncOutboxStore>(
  (ref) => SyncOutboxStore(ref.watch(databaseProvider)),
);

final centralBindingStoreProvider = Provider<CentralBindingStore>(
  (ref) => CentralBindingStore(ref.watch(databaseProvider), gate: _gate(ref)),
);

final declaredNeedStoreProvider = Provider<DeclaredNeedStore>(
  (ref) => DeclaredNeedStore(ref.watch(databaseProvider), gate: _gate(ref)),
);

final consumptionPublisherProvider = Provider<ConsumptionPublisher>(
  (ref) => ConsumptionPublisher(ref.watch(databaseProvider), gate: _gate(ref)),
);

/// Se construye sólo al enviar: sin URL configurada, falla cerrado.
final syncApiProvider = Provider<SyncApi>((ref) {
  if (ref.watch(apiEndpointConfigProvider) == null) {
    throw const AuthApiException(AuthApiErrorKind.configuration);
  }
  return SyncApi(ref.watch(authHttpClientProvider));
});

/// Solicitudes de identificación de productos (E1). Canal propio, aparte
/// de la outbox.
final identificationRequestStoreProvider = Provider<IdentificationRequestStore>(
  (ref) =>
      IdentificationRequestStore(ref.watch(databaseProvider), gate: _gate(ref)),
);

/// Se construye sólo al enviar: sin URL configurada, falla cerrado.
final identificationApiProvider = Provider<IdentificationApi>((ref) {
  final config = ref.watch(apiEndpointConfigProvider);
  if (config == null) {
    throw const AuthApiException(AuthApiErrorKind.configuration);
  }
  return IdentificationApi(
    json: ref.watch(authHttpClientProvider),
    config: config,
    client: ref.watch(authHttpTransportProvider),
  );
});

final identificationRequestSenderProvider =
    Provider<IdentificationRequestSender>(
      (ref) => IdentificationRequestSender(
        store: ref.watch(identificationRequestStoreProvider),
        owners: OwnerBindingStore(ref.watch(databaseProvider)),
        api: () => ref.read(identificationApiProvider),
        photoOf: ref.watch(repositoryProvider).productPhoto,
        readGuard: (access) => _readGuard(ref, access),
      ),
    );

/// Convocatorias de compra conjunta (E2). Canal propio, aparte de la
/// outbox.
final jointPurchaseStoreProvider = Provider<JointPurchaseStore>(
  (ref) => JointPurchaseStore(ref.watch(databaseProvider), gate: _gate(ref)),
);

/// Se construye sólo al enviar: sin URL configurada, falla cerrado.
final jointPurchaseApiProvider = Provider<JointPurchaseApi>((ref) {
  if (ref.watch(apiEndpointConfigProvider) == null) {
    throw const AuthApiException(AuthApiErrorKind.configuration);
  }
  return JointPurchaseApi(json: ref.watch(authHttpClientProvider));
});

final jointPurchaseSenderProvider = Provider<JointPurchaseSender>(
  (ref) => JointPurchaseSender(
    store: ref.watch(jointPurchaseStoreProvider),
    owners: OwnerBindingStore(ref.watch(databaseProvider)),
    api: () => ref.read(jointPurchaseApiProvider),
    readGuard: (access) => _readGuard(ref, access),
  ),
);

/// Cambia cada vez que la copia local de las convocatorias o su cola cambia
/// (lista leída, envío, «visto»): Inicio y las pantallas de compras
/// conjuntas releen al cambiar.
final jointPurchaseRevisionProvider =
    NotifierProvider<JointPurchaseRevision, int>(JointPurchaseRevision.new);

final identificationRevisionProvider =
    NotifierProvider<JointPurchaseRevision, int>(JointPurchaseRevision.new);

class JointPurchaseRevision extends Notifier<int> {
  @override
  int build() => 0;

  void bump() => state++;
}

/// Aviso «Nueva convocatoria» de Inicio: una sola consulta indexada.
final jointPurchaseNoticeProvider =
    FutureProvider.autoDispose<JointPurchaseNotice?>((ref) async {
      ref.watch(jointPurchaseRevisionProvider);
      try {
        return await ref.watch(jointPurchaseStoreProvider).unseenNotice();
      } on Object {
        // Un aviso nunca impide mostrar Inicio.
        return null;
      }
    });

/// E4 (2026-11-13): cuántas convocatorias del titular piden «Revisar quién
/// puede ver mi participación» (participación con un alcance anterior a
/// CONV-4 o una decisión pendiente con texto anterior). Sólo lectura local;
/// null si no se puede leer (un aviso nunca impide mostrar Inicio). Lo usa el
/// aviso de Inicio; el destino es `/compras-conjuntas`.
final jointPurchaseAccessReviewCountProvider = FutureProvider.autoDispose<int?>(
  (ref) async {
    ref.watch(jointPurchaseRevisionProvider);
    try {
      final calls = await ref
          .watch(jointPurchaseStoreProvider)
          .callsForActiveOwner();
      return calls.where((call) => call.needsAccessReview).length;
    } on Object {
      return null;
    }
  },
);

final syncWorkerProvider = Provider<SyncWorker>(
  (ref) => SyncWorker(
    outbox: ref.watch(syncOutboxStoreProvider),
    owners: OwnerBindingStore(ref.watch(databaseProvider)),
    api: () => ref.read(syncApiProvider),
    access: ref.watch(syncAccessHolderProvider),
  ),
);

class SyncState {
  const SyncState({
    this.summary,
    this.blocker,
    this.busy = false,
    this.message,
  });

  final SyncQueueSummary? summary;
  final SyncBlocker? blocker;
  final bool busy;

  /// Último aviso para el agricultor; nunca contiene datos ni credenciales.
  final String? message;

  SyncState copyWith({
    SyncQueueSummary? summary,
    SyncBlocker? blocker,
    bool clearBlocker = false,
    bool? busy,
    String? message,
  }) => SyncState(
    summary: summary ?? this.summary,
    blocker: clearBlocker ? null : (blocker ?? this.blocker),
    busy: busy ?? this.busy,
    message: message,
  );
}

String blockerMessage(SyncBlocker blocker) => switch (blocker) {
  SyncBlocker.noOwner =>
    'Elija el titular de estos datos para enviar al sindicato.',
  SyncBlocker.accessRequired =>
    'Verifique el acceso en línea para enviar. Sus datos siguen guardados.',
  SyncBlocker.ownerMismatch =>
    'La cuenta en sesión no es la del titular: no se envía nada.',
  SyncBlocker.forbidden =>
    'El sindicato no autorizó esta cuenta o este dispositivo. Los envíos '
        'quedan pausados; nada se borró. No se reanudan solos: cuando el '
        'sindicato lo autorice, verifique el acceso con la cuenta del titular '
        'y pulse «Enviar pendientes».',
  SyncBlocker.versionMismatch =>
    'Esta versión de la aplicación no es compatible con el sindicato. '
        'Actualice la aplicación; los envíos quedan guardados. Después de '
        'actualizar, en Sindicato › Envíos pulse «Reintentar con esta '
        'versión».',
  SyncBlocker.unreachable =>
    'No se pudo confirmar el envío. Se reintentará con el mismo contenido.',
  SyncBlocker.throttled => 'El sindicato pidió esperar. Se reintentará.',
  SyncBlocker.replacementInProgress =>
    'Se está restaurando un respaldo. Intente después.',
};

final syncControllerProvider = NotifierProvider<SyncController, SyncState>(
  SyncController.new,
);

/// Disparadores del worker: al iniciar, tras encolar, «Enviar pendientes» y
/// un temporizador mientras la app está abierta. Sin acceso verificado no
/// envía nada ni hace llamadas de red. Sólo usa el acceso habilitado por
/// una acción explícita del agricultor.
class SyncController extends Notifier<SyncState> {
  static const period = Duration(minutes: 1);
  Timer? _timer;

  @override
  SyncState build() {
    ref.onDispose(stopForeground);
    return const SyncState();
  }

  /// Al iniciar la app o volver a primer plano: un ciclo y el temporizador.
  /// Sin acceso verificado, el ciclo no hace ninguna llamada de red.
  void startForeground() {
    _timer ??= Timer.periodic(period, (_) => unawaited(kick()));
    unawaited(kick());
  }

  /// En segundo plano no se envía (no hay workers del sistema en v1).
  void stopForeground() {
    _timer?.cancel();
    _timer = null;
  }

  Future<void> refreshSummary() async {
    try {
      final summary = await ref.read(syncOutboxStoreProvider).summary();
      state = state.copyWith(summary: summary, message: state.message);
    } on Object {
      // Sin base legible todavía: el indicador simplemente no se muestra.
    }
  }

  /// Ciclo automático: sólo envía si hay acceso verificado y vigente.
  Future<SyncRunReport?> kick() async {
    if (state.busy) return null;
    state = state.copyWith(busy: true, message: state.message);
    try {
      final report = await ref.read(syncWorkerProvider).run();
      state = state.copyWith(
        blocker: report.blocker,
        clearBlocker: report.blocker == null,
        busy: false,
        message: report.blocker == null
            ? null
            : blockerMessage(report.blocker!),
      );
      // E1: junto con el ciclo del worker, las solicitudes de
      // identificación, con su propio estado y sin tocar la outbox. Sólo con
      // acceso vigente y sin reanudar lo pausado por autorización. No se
      // espera: el resultado del worker y su estado no dependen de él.
      if (ref.read(syncAccessHolderProvider).current != null) {
        unawaited(_identificationCycle());
        // E2: igual para las convocatorias de compra conjunta (envío de lo
        // pendiente y, cada tanto, la lista). Tampoco se espera.
        unawaited(_jointPurchaseCycle());
      }
      return report;
    } on Object {
      state = state.copyWith(busy: false);
      return null;
    } finally {
      await refreshSummary();
    }
  }

  /// «Enviar pendientes»: si no hay acceso vigente, lo verifica primero (el
  /// agricultor lo pidió) y reanuda lo pausado por autorización del mismo
  /// titular.
  Future<SyncRunReport?> syncNow() async {
    if (ref.read(syncAccessHolderProvider).current == null) {
      final verified = await ref
          .read(remoteSessionProvider.notifier)
          .verifyOnline();
      if (verified.phase != RemoteSessionPhase.remoteAvailable) {
        state = state.copyWith(message: verified.safeMessage);
        await refreshSummary();
        return null;
      }
    }
    await resumeAfterVerification();
    unawaited(_identificationCycle(includePaused: true));
    unawaited(_jointPurchaseCycle(includePaused: true));
    return kick();
  }

  /// Tras una verificación correcta: lo pausado por un 403 vuelve a la cola
  /// si la cuenta es la del titular.
  Future<void> resumeAfterVerification() async {
    final access = ref.read(syncAccessHolderProvider).current;
    final owner = await OwnerBindingStore(ref.read(databaseProvider))
        .activeBinding();
    if (access == null || owner == null || access.scope != owner.scope) return;
    await ref.read(syncOutboxStoreProvider).resumeAuthorizationPaused(owner.id);
  }

  /// El titular libera las intenciones que llegaron con una restauración.
  /// Exige el acceso verificado en línea de la cuenta del titular (lo
  /// verifica si hace falta): sin esa verificación no se libera nada, y abrir
  /// la app no lo hace por sí solo (F05 §11, F06 §8).
  Future<int> releaseRestored() async {
    final owner = await OwnerBindingStore(ref.read(databaseProvider))
        .activeBinding();
    if (owner == null) {
      state = state.copyWith(message: blockerMessage(SyncBlocker.noOwner));
      return 0;
    }
    final VerifiedAccess access;
    try {
      access = await ensureAccess();
    } on SyncAccessUnavailable catch (error) {
      state = state.copyWith(message: error.message);
      return 0;
    }
    if (access.scope != owner.scope) {
      state = state.copyWith(
        message: blockerMessage(SyncBlocker.ownerMismatch),
      );
      return 0;
    }
    final released = await ref
        .read(syncOutboxStoreProvider)
        .releaseRestored(owner.id);
    await refreshSummary();
    unawaited(kick());
    return released;
  }

  /// El titular reanuda lo pausado por una versión no compatible (422
  /// CONTRACT_VERSION_MISMATCH; F05 matriz C25: «no automático»), normalmente
  /// tras actualizar la aplicación. Igual que [releaseRestored]: exige el
  /// acceso verificado en línea de la cuenta del titular y nada se reanuda
  /// al abrir la app. El mismo envelope vuelve a salir; si Central lo sigue
  /// rechazando con 422, el worker lo pausa de nuevo en ese mismo ciclo.
  Future<int> resumeVersionMismatch() async {
    final owner = await OwnerBindingStore(ref.read(databaseProvider))
        .activeBinding();
    if (owner == null) {
      state = state.copyWith(message: blockerMessage(SyncBlocker.noOwner));
      return 0;
    }
    final VerifiedAccess access;
    try {
      access = await ensureAccess();
    } on SyncAccessUnavailable catch (error) {
      state = state.copyWith(message: error.message);
      return 0;
    }
    if (access.scope != owner.scope) {
      state = state.copyWith(
        message: blockerMessage(SyncBlocker.ownerMismatch),
      );
      return 0;
    }
    final resumed = await ref
        .read(syncOutboxStoreProvider)
        .resumeVersionMismatch(owner.id);
    await refreshSummary();
    unawaited(kick());
    return resumed;
  }

  /// El acceso vigente, o el resultado de verificarlo ahora: lo pidió el
  /// agricultor al abrir una función en línea (también el respaldo remoto).
  Future<VerifiedAccess> ensureAccess() async {
    final current = ref.read(syncAccessHolderProvider).current;
    if (current != null) return current;
    final verified = await ref
        .read(remoteSessionProvider.notifier)
        .verifyOnline();
    final access = ref.read(syncAccessHolderProvider).current;
    if (verified.phase != RemoteSessionPhase.remoteAvailable ||
        access == null) {
      throw SyncAccessUnavailable(verified.safeMessage);
    }
    return access;
  }

  /// «Enviar ahora» de una solicitud de identificación: verifica el acceso
  /// si hace falta (lo pidió el agricultor), deja la solicitud lista para
  /// enviarse ya y ejecuta un ciclo del emisor, que reanuda lo pausado por
  /// autorización.
  Future<IdentificationRunReport> sendIdentificationNow(
    String requestId,
  ) async {
    await ref.read(identificationRequestStoreProvider).sendNow(requestId);
    final access = await ensureAccess();
    final report = await ref
        .read(identificationRequestSenderProvider)
        .run(access, includePaused: true);
    if (report.authFailed) ref.read(syncAccessHolderProvider).clear();
    return report;
  }

  Future<IdentificationRunReport> sendClarificationNow(String requestId) async {
    await ref
        .read(identificationRequestStoreProvider)
        .retryClarification(requestId);
    final access = await ensureAccess();
    final report = await ref
        .read(identificationRequestSenderProvider)
        .sendRequested(access);
    if (report.authFailed) ref.read(syncAccessHolderProvider).clear();
    return report;
  }

  /// Un ciclo del emisor de solicitudes de identificación (E1). Sin
  /// [access], usa el vigente y, si no hay, no hace nada (ni red ni base).
  /// Nunca lanza: lo pendiente queda para el próximo ciclo.
  Future<IdentificationRunReport?> _identificationCycle({
    VerifiedAccess? access,
    bool includePaused = false,
  }) async {
    final current = access ?? ref.read(syncAccessHolderProvider).current;
    if (current == null) return null;
    try {
      final sender = ref.read(identificationRequestSenderProvider);
      final report = await (includePaused
          ? sender.sendRequested(current)
          : sender.run(current));
      if (report.authFailed) ref.read(syncAccessHolderProvider).clear();
      if (report.viewsApplied > 0 && ref.mounted) {
        ref.read(identificationRevisionProvider.notifier).bump();
      }
      return report;
    } on Object {
      return null;
    }
  }

  /// Consulta de convocatorias sin ejecutar la cola.
  Future<JointPurchaseRunReport> readJointPurchases(
    VerifiedAccess access,
  ) async {
    final report = await ref
        .read(jointPurchaseSenderProvider)
        .fetchList(access);
    if (report.authFailed) {
      ref.read(syncAccessHolderProvider).reject(access);
    }
    if (report.listed) ref.read(jointPurchaseRevisionProvider.notifier).bump();
    return report;
  }

  Future<IdentificationRunReport> readIdentification(
    VerifiedAccess access,
  ) async {
    final report = await ref
        .read(identificationRequestSenderProvider)
        .fetchViews(access);
    if (report.authFailed) {
      ref.read(syncAccessHolderProvider).reject(access);
    }
    if (report.viewsApplied > 0)
      ref.read(identificationRevisionProvider.notifier).bump();
    return report;
  }

  /// «Enviar ahora» de una convocatoria: lo pendiente vence ya (sin volverse
  /// terminal), se verifica el acceso si hace falta y se ejecuta un ciclo.
  Future<JointPurchaseRunReport> sendJointPurchaseNow(String callId) async {
    await ref.read(jointPurchaseStoreProvider).sendNow(callId);
    ref.read(jointPurchaseRevisionProvider.notifier).bump();
    final access = await ensureAccess();
    return _jointPurchaseRun(access, includePaused: true, forceList: true);
  }

  /// «Consultar historial» o «Ver más» de Compras conjuntas (E2 §10.1):
  /// verifica el acceso si hace falta (lo pidió el agricultor) y guarda una
  /// página de convocatorias anteriores. Sin conexión lanza
  /// [SyncAccessUnavailable] o devuelve `offline`; nada se borra.
  Future<JointPurchaseHistoryResult> jointPurchaseHistory({
    String? before,
  }) async {
    final access = await ensureAccess();
    try {
      final result = await ref
          .read(jointPurchaseSenderProvider)
          .fetchHistory(access, before: before);
      if (result.outcome == JointPurchaseHistoryOutcome.authFailed) {
        ref.read(syncAccessHolderProvider).clear();
      }
      return result;
    } finally {
      if (ref.mounted) ref.read(jointPurchaseRevisionProvider.notifier).bump();
    }
  }

  /// Tras guardar una participación o un retiro en el teléfono: si hay
  /// acceso vigente, se intenta enviar ya; si no, queda pendiente. No
  /// verifica el acceso ni se espera.
  void jointPurchaseQueued() {
    ref.read(jointPurchaseRevisionProvider.notifier).bump();
    if (ref.read(syncAccessHolderProvider).current != null) {
      unawaited(_jointPurchaseCycle());
    }
  }

  Future<JointPurchaseRunReport> _jointPurchaseRun(
    VerifiedAccess access, {
    required bool includePaused,
    required bool forceList,
  }) async {
    try {
      final report = await ref
          .read(jointPurchaseSenderProvider)
          .run(access, includePaused: includePaused, forceList: forceList);
      if (report.authFailed) ref.read(syncAccessHolderProvider).clear();
      return report;
    } finally {
      if (ref.mounted) ref.read(jointPurchaseRevisionProvider.notifier).bump();
    }
  }

  /// Un ciclo del emisor de convocatorias (E2). Sin [access], usa el
  /// vigente y, si no hay, no hace nada (ni red ni base). Nunca lanza.
  Future<JointPurchaseRunReport?> _jointPurchaseCycle({
    VerifiedAccess? access,
    bool includePaused = false,
  }) async {
    final current = access ?? ref.read(syncAccessHolderProvider).current;
    if (current == null) return null;
    try {
      final report = await ref
          .read(jointPurchaseSenderProvider)
          .run(current, includePaused: includePaused);
      if (report.authFailed) ref.read(syncAccessHolderProvider).clear();
      if (report.changed && ref.mounted) {
        ref.read(jointPurchaseRevisionProvider.notifier).bump();
      }
      return report;
    } on Object {
      return null;
    }
  }

  /// Resultado y estado causal de una intención propia, para resolver un
  /// conflicto.
  Future<OperationView> operationView(String operationId) async {
    final access = await ensureAccess();
    final isCurrent = _readGuard(ref, access);
    try {
      requireCurrentRead(isCurrent);
      final view = await ref
          .read(syncApiProvider)
          .operation(operationId, access.accessToken);
      requireCurrentRead(isCurrent);
      return view;
    } on SyncQueryException catch (error) {
      requireCurrentRead(isCurrent);
      if (error.authRequired || error.forbidden) {
        ref.read(syncAccessHolderProvider).reject(access);
      }
      rethrow;
    }
  }

  /// Una republicación confirmada necesita la ronda que devuelve Central.
  Future<void> refreshNeedRounds() async {
    final access = await ensureAccess();
    await _loadNeedRounds(access);
  }

  Future<void> _loadNeedRounds(VerifiedAccess access) async {
    final isCurrent = _readGuard(ref, access);
    requireCurrentRead(isCurrent);
    final rounds = await ref
        .read(syncApiProvider)
        .needRounds(access.accessToken);
    requireCurrentRead(isCurrent);
    await ref
        .read(centralBindingStoreProvider)
        .saveNeedRounds(access.scope.tenantId, rounds);
    requireCurrentRead(isCurrent);
  }

  /// Lee referencias del mismo titular y revalida sus vínculos locales.
  Future<CentralReferences> readReferences(VerifiedAccess access) async {
    final isCurrent = _readGuard(ref, access);
    try {
      requireCurrentRead(isCurrent);
      final db = ref.read(databaseProvider);
      if ((await OwnerBindingStore(db).activeBinding())?.scope !=
          access.scope) {
        throw const SyncAccessUnavailable('Verifique el acceso del titular.');
      }
      requireCurrentRead(isCurrent);
      final references = await ref
          .read(syncApiProvider)
          .references(access.accessToken);
      if ((await OwnerBindingStore(db).activeBinding())?.scope !=
          access.scope) {
        throw const SyncReadInvalidated();
      }
      requireCurrentRead(isCurrent);
      await ref
          .read(centralBindingStoreProvider)
          .refreshFrom(
            references,
            access.scope.tenantId,
            cacheFor: access.scope,
          );
      try {
        await _loadNeedRounds(access);
      } on SyncQueryException catch (error) {
        // Las referencias siguen disponibles en un servidor que todavía no
        // expone las rondas. Los errores de acceso se tratan más abajo.
        if (error.authRequired || error.forbidden) rethrow;
      }
      requireCurrentRead(isCurrent);
      return references;
    } on SyncQueryException catch (error) {
      requireCurrentRead(isCurrent);
      if (error.authRequired || error.forbidden) {
        ref.read(syncAccessHolderProvider).reject(access);
      }
      rethrow;
    }
  }
}

class SyncAccessUnavailable implements Exception {
  const SyncAccessUnavailable(this.message);
  final String message;
  @override
  String toString() => message;
}

final syncOutboxGatewayProvider = Provider<SyncOutboxGateway>(
  (ref) => ref.watch(syncOutboxStoreProvider),
);

final centralBindingGatewayProvider = Provider<CentralBindingGateway>(
  (ref) => ref.watch(centralBindingStoreProvider),
);

final declaredNeedGatewayProvider = Provider<DeclaredNeedGateway>(
  (ref) => ref.watch(declaredNeedStoreProvider),
);

final consumptionGatewayProvider = Provider<ConsumptionGateway>(
  (ref) => ref.watch(consumptionPublisherProvider),
);

final identificationGatewayProvider = Provider<IdentificationGateway>(
  (ref) => ref.watch(identificationRequestStoreProvider),
);

final jointPurchaseGatewayProvider = Provider<JointPurchaseGateway>(
  (ref) => ref.watch(jointPurchaseStoreProvider),
);
