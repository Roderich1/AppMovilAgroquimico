import '../../../../domain/sync/identification/identification_models.dart';

/// Alcance de los respaldos (F08) respecto de la foto de la etiqueta (E1,
/// limitación B del 2026-11-11): el respaldo privado y la copia local llevan
/// la base de datos y las fotos de factura, NO las fotos de etiqueta. Se dice
/// en cada pantalla de respaldo y en la hoja de la foto; no se amplía F08.
const String labelPhotosNotInBackups =
    'Las fotos de etiqueta de los productos no se incluyen en los respaldos: '
    'después de restaurar una copia habrá que volver a tomarlas.';

/// Motivo legible de un código de rechazo o de fallo (E1 §4.1). Nunca
/// muestra datos del cuerpo recibido.
String identificationReason(String? code) => switch (code) {
  'CLARIFICATION_CHANGED' =>
    'el sindicato cambió la aclaración. Pulse «Actualizar»',
  'CLARIFICATION_RESPONSE_EMPTY' =>
    'hace falta completar un dato o adjuntar la etiqueta',
  'CLARIFICATION_RESPONSE_CONFLICT' =>
    'la respuesta ya se registró con otros datos. Pulse «Actualizar»',
  'REQUEST_ALREADY_LINKED' => 'el sindicato ya identificó el producto',
  'PAYLOAD_INVALID' => 'los datos no tienen el formato esperado',
  'UNIT_UNSUPPORTED' => 'la unidad no es L ni KG',
  'UNIT_IMMUTABLE' => 'la unidad no puede cambiar',
  'REQUEST_ID_CONFLICT' => 'el identificador de la solicitud ya está en uso',
  'IMAGE_INVALID' => 'la imagen no es válida',
  'IMAGE_TOO_LARGE' => 'la imagen es demasiado grande',
  'PHOTO_CONSENT_REQUIRED' => 'falta el consentimiento de la foto',
  'PHOTO_MISSING' => 'la foto autorizada ya no está en este teléfono',
  _ => 'el sindicato no la aceptó',
};

String identificationClarificationStatus(IdentificationReply reply) {
  if (reply.error == null) {
    return reply.photoSha == null
        ? 'Respuesta pendiente de envío'
        : 'Respuesta y foto pendientes de envío';
  }
  if (reply.error == 'AUTH_REQUIRED')
    return 'Respuesta pendiente: verifique el acceso para reenviarla.';
  if (reply.isTerminal)
    return 'Respuesta sin enviar: ${identificationReason(reply.error)}.';
  return reply.photoSha == null
      ? 'La respuesta sigue guardada. Puede reintentar.'
      : 'El envío de la respuesta con foto falló. Puede reintentar.';
}

/// Textos de estado de una solicitud (contrato E1 §5.6), en orden. Nunca
/// «Enviado» para una solicitud que sólo existe en el teléfono: «Recibida»
/// sólo aparece tras la respuesta del sindicato.
List<String> identificationChips(IdentificationRequest request) => [
  ...switch (request.sendStatus) {
    IdentificationSendStatus.pendingSend ||
    IdentificationSendStatus.authPaused => const ['Pendiente de envío'],
    IdentificationSendStatus.rejected => [
      'Rechazada: ${identificationReason(request.lastCode)}',
    ],
    _ =>
      request.isLinked
          ? ['Identificado como “${request.serverProductName}”']
          : [
              'Recibida por el sindicato',
              if (request.serverStatus == 'PENDING') 'Esperando identificación',
            ],
  },
  ...switch (request.photoSendStatus) {
    IdentificationPhotoStatus.pendingSend => const ['Foto pendiente de envío'],
    IdentificationPhotoStatus.sent => const ['Foto enviada'],
    IdentificationPhotoStatus.failed =>
      request.photoRetryable
          ? const ['Foto no enviada (se reintentará)']
          : ['Foto no enviada: ${identificationReason(request.photoLastCode)}'],
    IdentificationPhotoStatus.removePending => const [
      'Retiro de la foto pendiente de envío',
    ],
    IdentificationPhotoStatus.removed => const ['Foto retirada'],
    _ => const <String>[],
  },
];

/// ¿Tiene sentido «Enviar ahora»? Datos pendientes o pausados, o una foto
/// pendiente, con reintento o con el retiro pendiente.
bool identificationCanSendNow(IdentificationRequest request) =>
    request.sendStatus == IdentificationSendStatus.pendingSend ||
    request.sendStatus == IdentificationSendStatus.authPaused ||
    (request.sendStatus == IdentificationSendStatus.received &&
        (request.photoSendStatus == IdentificationPhotoStatus.pendingSend ||
            request.photoSendStatus ==
                IdentificationPhotoStatus.removePending ||
            request.photoRetryable));

/// «Identificado por el sindicato como “X” (L)», o null si no lo está.
String? identificationLinkedText(IdentificationRequest request) =>
    request.isLinked
    ? 'Identificado por el sindicato como “${request.serverProductName}”'
          '${request.serverProductUnit == null ? '' : ' (${request.serverProductUnit})'}'
    : null;
