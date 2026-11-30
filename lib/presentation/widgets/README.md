# Componentes visuales compartidos

- [agro_ui.dart](agro_ui.dart) es la entrada existente al sistema visual. [layout](layout) contiene marcos, cabeceras y filas reutilizadas en varias áreas. [forms](forms) contiene selectores, avisos y el acceso común para registrar.
- Si un componente pertenece a una sola función, colócalo con sus pantallas. Los datos y las reglas se resuelven fuera de esta carpeta.
- Pruebas en [test/presentation](../../../test/presentation) y en los flujos de [test/app](../../../test/app).
