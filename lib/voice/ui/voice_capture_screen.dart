import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../presentation/widgets/layout/common.dart';
import '../port/speech_transcription_port.dart';
import '../session/voice_session_controller.dart';
import '../session/voice_session_state.dart';
import '../voice_providers.dart';

/// Pantalla de `EVO-009`: hablar, ver el texto y corregirlo.
///
/// ## Lo que esta pantalla NO hace
///
/// No registra una compra, un pago, una aplicación ni una transferencia. No
/// interpreta lo que se dijo, no busca productos ni personas y no escribe en la
/// base de datos. `Usar este texto` entrega **texto** y lo deja a la vista; la
/// interpretación es `EVO-010` y todavía no existe. La pantalla lo dice de forma
/// explícita, porque un usuario que dicta «compra de cincuenta litros» puede
/// creer razonablemente que algo se guardó.
///
/// ## Honestidad sobre el idioma y el modo sin conexión
///
/// Se **pide** `es-BO` y se muestra el idioma que el motor **aceptó**, que casi
/// nunca será el mismo (`ADR-002` midió que `es-BO` no existe). Del modo sin
/// conexión se muestran por separado la preferencia pedida, el modo avión del
/// aparato, si se llegó a transcribir sin red y si el dato simplemente no se
/// puede consultar. Ninguno de ellos se resume en un «funciona sin internet»
/// que sería falso en la mitad de los aparatos.
class VoiceCaptureScreen extends ConsumerStatefulWidget {
  const VoiceCaptureScreen({super.key});

  @override
  ConsumerState<VoiceCaptureScreen> createState() => _VoiceCaptureScreenState();
}

class _VoiceCaptureScreenState extends ConsumerState<VoiceCaptureScreen>
    with WidgetsBindingObserver {
  late final VoiceSessionController _session;
  final TextEditingController _text = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _session = VoiceSessionController(
      port: ref.read(speechPortFactoryProvider)(),
    );
    _session.addListener(_onSessionChanged);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _session.removeListener(_onSessionChanged);
    // Salir de la pantalla libera el micrófono y el reconocedor. No puede
    // quedar nada escuchando detrás (`EVO-009-REQ-005`).
    _session.dispose();
    _text.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Segundo plano, bloqueo de pantalla, llamada entrante o cambio de
    // aplicación: en todos, el micrófono se suelta. El lado nativo hace lo mismo
    // por su cuenta, porque el proceso puede congelarse antes de llegar aquí.
    if (state != AppLifecycleState.resumed) {
      _session.handleAppPaused();
    }
  }

  void _onSessionChanged() {
    if (!mounted) return;
    final committed = _session.snapshot.committedText;
    // Sólo se toca el campo cuando de verdad cambió: reasignarlo en cada
    // notificación movería el cursor mientras el usuario escribe.
    if (_text.text != committed) {
      _text.value = TextEditingValue(
        text: committed,
        selection: TextSelection.collapsed(offset: committed.length),
      );
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final snapshot = _session.snapshot;
    final theme = Theme.of(context);
    return PageFrame(
      title: 'Ingresar datos por voz',
      subtitle: 'Dicta, revisa y corrige el texto antes de usarlo.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _NoticeCard(snapshot: snapshot),
          const SizedBox(height: 16),
          _MicrophoneButton(
            snapshot: snapshot,
            onStart: _session.startListening,
            onStop: _session.stopListening,
          ),
          const SizedBox(height: 12),
          _StatusPanel(snapshot: snapshot),
          const SizedBox(height: 12),
          _LocalePanel(snapshot: snapshot),
          const SizedBox(height: 12),
          _OfflinePanel(snapshot: snapshot),
          _ReviewSwitch(session: _session),
          if (snapshot.routeFallbackOffered) ...[
            const SizedBox(height: 12),
            _RouteFallbackPanel(
              snapshot: snapshot,
              onAccept: _session.useSystemRecognizer,
              onDecline: _session.declineSystemRecognizer,
            ),
          ] else if (snapshot.errorCode != null) ...[
            const SizedBox(height: 12),
            _ErrorPanel(
              snapshot: snapshot,
              onOpenSettings: _session.openSystemSettings,
            ),
          ],
          const SizedBox(height: 16),
          _PartialPanel(snapshot: snapshot),
          const SizedBox(height: 16),
          Text(
            'Texto de la sesión',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Puedes corregirlo, borrar partes o escribir a mano. Seguir '
            'hablando añade al final y no borra tus correcciones.',
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: 8),
          TextField(
            key: const Key('voz-campo-editable'),
            controller: _text,
            onChanged: _session.editText,
            maxLines: null,
            minLines: 4,
            textInputAction: TextInputAction.newline,
            keyboardType: TextInputType.multiline,
            decoration: const InputDecoration(
              hintText: 'Aquí aparece lo que dictes. También puedes escribir.',
            ),
          ),
          const SizedBox(height: 8),
          _SegmentSummary(
            snapshot: snapshot,
            onUndo: _session.undoLastAutoAppend,
          ),
          const SizedBox(height: 16),
          _Actions(
            snapshot: snapshot,
            onContinue: _session.startListening,
            onStop: _session.stopListening,
            onRetry: _session.retry,
            onDiscard: _session.discard,
            onDeliver: _deliver,
          ),
          if (snapshot.delivered != null) ...[
            const SizedBox(height: 16),
            _DeliveredPanel(delivered: snapshot.delivered!),
          ],
        ],
      ),
    );
  }

  void _deliver() {
    final result = _session.deliver();
    if (result == null || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Texto listo. No se registró ninguna compra, pago ni aplicación.',
        ),
      ),
    );
  }
}

