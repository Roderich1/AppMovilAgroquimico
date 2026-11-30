# Composición de la app

- [main.dart](../main.dart) arranca Flutter. [app.dart](app.dart) compone el árbol de providers y las rutas.
- [local_data_providers.dart](local_data_providers.dart), [installation_access.dart](installation_access.dart) y [operation_mode_controller.dart](operation_mode_controller.dart) conectan dependencias y estado de la instalación. [guarded_restore.dart](guarded_restore.dart) coordina el cambio de base e invalidación de ese estado.
- La interfaz y los repositorios viven en sus propias capas. Aquí corresponde el cableado de alcance global.
- Pruebas en [test/app](../../test/app), [test/access](../../test/access) y [test/backups](../../test/backups).
