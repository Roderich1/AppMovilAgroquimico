import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart' show compute;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart' show DatabaseExecutor, Transaction;

import '../../domain/sync/identification/identification_models.dart';
import '../../domain/sync/identification/identification_view.dart';
import '../../domain/sync/operation_id.dart'
    show newOperationId, uuidV4Lowercase;
import '../database/app_database.dart';
import '../access/farmer_operation_gate.dart';
import '../catalogs/product_photo_storage.dart' show processLabelPhoto;

export '../../domain/sync/identification/identification_models.dart';

/// Estados de envío de los datos de una solicitud (E1 §5).
class IdentificationRequestStore implements IdentificationGateway {
  IdentificationRequestStore(
    this._database, {
    FarmerOperationGate gate = const FarmerOperationGate.unrestricted(),
    DateTime Function()? clock,
    Random? random,
    Future<Directory> Function()? documents,
  }) : _gate = gate,
       _clock = clock ?? DateTime.now,
       _random = random,
       _documents = documents ?? getApplicationDocumentsDirectory;

  final AppDatabase _database;
  final FarmerOperationGate _gate;
  final DateTime Function() _clock;
  final Random? _random;
  final Future<Directory> Function() _documents;

  static const table = 'product_identification_requests';

  /// Longitud máxima de nombre e ingrediente (contrato E1 §4.1).
  static const maxTextLength = 120;

  String _now() => _clock().toUtc().toIso8601String();

  Future<T> _write<T>(Future<T> Function(Transaction txn) body) =>
      _database.replacement.write(() async {
        _gate.ensureAllowed();
        return (await _database.database).transaction(body);
      });

  /// Crea la solicitud de [productId] con los datos actuales del producto.
  /// Si [sharePhoto], registra el consentimiento `FOTO-1` con la fecha de
  /// ahora y la huella de la foto vigente: sólo esa foto se podrá enviar.
  @override
  Future<IdentificationRequest> create({
    required int productId,
    required bool sharePhoto,
  }) async {
    final requestId = newOperationId(_random);
    await _write((txn) async {
      final owner = await txn.query(
        'owner_bindings',
        columns: ['tenant_id'],
        where: 'ended_at IS NULL',
      );
      if (owner.isEmpty) {
        throw IdentificationRequestException(
          'Elija primero el titular de estos datos para pedir la '
          'identificación al sindicato.',
        );
      }
      final rows = await txn.query(
        'products',
        columns: ['name', 'active_ingredient', 'unit', 'photo_sha256'],
        where: 'id=?',
        whereArgs: [productId],
      );
      if (rows.isEmpty) {
        throw IdentificationRequestException('El producto local no existe.');
      }
      if ((await txn.query(
        'product_bindings',
        columns: ['product_id'],
        where: 'product_id=?',
        whereArgs: [productId],
      )).isNotEmpty) {
        throw IdentificationRequestException(
          'Este producto ya está vinculado con el sindicato.',
        );
      }
      if ((await txn.query(
        table,
        columns: ['request_id'],
        where: 'product_id=?',
        whereArgs: [productId],
      )).isNotEmpty) {
        throw IdentificationRequestException(
          'Ya se pidió la identificación de este producto.',
        );
      }
      final product = rows.single;
      final name = (product['name']! as String).trim();
      final ingredient = (product['active_ingredient'] as String?)?.trim();
      if (name.isEmpty || name.length > maxTextLength) {
        throw IdentificationRequestException(
          'El nombre del producto debe tener entre 1 y $maxTextLength '
          'caracteres. Corríjalo en Catálogos antes de pedir la '
          'identificación.',
        );
      }
      if (ingredient != null && ingredient.length > maxTextLength) {
        throw IdentificationRequestException(
          'El ingrediente activo supera $maxTextLength caracteres. Corríjalo '
          'en Catálogos antes de pedir la identificación.',
        );
      }
      final photoSha = product['photo_sha256'] as String?;
      if (sharePhoto && photoSha == null) {
        throw IdentificationRequestException(
          'El producto no tiene foto de la etiqueta.',
        );
      }
      final now = _now();
      await txn.insert(table, {
        'request_id': requestId,
        'product_id': productId,
        'tenant_id': owner.single['tenant_id']! as String,
        'sent_name': name,
        'sent_active_ingredient': (ingredient?.isEmpty ?? true)
            ? null
            : ingredient,
        'sent_unit': product['unit']! as String,
        'photo_consent_version': sharePhoto ? photoConsentVersion : null,
        'photo_consent_at': sharePhoto ? now : null,
        'photo_sha256_consented': sharePhoto ? photoSha : null,
        'send_status': IdentificationSendStatus.pendingSend,
        'photo_send_status': sharePhoto
            ? IdentificationPhotoStatus.pendingSend
            : IdentificationPhotoStatus.none,
        'created_at': now,
        'updated_at': now,
      });
    });
    return (await byId(requestId))!;
  }

