# Persistencia local

- [database/app_database.dart](database/app_database.dart) abre SQLite. [database](database) contiene también esquemas, migraciones y el reemplazo de la base.
- [agro_repository.dart](agro_repository.dart) es la fachada existente de [repositories](repositories). Las operaciones y consultas SQL se agrupan por área. [repository_session.dart](repositories/repository_session.dart) coordina sus transacciones.
- [access](access) guarda identidad y titularidad. [backup](backup) valida y restaura copias. [sync](sync) guarda vínculos, aportes y cola de salida. Facturas, fotos y estimaciones tienen sus adaptadores junto a sus datos.
- Coloca vistas e integraciones HTTP fuera de esta carpeta. Los contratos y las reglas compartidas se localizan en [domain](../domain).
- Pruebas en [test/database](../../test/database), [test/backups](../../test/backups) y las áreas relacionadas.