/// La parte de escucha de esta pantalla, para reutilizarla en los borradores
/// de voz (F09, #16): micrófono, estado, idioma, modo sin conexión, el
/// consentimiento antes de usar el reconocedor del sistema, los errores y el
/// texto **provisional**, que se muestra aparte y todavía no cuenta.
///
/// No entrega ni interpreta texto: quien lo usa decide qué hacer con los
/// segmentos ya cerrados de [session].
class VoiceListeningPanel extends StatelessWidget {
  const VoiceListeningPanel({super.key, required this.session});

  final VoiceSessionController session;

  @override
  Widget build(BuildContext context) {
    final snapshot = session.snapshot;
    // Experimento F09: un solo transcriptor por turno. El botón dice
    // «Terminar», no hay texto provisional y el procesamiento es la
    // transcripción entera del turno.
    final wholeTurn = session.engineId == singleTranscriberTurnEngineId;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Aceptado el reconocedor del sistema, el aviso de que puede usar
        // Internet no desaparece mientras se dicta (revisión de A sobre #100).
        if (snapshot.route == TranscriptionEngineRoute.systemDefault) ...[
          Card(
            key: const Key('voz-aviso-servicio-sistema'),
            color: Theme.of(context).colorScheme.tertiaryContainer,
            child: const Padding(
              padding: EdgeInsets.all(12),
              child: Text(
                'Se está usando el servicio de reconocimiento del teléfono, '
                'que podría usar Internet para transcribir. La aplicación no '
                'envía tu voz ni lo que dictas a ningún servidor.',
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],
        _MicrophoneButton(
          snapshot: snapshot,
          onStart: session.startListening,
          onStop: session.stopListening,
          stopLabel: wholeTurn ? 'Terminar' : 'Detener',
        ),
        if (wholeTurn &&
            (snapshot.status.microphoneMayBeOpen ||
                snapshot.status == VoiceSessionStatus.processing))
          Center(
            child: TextButton.icon(
              key: const Key('voz-cancelar-turno'),
              onPressed: () => session.discard(),
              icon: const Icon(Icons.delete_outline),
              label: const Text('Cancelar este turno (descarta el audio)'),
            ),
          ),
        const SizedBox(height: 12),
        _StatusPanel(snapshot: snapshot, wholeTurn: wholeTurn),
        const SizedBox(height: 12),
        _LocalePanel(snapshot: snapshot),
        const SizedBox(height: 12),
        _OfflinePanel(snapshot: snapshot),
        _ReviewSwitch(session: session),
        if (snapshot.routeFallbackOffered) ...[
          const SizedBox(height: 12),
          _RouteFallbackPanel(
            snapshot: snapshot,
            onAccept: session.useSystemRecognizer,
            onDecline: session.declineSystemRecognizer,
          ),
        ] else if (snapshot.errorCode != null) ...[
          const SizedBox(height: 12),
          _ErrorPanel(
            snapshot: snapshot,
            onOpenSettings: session.openSystemSettings,
          ),
        ],
        const SizedBox(height: 12),
        _PartialPanel(snapshot: snapshot, wholeTurn: wholeTurn),
      ],
    );
  }
}

/// Aviso de privacidad y permiso. Es desplazable porque lo es toda la pantalla.
class _NoticeCard extends StatelessWidget {
  const _NoticeCard({required this.snapshot});