  Future<List<IdentificationRequest>> all([DatabaseExecutor? executor]) async {
    final db = executor ?? await _database.database;
    return (await db.query(
      table,
      orderBy: 'created_at, request_id',
    )).map(IdentificationRequest.fromRow).toList();
  }

  Future<IdentificationRequest?> byId(String requestId) async {
    final rows = await (await _database.database).query(
      table,
      where: 'request_id=?',
      whereArgs: [requestId],
    );
    return rows.isEmpty ? null : IdentificationRequest.fromRow(rows.single);
  }

  @override
  Future<IdentificationRequest?> byProduct(
    int productId, [
    DatabaseExecutor? executor,
  ]) async {
    final db = executor ?? await _database.database;
    final rows = await db.query(
      table,
      where: 'product_id=?',
      whereArgs: [productId],
    );
    return rows.isEmpty ? null : IdentificationRequest.fromRow(rows.single);
  }

  /// Productos activos (como `AgroRepository.products()`) con su solicitud,
  /// en **una sola consulta**: la pantalla de vínculos no suma lecturas.
  @override
  Future<List<ProductWithRequest>> productsWithRequests() async {
    final columns = _columns
        .map((column) => 'r.$column AS r_$column')
        .join(', ');
    final rows = await (await _database.database).rawQuery(
      'SELECT p.*, $columns FROM products p '
      'LEFT JOIN $table r ON r.product_id = p.id '
      'WHERE p.active=1 ORDER BY p.name',
    );
    return [
      for (final row in rows)
        ProductWithRequest(
          {
            for (final entry in row.entries)
              if (!entry.key.startsWith('r_')) entry.key: entry.value,
          },
          row['r_request_id'] == null
              ? null
              : IdentificationRequest.fromRow(row, 'r_'),
        ),
    ];
  }

  static const List<String> _columns = [
    'request_id',
    'product_id',
    'tenant_id',
    'sent_name',
    'sent_active_ingredient',
    'sent_unit',
    'photo_consent_version',
    'photo_consent_at',
    'photo_sha256_consented',
    'send_status',
    'send_attempts',
    'next_attempt_at',
    'last_code',
    'photo_send_status',
    'photo_attempts',
    'photo_next_attempt_at',
    'photo_last_code',
    'server_status',
    'server_product_ref',
    'server_product_name',
    'server_product_unit',
    'server_resolution',
    'server_note',
    'server_note_at',
    'clarification_reply',
    'server_checked_at',
    'created_at',
    'updated_at',
  ];

  /// Solicitudes de [tenantId] con trabajo pendiente: datos por enviar
  /// (también las pausadas por autorización si [includePaused]) o foto por
  /// enviar o retirar. La fecha de reintento la decide el emisor.
  Future<List<IdentificationRequest>> withPendingWork(
    String tenantId, {
    required bool includePaused,
  }) async {
    final rows = await (await _database.database).query(
      table,
      where:
          'tenant_id=? AND (send_status=? OR (send_status=? AND ?=1) OR '
          '(send_status=? AND (photo_send_status IN (?,?) OR '
          '(photo_send_status=? AND photo_next_attempt_at IS NOT NULL))) '
          'OR clarification_reply IS NOT NULL)',
      whereArgs: [
        tenantId,
        IdentificationSendStatus.pendingSend,
        IdentificationSendStatus.authPaused,
        includePaused ? 1 : 0,
        IdentificationSendStatus.received,
        IdentificationPhotoStatus.pendingSend,
        IdentificationPhotoStatus.removePending,
        IdentificationPhotoStatus.failed,
      ],
      orderBy: 'created_at, request_id',
    );
    return rows.map(IdentificationRequest.fromRow).toList();
  }

  /// ¿Hay alguna solicitud de [tenantId]? Sin ninguna, no hay nada que
  /// consultar al sindicato.
  Future<bool> hasAny(String tenantId) async =>
      (await (await _database.database).query(
        table,
        columns: ['request_id'],
        where: 'tenant_id=?',
        whereArgs: [tenantId],
        limit: 1,
      )).isNotEmpty;

