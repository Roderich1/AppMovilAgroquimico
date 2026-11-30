# Dominio

- Reglas, modelos de lectura y contratos usados por presentación y datos. [agro_gateway.dart](agro_gateway.dart) declara el contrato general. [models.dart](models.dart) y [read_models.dart](read_models.dart) contienen tipos que cruzan áreas.
- [accounts](accounts), [access](access), [campaigns](campaigns), [inventory](inventory), [backups](backups) y [farms](farms) reúnen las reglas de esos flujos. [sync](sync) conserva los contratos de sincronización y separa sus proyecciones por función.
- Coloca widgets en presentación y adaptadores SQLite, HTTP y plataforma en sus capas.
- Pruebas en [test/domain](../../test/domain) y en las carpetas de cada flujo, por ejemplo [test/accounts](../../test/accounts) y [test/union](../../test/union).