  final VoiceSessionSnapshot snapshot;

  @override
  Widget build(BuildContext context) => Card(
    color: Theme.of(context).colorScheme.surfaceContainerHighest,
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.privacy_tip_outlined),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Antes de empezar',
                  style: Theme.of(context).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          const Text(
            'Al tocar el micrófono se te pedirá permiso para grabar. '
            'La aplicación no guarda el audio ni la transcripción: el texto '
            'vive sólo mientras esta pantalla está abierta.',
          ),
          const SizedBox(height: 8),
          const Text(
            'Esta pantalla sólo produce texto. No registra compras, pagos ni '
            'aplicaciones, y no modifica el inventario ni las cuentas.',
          ),
          const SizedBox(height: 8),
          Text(
            snapshot.route == TranscriptionEngineRoute.embedded
                ? 'El reconocimiento lo hace la propia aplicación, dentro de '
                      'tu teléfono, con un modelo de voz en español instalado '
                      'con ella. No usa Internet ni envía tu voz a ningún '
                      'servidor.'
                : snapshot.route == TranscriptionEngineRoute.systemDefault
                // Autorizado por el usuario: la voz de la aplicación sigue sin
                // enviar nada, pero el servicio del teléfono puede usar
                // Internet y decirlo es la mitad del trato. La aplicación sí
                // usa la red para la sesión y la sincronización (F03), así que
                // la frase se acota a la voz.
                ? 'El reconocimiento lo hace el servicio de voz de tu '
                      'teléfono, con preferencia sin conexión. La aplicación no '
                      'envía tu voz ni lo que dictas a ningún servidor, pero '
                      'ese servicio del sistema sí podría usar Internet.'
                : 'El reconocimiento lo hace tu propio teléfono. La aplicación '
                      'no envía tu voz ni lo que dictas a ningún servidor.',
          ),
        ],
      ),
    ),
  );
}

/// El botón grande. Es también el indicador visible de micrófono abierto.
class _MicrophoneButton extends StatelessWidget {
  const _MicrophoneButton({
    required this.snapshot,
    required this.onStart,
    required this.onStop,
    this.stopLabel = 'Detener',
  });

  final VoiceSessionSnapshot snapshot;
  final Future<void> Function() onStart;
  final Future<void> Function() onStop;

  /// Qué dice el botón con el micrófono abierto («Detener»; «Terminar» en el
  /// turno entero, porque ahí termina la grabación y empieza la transcripción).
  final String stopLabel;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final open = snapshot.status.microphoneMayBeOpen;
    // Durante una transición no hay acción: es lo que impide la doble acción sin
    // recurrir a un booleano que pudiera quedarse colgado.
    final enabled = !snapshot.status.isTransition;
    final label = open ? stopLabel : 'Hablar';