  Future<File> clarificationPhoto(String operationId) async {
    if (!uuidV4Lowercase.hasMatch(operationId)) {
      throw IdentificationRequestException(
        'Identificador de respuesta no válido.',
      );
    }
    return File(
      p.join(
        (await _documents()).path,
        'identification_replies',
        '$operationId.jpg',
      ),
    );
  }

  Future<void> _discardReplyPhoto(IdentificationReply? reply) async {
    if (reply?.photoSha == null) return;
    try {
      final file = await clarificationPhoto(reply!.operationId);
      if (await file.exists()) await file.delete();
    } on FileSystemException {
      // La operación ya está guardada. Este archivo privado no se volverá a enviar.
    }
  }

  Future<void> queueClarification({
    required String requestId,
    required String noteAt,
    required String name,
    required String? ingredient,
    String? authorizedPhotoPath,
  }) async {
    final cleanName = name.trim();
    final trimmed = ingredient?.trim() ?? '';
    final cleanIngredient = trimmed.isEmpty ? null : trimmed;
    if (cleanName.isEmpty ||
        cleanName.length > maxTextLength ||
        trimmed.length > maxTextLength) {
      throw IdentificationRequestException(
        'Revise el nombre y el ingrediente. Cada campo admite hasta 120 caracteres.',
      );
    }
    final operationId = newOperationId(_random);
    final photo = authorizedPhotoPath == null
        ? null
        : await compute(
            processLabelPhoto,
            await File(authorizedPhotoPath).readAsBytes(),
          );
    if (photo != null && photo.bytes.length > 2097152) {
      throw IdentificationRequestException(
        'La foto es demasiado grande. Elija otra foto de la etiqueta.',
      );
    }
    final file = photo == null ? null : await clarificationPhoto(operationId);
    IdentificationReply? replaced;
    try {
      replaced = await _write((txn) async {
        final request = await _readRequest(txn, requestId);
        if (request == null ||
            !request.canCompleteInformation ||
            request.serverNoteAt != noteAt) {
          throw IdentificationRequestException(
            'La aclaración cambió. Pulse «Actualizar» y revise la nota vigente.',
          );
        }
        if (photo == null &&
            cleanName == request.sentName &&
            cleanIngredient == request.sentActiveIngredient) {
          throw IdentificationRequestException(
            'Complete algún dato o adjunte la foto de la etiqueta.',
          );
        }
        if (file != null && photo != null) {
          await file.parent.create(recursive: true);
          await file.writeAsBytes(photo.bytes, flush: true);
        }
        final reply = IdentificationReply({
          'contractVersion': 1,
          'operation_id': operationId,
          'note_at': noteAt,
          'local_name': cleanName,
          'active_ingredient': cleanIngredient,
          'unit': request.sentUnit,
          if (photo != null) 'photo_sha256': photo.sha256,
          if (photo != null)
            'photo_consent': {
              'version': photoConsentVersion,
              'accepted_at': _now(),
            },
        });
        await txn.update(
          table,
          {'clarification_reply': reply.encode()},
          where: 'request_id=?',
          whereArgs: [requestId],
        );
        return request.clarificationReply;
      });
    } catch (_) {
      if (file != null && await file.exists()) {
        try {
          await file.delete();
        } on FileSystemException {
          /* Conserva el error original. */
        }
      }
      rethrow;
    }
    await _discardReplyPhoto(replaced);
  }

  Future<IdentificationRequest?> _readRequest(
    DatabaseExecutor db,
    String id,
  ) async {
    final rows = await db.query(table, where: 'request_id=?', whereArgs: [id]);
    return rows.isEmpty ? null : IdentificationRequest.fromRow(rows.single);
  }

  Future<void> retryClarification(String requestId) => _write((txn) async {
    final reply = (await _readRequest(txn, requestId))?.clarificationReply;
    if (reply == null || reply.isTerminal) return;
    await txn.update(
      table,
      {
        'clarification_reply': IdentificationReply(
          reply.body,
          attempts: reply.attempts,
        ).encode(),
      },
      where: 'request_id=?',
      whereArgs: [requestId],
    );
  });

