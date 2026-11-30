# Presentación

- [screens](screens) reúne pantallas y componentes por función. Compras y aplicaciones tienen su propio `form/` para los pasos y el estado de cada formulario.
- [screens/union](screens/union) contiene Sindicato, vínculos, necesidades, consumo, estimaciones, identificación y convocatorias.
- [widgets](widgets) conserva los controles usados por varias áreas. [theme](theme) define el estilo y [providers/agro_providers.dart](providers/agro_providers.dart) mantiene las lecturas e invalidaciones que cruzan pantallas. [app_shell.dart](app_shell.dart) compone la navegación visible.
- Guarda aquí widgets y estado de interfaz. Las reglas, consultas SQL y clientes HTTP pertenecen a sus capas.
- Pruebas de pantalla y navegación en [test](../../test), agrupadas por función, y [test/app](../../test/app).