    return Center(
      child: Column(
        children: [
          Semantics(
            button: true,
            enabled: enabled,
            label: open
                ? '$stopLabel. El micrófono está escuchando.'
                : 'Hablar. Abre el micrófono.',
            child: SizedBox(
              width: 132,
              height: 132,
              child: Material(
                key: const Key('voz-boton-microfono'),
                color: open ? scheme.error : scheme.primary,
                shape: const CircleBorder(),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: enabled ? (open ? onStop : onStart) : null,
                  child: Opacity(
                    opacity: enabled ? 1 : 0.5,
                    child: Icon(
                      open ? Icons.stop : Icons.mic,
                      size: 56,
                      color: open ? scheme.onError : scheme.onPrimary,
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            label,
            style: Theme.of(context).textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
          if (snapshot.status == VoiceSessionStatus.listening)
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: Text(
                'Micrófono abierto',
                key: Key('voz-indicador-activo'),
              ),
            ),
          // #119: mientras el motor no confirma la apertura, el botón grande
          // está deshabilitado para impedir el doble toque. Sin esta salida,
          // un motor que no contestaba dejaba la pantalla sin ninguna acción.
          if (snapshot.status == VoiceSessionStatus.starting ||
              snapshot.status == VoiceSessionStatus.requestingPermission)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: TextButton.icon(
                key: const Key('voz-cancelar-apertura'),
                onPressed: () => onStop(),
                icon: const Icon(Icons.close),
                label: const Text('Cancelar'),
              ),
            ),
        ],
      ),
    );
  }
}

class _StatusPanel extends StatelessWidget {
  const _StatusPanel({required this.snapshot, this.wholeTurn = false});

  final VoiceSessionSnapshot snapshot;

  /// Turno entero: grabar, transcribir de una vez y revisar.
  final bool wholeTurn;

  /// Un texto por estado. La interfaz nunca deduce el mensaje de un booleano.
  static String describe(VoiceSessionStatus status, {bool wholeTurn = false}) =>
      switch (status) {
        VoiceSessionStatus.idle => 'Listo para empezar',
        VoiceSessionStatus.requestingPermission =>
          'Esperando el permiso de micrófono',
        VoiceSessionStatus.starting => 'Abriendo el micrófono',
        VoiceSessionStatus.listening =>
          wholeTurn ? 'Grabando el turno (máximo 30 s)' : 'Escuchando',
        VoiceSessionStatus.processing =>
          wholeTurn
              ? 'Transcribiendo el turno completo'
              : 'Procesando lo que dijiste',
        VoiceSessionStatus.preview => 'Texto listo para revisar',
        VoiceSessionStatus.stopping =>
          wholeTurn ? 'Terminando la grabación' : 'Deteniendo',
        VoiceSessionStatus.cancelled => 'Sesión descartada',
        VoiceSessionStatus.permissionDenied => 'Permiso de micrófono denegado',
        VoiceSessionStatus.permissionPermanentlyDenied =>
          'Permiso denegado de forma permanente',
        VoiceSessionStatus.languageUnavailable =>
          'Sin español disponible en el motor',
        VoiceSessionStatus.recognizerUnavailable =>
          'Este teléfono no tiene reconocimiento de voz',
        VoiceSessionStatus.recoverableError => 'Error del motor de voz',
        VoiceSessionStatus.fatalError => 'Error del motor de voz',
      };

  @override
  Widget build(BuildContext context) => Row(
    children: [
      const Icon(Icons.info_outline, size: 20),
      const SizedBox(width: 8),
      Expanded(
        child: Text(
          'Estado: ${describe(snapshot.status, wholeTurn: wholeTurn)}',
          key: const Key('voz-estado'),
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
    ],
  );
}

/// Idioma pedido e idioma realmente utilizado, siempre los dos.
class _LocalePanel extends StatelessWidget {
  const _LocalePanel({required this.snapshot});

  final VoiceSessionSnapshot snapshot;

  /// Por qué reconocedor se está escuchando **de verdad**.
  ///
  /// Se muestra el observado, no el pedido: en API 31 se pide el local y el
  /// sistema entrega el predeterminado, y decir lo contrario escondería por
  /// dónde pasa el audio (`DEFECTO-004`).
  static String describeRoute(VoiceSessionSnapshot snapshot) =>
      switch (snapshot.observedRoute) {
        null => 'todavía no se sabe',
        TranscriptionEngineRoute.onDevice =>
          'reconocimiento local del teléfono',
        TranscriptionEngineRoute.systemDefault =>
          'Servicio del sistema — preferencia sin conexión',
        TranscriptionEngineRoute.embedded => 'modelo de voz de la aplicación',
      };

  @override
  Widget build(BuildContext context) {
    final inUse = snapshot.localeInUse;
    if (snapshot.route == TranscriptionEngineRoute.embedded) {
      final availability = snapshot.availability;
      final model = availability?.engineVersion ?? '';
      final review = availability?.reviewModel;
      return Column(
        key: const Key('voz-locale'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Reconocedor: modelo de voz de la aplicación'
            '${model.isEmpty ? '' : ' ($model)'}',
            key: const Key('voz-proveedor'),
          ),
          const Text('Idioma: español'),
          if (review != null)
            Text(
              'Revisión de cada frase: $review',
              style: Theme.of(context).textTheme.bodySmall,
            ),
        ],
      );
    }
    return Column(
      key: const Key('voz-locale'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Reconocedor: ${describeRoute(snapshot)}',
          key: const Key('voz-proveedor'),
        ),
        Text('Idioma solicitado: ${snapshot.requestedLocale}'),
        Text(
          inUse == null
              ? 'Idioma utilizado: todavía no se sabe'
              : 'Idioma utilizado: $inUse',
        ),
        // El recorrido puede ser largo: en el HONOR JDY-LX3P tardó 17,6 s en
        // agotar los diez candidatos. Sin esto la pantalla parecía colgada.
        if (snapshot.isSearchingLocale)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              'Buscando un español que este teléfono admita… '
              '(${snapshot.localeAttempt} de ${snapshot.localeCandidates})',
              key: const Key('voz-buscando-idioma'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        if (snapshot.localeIsFallback)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              'Tu teléfono no tiene ${snapshot.requestedLocale}. Se está '
              'escuchando en $inUse, así que algunas palabras locales pueden '
              'salir mal.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
      ],
    );
  }
}

/// Lo que se sabe —y lo que no— sobre funcionar sin conexión.
class _OfflinePanel extends StatelessWidget {
  const _OfflinePanel({required this.snapshot});

  final VoiceSessionSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final offline = snapshot.offline;
    if (snapshot.route == TranscriptionEngineRoute.embedded) {
      // Aquí no hay preferencia que el sistema pueda ignorar: el modelo está
      // dentro de la app y el camino del audio no toca la red.
      return Column(
        key: const Key('voz-offline'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Funciona sin conexión: el modelo está instalado con la '
            'aplicación y el audio no sale del teléfono.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          Text(switch (offline.airplaneMode) {
            AirplaneMode.on => 'Modo avión: activado.',
            AirplaneMode.off => 'Modo avión: desactivado.',
            AirplaneMode.unknown => 'Modo avión: no se pudo comprobar.',
          }, style: Theme.of(context).textTheme.bodySmall),
        ],
      );
    }
    final lines = <String>[
      if (offline.offlineRequested)
        'Se pide al teléfono transcribir sin conexión. Es una preferencia: el '
            'sistema puede no respetarla.',
      switch (offline.airplaneMode) {
        AirplaneMode.on => 'Modo avión: activado.',
        AirplaneMode.off => 'Modo avión: desactivado.',
        AirplaneMode.unknown => 'Modo avión: no se pudo comprobar.',
      },
      if (offline.observedOffline)
        'Comprobado: aquí se transcribió con el modo avión activado.'
      else
        'Todavía no se ha comprobado que funcione sin conexión en este teléfono.',
      if (!offline.availabilityKnown)
        'Tu versión de Android no permite consultar qué idiomas hay '
            'instalados. No es que no haya: es que no se puede saber sin '
            'intentarlo.',
      if (offline.languageModelPossiblyMissing)
        'Puede faltar el paquete de idioma. La aplicación no descarga nada por '
            'su cuenta: instálalo desde los ajustes de voz de Android si lo '
            'quieres.',
    ];

    return Column(
      key: const Key('voz-offline'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final line in lines)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(line, style: Theme.of(context).textTheme.bodySmall),
          ),
      ],
    );
  }
}