  Future<void> failClarification(
    String requestId,
    IdentificationReply reply,
    String code, {
    DateTime? retryAt,
    bool terminal = false,
  }) => _write((txn) async {
    if ((await _readRequest(txn, requestId))?.clarificationReply?.operationId !=
        reply.operationId)
      return;
    await txn.update(
      table,
      {
        'clarification_reply': IdentificationReply(
          reply.body,
          attempts: reply.attempts + 1,
          retryAt: retryAt?.toUtc().toIso8601String(),
          error: code,
          isTerminal: terminal,
        ).encode(),
      },
      where: 'request_id=?',
      whereArgs: [requestId],
    );
  });

  Future<void> receiveClarification(
    String requestId,
    IdentificationReply reply,
    IdentificationServerView view,
  ) async {
    final changed = await _write((txn) async {
      if ((await _readRequest(
            txn,
            requestId,
          ))?.clarificationReply?.operationId !=
          reply.operationId)
        return false;
      await txn.update(
        table,
        {
          ..._viewValues(view),
          'clarification_reply': null,
          'sent_name': view.localName ?? reply.name,
          'sent_active_ingredient': view.localName == null
              ? reply.ingredient
              : view.activeIngredient,
          if (reply.photoSha != null && view.photoSha256 == reply.photoSha) ...{
            'photo_send_status': IdentificationPhotoStatus.sent,
            'photo_consent_version': photoConsentVersion,
            'photo_consent_at': reply.photoConsentAt,
            'photo_sha256_consented': reply.photoSha,
            'photo_attempts': 0,
            'photo_next_attempt_at': null,
            'photo_last_code': null,
          },
        },
        where: 'request_id=?',
        whereArgs: [requestId],
      );
      return true;
    });
    if (changed) await _discardReplyPhoto(reply);
  }

  Future<void> requestSharedPhotoRemoval(String requestId) =>
      _write((txn) async {
        await txn.update(
          table,
          {
            'photo_send_status': IdentificationPhotoStatus.removePending,
            'photo_next_attempt_at': null,
            'photo_last_code': null,
          },
          where: 'request_id=? AND photo_send_status=?',
          whereArgs: [requestId, IdentificationPhotoStatus.sent],
        );
      });

  /// «Enviar ahora»: lo pendiente queda listo para el próximo envío, sin
  /// esperar el reintento; lo pausado por autorización vuelve a la cola. Un
  /// rechazo o un fallo definitivo de la foto no cambian.
  Future<void> sendNow(String requestId) => _write((txn) async {
    final now = _now();
    await txn.rawUpdate(
      'UPDATE $table SET next_attempt_at=NULL, updated_at=?, '
      'send_status=CASE WHEN send_status=? THEN ? ELSE send_status END '
      'WHERE request_id=? AND send_status IN (?,?)',
      [
        now,
        IdentificationSendStatus.authPaused,
        IdentificationSendStatus.pendingSend,
        requestId,
        IdentificationSendStatus.pendingSend,
        IdentificationSendStatus.authPaused,
      ],
    );
    // Una foto FAILED con fecha de reintento queda vencida AHORA, nunca sin
    // fecha: `photo_next_attempt_at` NULL en FAILED significa fallo
    // definitivo (sin reintento) y la sacaría de la cola (corrección del
    // 2026-11-11, recorrido en emulador).
    await txn.rawUpdate(
      'UPDATE $table SET photo_next_attempt_at='
      'CASE WHEN photo_send_status=? THEN ? ELSE NULL END, updated_at=? '
      'WHERE request_id=? AND (photo_send_status IN (?,?) OR '
      '(photo_send_status=? AND photo_next_attempt_at IS NOT NULL))',
      [
        IdentificationPhotoStatus.failed,
        _clock().toUtc().toIso8601String(),
        now,
        requestId,
        IdentificationPhotoStatus.pendingSend,
        IdentificationPhotoStatus.removePending,
        IdentificationPhotoStatus.failed,
      ],
    );
  });

  // --- Transiciones de los datos ---------------------------------------

  Future<void> markReceived(String requestId) => _update(
    requestId,
    {
      'send_status': IdentificationSendStatus.received,
      'next_attempt_at': null,
      'last_code': null,
    },
    countAttempt: 'send_attempts',
    fromSendStatus: const [
      IdentificationSendStatus.pendingSend,
      IdentificationSendStatus.authPaused,
      IdentificationSendStatus.received,
    ],
  );

  /// Rechazo definitivo: no se reintenta.
  Future<void> markRejected(String requestId, String code) => _update(
    requestId,
    {
      'send_status': IdentificationSendStatus.rejected,
      'next_attempt_at': null,
      'last_code': code,
    },
    countAttempt: 'send_attempts',
    fromSendStatus: const [
      IdentificationSendStatus.pendingSend,
      IdentificationSendStatus.authPaused,
    ],
  );

