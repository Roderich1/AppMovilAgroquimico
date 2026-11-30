# Pruebas de Mobile

- `flutter test` desde la raíz descubre las pruebas de todas las subcarpetas. Para ejecutar un área usa, por ejemplo, `flutter test test/union/needs`.
- [app](app) cubre arranque, navegación y recorridos que cruzan varias áreas. [database](database) cubre migraciones y persistencia. Las demás carpetas corresponden a la función probada.
- [support](support), [support_rdm](support_rdm) y [support_rdm2](support_rdm2) contienen fixtures y arneses. [voice](voice), [voice_draft](voice_draft) y [voice_evidence](voice_evidence) conservan sus guardas especializadas.
- Coloca aquí pruebas y soporte de pruebas. Las pruebas que necesitan dispositivo permanecen en [integration_test](../integration_test).
- Los comandos de CI y el subconjunto de fechas están en [flutter-ci.yml](../.github/workflows/flutter-ci.yml).