class _ErrorPanel extends StatelessWidget {
  const _ErrorPanel({required this.snapshot, required this.onOpenSettings});

  final VoiceSessionSnapshot snapshot;
  final Future<bool> Function() onOpenSettings;

  /// Qué puede hacer el usuario ante cada fallo. Ninguno bloquea la aplicación:
  /// escribir a mano siempre queda disponible (`EVO-009-REQ-017`).
  static String advice(
    VoiceSessionStatus status, {
    bool systemTried = false,
    bool embedded = false,
    String? detail,
  }) => switch (status) {
    VoiceSessionStatus.recoverableError
        when detail == VoiceSessionController.openTimeoutDetail =>
      'El motor de voz no respondió al abrir el micrófono. Puedes reintentar '
          'o escribir el texto a mano: no perderás lo que ya está escrito.',
    VoiceSessionStatus.recognizerUnavailable when embedded =>
      'El modelo de voz de la aplicación no está disponible en esta '
          'instalación. La aplicación no lo descarga de Internet. Puedes '
          'escribir el texto a mano.',
    VoiceSessionStatus.permissionDenied =>
      'Sin permiso de micrófono no se puede dictar. Puedes concederlo y volver '
          'a intentarlo, o escribir el texto a mano.',
    VoiceSessionStatus.permissionPermanentlyDenied =>
      'Android ya no volverá a preguntar. Abre los ajustes de la aplicación '
          'para conceder el micrófono, o escribe el texto a mano.',
    VoiceSessionStatus.languageUnavailable when systemTried =>
      'No hay reconocimiento en español disponible en este teléfono: ni el '
          'reconocimiento local ni el servicio del sistema lo tienen. Puedes '
          'instalarlo desde los ajustes de voz de Android, o escribir a mano.',
    VoiceSessionStatus.languageUnavailable =>
      'Tu teléfono no tiene ningún español instalado para reconocimiento. '
          'Instálalo desde los ajustes de voz de Android, o escribe a mano.',
    VoiceSessionStatus.recognizerUnavailable =>
      'Este teléfono no ofrece reconocimiento de voz. Puedes seguir usando la '
          'aplicación y escribir el texto a mano.',
    _ =>
      'Puedes reintentar. Si sigue fallando, escribe el texto a mano: no '
          'perderás lo que ya está escrito.',
  };

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      key: const Key('voz-error'),
      color: scheme.errorContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              advice(
                snapshot.status,
                systemTried:
                    snapshot.route == TranscriptionEngineRoute.systemDefault,
                embedded: snapshot.route == TranscriptionEngineRoute.embedded,
                detail: snapshot.errorDetail,
              ),
              style: TextStyle(color: scheme.onErrorContainer),
            ),
            if (snapshot.status ==
                VoiceSessionStatus.permissionPermanentlyDenied) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                key: const Key('voz-abrir-ajustes'),
                onPressed: () => onOpenSettings(),
                icon: const Icon(Icons.settings_outlined),
                label: const Text('Abrir ajustes'),
              ),
            ],
            const SizedBox(height: 8),
            // Diagnóstico: códigos, nunca lo dictado.
            Text(
              'Código: ${snapshot.errorCode?.name ?? '-'}'
              '${snapshot.errorDetail == null ? '' : ' (${snapshot.errorDetail})'}',
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: scheme.onErrorContainer),
            ),
          ],
        ),
      ),
    );
  }
}