  /// 401/403: se pausa hasta que el agricultor vuelva a enviar con acceso.
  Future<void> markAuthPaused(String requestId, String code) => _update(
    requestId,
    {
      'send_status': IdentificationSendStatus.authPaused,
      'next_attempt_at': null,
      'last_code': code,
    },
    countAttempt: 'send_attempts',
    fromSendStatus: const [
      IdentificationSendStatus.pendingSend,
      IdentificationSendStatus.authPaused,
    ],
  );

  /// Fallo transitorio: sigue pendiente y se reintenta en [retryAt].
  Future<void> scheduleRetry(String requestId, String code, DateTime retryAt) =>
      _update(
        requestId,
        {
          'send_status': IdentificationSendStatus.pendingSend,
          'next_attempt_at': retryAt.toUtc().toIso8601String(),
          'last_code': code,
        },
        countAttempt: 'send_attempts',
        fromSendStatus: const [
          IdentificationSendStatus.pendingSend,
          IdentificationSendStatus.authPaused,
        ],
      );

  // --- Transiciones de la foto -------------------------------------------

  Future<void> markPhotoSent(String requestId, String sha256) => _update(
    requestId,
    {
      'photo_send_status': IdentificationPhotoStatus.sent,
      'photo_next_attempt_at': null,
      'photo_last_code': null,
    },
    countAttempt: 'photo_attempts',
    fromPhotoStatus: const [
      IdentificationPhotoStatus.pendingSend,
      IdentificationPhotoStatus.failed,
    ],
    // Si la foto autorizada cambió durante el envío, no se marca como
    // enviada la nueva.
    whereConsentedSha: sha256,
  );

  /// Fallo de la foto: con [retryAt] se reintentará; sin él es definitivo.
  /// Los datos de la solicitud no cambian (E1-D12).
  Future<void> markPhotoFailed(
    String requestId,
    String code, {
    DateTime? retryAt,
  }) => _update(
    requestId,
    {
      'photo_send_status': IdentificationPhotoStatus.failed,
      'photo_next_attempt_at': retryAt?.toUtc().toIso8601String(),
      'photo_last_code': code,
    },
    countAttempt: 'photo_attempts',
    fromPhotoStatus: const [
      IdentificationPhotoStatus.pendingSend,
      IdentificationPhotoStatus.failed,
    ],
  );

  /// El retiro pendiente se reintentará en [retryAt].
  Future<void> schedulePhotoRemovalRetry(
    String requestId,
    String code,
    DateTime retryAt,
  ) => _update(
    requestId,
    {
      'photo_next_attempt_at': retryAt.toUtc().toIso8601String(),
      'photo_last_code': code,
    },
    countAttempt: 'photo_attempts',
    fromPhotoStatus: const [IdentificationPhotoStatus.removePending],
  );

  Future<void> markPhotoRemoved(String requestId) => _update(
    requestId,
    {
      'photo_send_status': IdentificationPhotoStatus.removed,
      'photo_next_attempt_at': null,
      'photo_last_code': null,
    },
    countAttempt: 'photo_attempts',
    fromPhotoStatus: const [IdentificationPhotoStatus.removePending],
  );

  Future<void> _update(
    String requestId,
    Map<String, Object?> values, {
    required String countAttempt,
    List<String>? fromSendStatus,
    List<String>? fromPhotoStatus,
    String? whereConsentedSha,
  }) => _write((txn) async {
    final where = StringBuffer('request_id=?');
    final args = <Object?>[requestId];
    if (fromSendStatus != null) {
      where.write(
        ' AND send_status IN (${List.filled(fromSendStatus.length, '?').join(',')})',
      );
      args.addAll(fromSendStatus);
    }
    if (fromPhotoStatus != null) {
      where.write(
        ' AND photo_send_status IN (${List.filled(fromPhotoStatus.length, '?').join(',')})',
      );
      args.addAll(fromPhotoStatus);
    }
    if (whereConsentedSha != null) {
      where.write(' AND photo_sha256_consented=?');
      args.add(whereConsentedSha);
    }
    final assignments = [
      for (final key in values.keys) '$key=?',
      '$countAttempt=$countAttempt+1',
      'updated_at=?',
    ].join(', ');
    await txn.rawUpdate('UPDATE $table SET $assignments WHERE $where', [
      ...values.values,
      _now(),
      ...args,
    ]);
  });

