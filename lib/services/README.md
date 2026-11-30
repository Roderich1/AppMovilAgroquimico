# Servicios e integraciones

- [auth](auth) contiene acceso, sesión segura y credenciales locales. [backup](backup) recupera y envía copias remotas. [estimation](estimation) consulta estimaciones. [reports](reports) genera y guarda exportaciones.
- [sync/sync_providers.dart](sync/sync_providers.dart) ensambla el ciclo de sincronización, [sync/sync_worker.dart](sync/sync_worker.dart) procesa la cola y [sync/sync_read.dart](sync/sync_read.dart) consulta referencias. Identificación y convocatorias tienen clientes y remitentes propios en [sync](sync).
- Conserva aquí la comunicación y los servicios de plataforma. Las pantallas están en presentación y las consultas SQLite en datos.
- Pruebas en [test/access](../../test/access), [test/backups](../../test/backups), [test/union](../../test/union) y [test/reports](../../test/reports).