/// La confirmación de `DEFECTO-004`, cuando el español local se agota.
///
/// Existe porque el cambio **no puede ser silencioso**. El reconocedor local no
/// usa red; el servicio del sistema puede usarla aunque se le pida lo contrario,
/// y llevar allí el audio de alguien sin avisarle sería decidir por él. Se le
/// dice qué falta, qué se intentaría, qué se seguirá pidiendo y qué riesgo
/// queda; y se le deja la salida de seguir escribiendo.
///
/// La autorización vale **para esta sesión**. No se guarda en ninguna parte.
class _RouteFallbackPanel extends StatelessWidget {
  const _RouteFallbackPanel({
    required this.snapshot,
    required this.onAccept,
    required this.onDecline,
  });

  final VoiceSessionSnapshot snapshot;
  final Future<void> Function() onAccept;
  final Future<void> Function() onDecline;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // Durante una transición no hay acción: es lo que impide la doble pulsación.
    final enabled = !snapshot.status.isTransition;
    return Card(
      key: const Key('voz-fallback-motor'),
      color: scheme.tertiaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'El reconocimiento local no tiene ningún español',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: scheme.onTertiaryContainer,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Se probaron los ${snapshot.localeCandidates} españoles de la '
              'lista con el reconocimiento local de este teléfono y ninguno '
              'está disponible.',
              style: TextStyle(color: scheme.onTertiaryContainer),
            ),
            const SizedBox(height: 8),
            Text(
              'Puede intentarse con el servicio de reconocimiento del teléfono, '
              'que es otro programa del sistema. Se le seguirá pidiendo que '
              'trabaje sin conexión.',
              style: TextStyle(color: scheme.onTertiaryContainer),
            ),
            const SizedBox(height: 8),
            Text(
              'Aviso: eso es una preferencia, no una garantía. El sistema '
              'podría usar Internet para transcribir. La aplicación sigue sin '
              'guardar audio ni transcripciones.',
              style: TextStyle(
                color: scheme.onTertiaryContainer,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  key: const Key('voz-usar-servicio-sistema'),
                  onPressed: enabled ? () => onAccept() : null,
                  icon: const Icon(Icons.record_voice_over_outlined),
                  label: const Text('Usar servicio del teléfono'),
                ),
                OutlinedButton.icon(
                  key: const Key('voz-continuar-escribiendo'),
                  onPressed: enabled ? () => onDecline() : null,
                  icon: const Icon(Icons.keyboard_outlined),
                  label: const Text('Continuar escribiendo'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            // Diagnóstico: códigos, nunca lo dictado.
            Text(
              'Código: ${snapshot.errorCode?.name ?? '-'}'
              '${snapshot.errorDetail == null ? '' : ' (${snapshot.errorDetail})'}',
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: scheme.onTertiaryContainer),
            ),
          ],
        ),
      ),
    );
  }
}