  // --- Vista del sindicato ----------------------------------------------

  /// Aplica una vista del sindicato a la solicitud local con el mismo
  /// `request_id`. Valida la lista cerrada antes de tocar nada: una clave
  /// desconocida lanza [IdentificationViewFormatException] sin escribir.
  /// Devuelve false si no hay solicitud local con ese id.
  Future<bool> applyServerView(Object? json) async =>
      applyParsedView(IdentificationServerView.fromJson(json));

  Future<bool> applyParsedView(IdentificationServerView view) =>
      _write((txn) async {
        final changed = await txn.update(
          table,
          _viewValues(view),
          where: 'request_id=?',
          whereArgs: [view.requestId],
        );
        return changed > 0;
      });

  Map<String, Object?> _viewValues(IdentificationServerView view) => {
    'server_status': view.status,
    'server_product_ref': view.resolution?.productRef,
    'server_product_name': view.resolution?.productName,
    'server_product_unit': view.resolution?.unit,
    'server_resolution': view.resolution?.kind,
    'server_note': view.pendingNote,
    'server_note_at': view.pendingNoteAt,
    'server_checked_at': _now(),
    'updated_at': _now(),
  };

  // --- Foto local (desde AgroRepository, en su transacción) ---------------

  /// Tras guardar una foto nueva de [productId] con huella [newSha]:
  ///
  /// - [share] true: consentimiento `FOTO-1` nuevo con la fecha de ahora,
  ///   la nueva huella autorizada y la foto pendiente de envío.
  /// - [share] false o null (sólo en el teléfono): el sindicato conserva la
  ///   foto que ya tenía. Una foto autorizada que todavía no salió nunca
  ///   deja de estar pendiente, porque ya no existe.
  static Future<void> onPhotoReplaced(
    Transaction txn,
    int productId, {
    required String newSha,
    required bool? share,
    required String now,
  }) async {
    final rows = await txn.query(
      table,
      columns: ['photo_send_status', 'photo_attempts'],
      where: 'product_id=?',
      whereArgs: [productId],
    );
    if (rows.isEmpty) return;
    final status = rows.single['photo_send_status']! as String;
    if (share == true) {
      await txn.update(
        table,
        {
          'photo_consent_version': photoConsentVersion,
          'photo_consent_at': now,
          'photo_sha256_consented': newSha,
          'photo_send_status': IdentificationPhotoStatus.pendingSend,
          'photo_attempts': 0,
          'photo_next_attempt_at': null,
          'photo_last_code': null,
          'updated_at': now,
        },
        where: 'product_id=?',
        whereArgs: [productId],
      );
      return;
    }
    if (status == IdentificationPhotoStatus.pendingSend &&
        rows.single['photo_attempts'] == 0) {
      await txn.update(
        table,
        {
          'photo_send_status': IdentificationPhotoStatus.none,
          'photo_next_attempt_at': null,
          'updated_at': now,
        },
        where: 'product_id=?',
        whereArgs: [productId],
      );
    }
  }

  /// Tras quitar la foto local de [productId]: si pudo llegar al sindicato,
  /// queda el retiro pendiente (`REMOVE_PENDING`); si nunca salió, deja de
  /// estar pendiente.
  static Future<void> onPhotoRemoved(
    Transaction txn,
    int productId, {
    required String now,
  }) async {
    final rows = await txn.query(
      table,
      columns: ['photo_send_status', 'photo_attempts'],
      where: 'product_id=?',
      whereArgs: [productId],
    );
    if (rows.isEmpty) return;
    final status = rows.single['photo_send_status']! as String;
    final attempted = (rows.single['photo_attempts']! as int) > 0;
    final String next;
    if (status == IdentificationPhotoStatus.sent ||
        status == IdentificationPhotoStatus.failed ||
        status == IdentificationPhotoStatus.removePending ||
        (status == IdentificationPhotoStatus.pendingSend && attempted)) {
      next = IdentificationPhotoStatus.removePending;
    } else if (status == IdentificationPhotoStatus.pendingSend) {
      next = IdentificationPhotoStatus.none;
    } else {
      return;
    }
    await txn.update(
      table,
      {
        'photo_send_status': next,
        'photo_attempts': 0,
        'photo_next_attempt_at': null,
        'photo_last_code': null,
        'updated_at': now,
      },
      where: 'product_id=?',
      whereArgs: [productId],
    );
  }
}