/// Segunda pasada local (#166): sólo aparece si el motor la tiene aquí.
///
/// Se cambia con el micrófono cerrado; vale para el siguiente dictado.
class _ReviewSwitch extends StatelessWidget {
  const _ReviewSwitch({required this.session});

  final VoiceSessionController session;

  @override
  Widget build(BuildContext context) {
    final snapshot = session.snapshot;
    if (snapshot.availability?.reviewModel == null) {
      return const SizedBox.shrink();
    }
    final idle =
        !snapshot.status.microphoneMayBeOpen && !snapshot.status.isTransition;
    return SwitchListTile(
      key: const Key('voz-revision'),
      contentPadding: EdgeInsets.zero,
      value: snapshot.reviewEnabled,
      onChanged: idle ? session.setReviewEnabled : null,
      title: const Text('Revisar cada frase'),
      subtitle: const Text(
        'Un segundo modelo local vuelve a escuchar cada frase y corrige '
        'nombres de productos y personas. Nunca cambia cantidades. Tarda unos '
        'segundos más.',
      ),
    );
  }
}

/// Texto provisional, siempre separado del texto de sesión.
class _PartialPanel extends StatelessWidget {
  const _PartialPanel({required this.snapshot, this.wholeTurn = false});

  final VoiceSessionSnapshot snapshot;

  /// Turno entero: no hay texto provisional; se avisa de ello.
  final bool wholeTurn;

  @override
  Widget build(BuildContext context) {
    final listening = snapshot.status == VoiceSessionStatus.listening;
    if (snapshot.partialText.isEmpty) {
      if (!listening) return const SizedBox.shrink();
      // Abierto y todavía sin texto: que se vea que está escuchando.
      return Container(
        key: const Key('voz-parcial'),
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          wholeTurn
              ? 'Grabando… diga la compra completa, con sus pausas. No hay '
                    'texto provisional: al pulsar «Terminar» se transcribe '
                    'todo el turno de una vez.'
              : 'Escuchando… habla con normalidad; el texto aparece mientras '
                    'hablas.',
          style: Theme.of(context).textTheme.labelMedium,
        ),
      );
    }
    final reviewing = snapshot.reviewing;
    return Container(
      key: const Key('voz-parcial'),
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            reviewing > 0
                ? 'Provisional · revisando '
                      '${reviewing == 1 ? '1 frase' : '$reviewing frases'}…'
                : 'Escuchando (todavía puede cambiar)',
            key: const Key('voz-parcial-etiqueta'),
            style: Theme.of(context).textTheme.labelMedium,
          ),
          const SizedBox(height: 4),
          Text(
            snapshot.partialText,
            style: const TextStyle(fontStyle: FontStyle.italic),
          ),
        ],
      ),
    );
  }
}

class _SegmentSummary extends StatelessWidget {
  const _SegmentSummary({required this.snapshot, required this.onUndo});

  final VoiceSessionSnapshot snapshot;
  final VoidCallback onUndo;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Text(
          'Fragmentos dictados: ${snapshot.segmentCount}'
          '${snapshot.manuallyEdited ? ' · editado a mano' : ''}',
          key: const Key('voz-resumen'),
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ),
      if (snapshot.canUndoAutoAppend)
        TextButton.icon(
          key: const Key('voz-deshacer'),
          onPressed: onUndo,
          icon: const Icon(Icons.undo),
          label: const Text('Deshacer lo último'),
        ),
    ],
  );
}

class _Actions extends StatelessWidget {
  const _Actions({
    required this.snapshot,
    required this.onContinue,
    required this.onStop,
    required this.onRetry,
    required this.onDiscard,
    required this.onDeliver,
  });

  final VoiceSessionSnapshot snapshot;
  final Future<void> Function() onContinue;
  final Future<void> Function() onStop;
  final Future<void> Function() onRetry;
  final Future<void> Function() onDiscard;
  final VoidCallback onDeliver;

  @override
  Widget build(BuildContext context) {
    final status = snapshot.status;
    // Durante una transición todo queda deshabilitado: es la garantía de que no
    // hay doble acción posible.
    final idle = !status.isTransition;
    final open = status.microphoneMayBeOpen;

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        FilledButton.icon(
          key: const Key('voz-seguir'),
          onPressed: idle && !open ? onContinue : null,
          icon: const Icon(Icons.mic_none),
          label: const Text('Seguir hablando'),
        ),
        OutlinedButton.icon(
          key: const Key('voz-detener'),
          onPressed: idle && open ? onStop : null,
          icon: const Icon(Icons.stop_circle_outlined),
          label: const Text('Detener'),
        ),
        OutlinedButton.icon(
          key: const Key('voz-reintentar'),
          onPressed: idle && status.isProblem ? onRetry : null,
          icon: const Icon(Icons.refresh),
          label: const Text('Reintentar'),
        ),
        OutlinedButton.icon(
          key: const Key('voz-descartar'),
          onPressed: idle ? onDiscard : null,
          icon: const Icon(Icons.delete_outline),
          label: const Text('Descartar'),
        ),
        FilledButton.tonalIcon(
          key: const Key('voz-usar'),
          onPressed: idle && snapshot.hasText ? onDeliver : null,
          icon: const Icon(Icons.check),
          label: const Text('Usar este texto'),
        ),
      ],
    );
  }
}

/// Qué pasó al entregar. Sobre todo: **qué no pasó**.
class _DeliveredPanel extends StatelessWidget {
  const _DeliveredPanel({required this.delivered});

  final VoiceSessionText delivered;

  @override
  Widget build(BuildContext context) => Card(
    key: const Key('voz-entregado'),
    color: Theme.of(context).colorScheme.secondaryContainer,
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Texto de la sesión listo',
            style: Theme.of(context).textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          Text(delivered.text),
          const SizedBox(height: 8),
          const Text(
            'No se registró ninguna compra, pago, aplicación ni cambio de '
            'inventario. Interpretar este texto llegará en una versión '
            'posterior.',
          ),
        ],
      ),
    ),
  );
}

/// Etiqueta de la entrada en Operaciones. Se comparte con la prueba de widget
/// para que el nombre no pueda cambiar en un sitio y no en el otro.
const voiceEntryTitle = 'Ingresar datos por voz';

/// Ruta de la pantalla dentro de la sección Operaciones.
const voiceRoutePath = '/voz';
