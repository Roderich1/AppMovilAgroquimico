# Sindicato

- [union_screen.dart](union_screen.dart) abre el área. [union_updates.dart](union_updates.dart) revalida las referencias y notas visibles. [sync_status_screen.dart](sync_status_screen.dart) muestra la cola.
- [bindings](bindings) reúne los vínculos de productos y campañas. [identification](identification) contiene las hojas, fotos y aclaraciones que se abren desde esa pantalla.
- [needs](needs), [joint_purchases](joint_purchases), [consumption](consumption) y [estimation](estimation) contienen las pantallas de cada flujo.
- Aquí van las pantallas y el estado de interfaz. Usa [domain/sync](../../../domain/sync), [data/sync](../../../data/sync) y [services/sync](../../../services/sync) para los contratos, la cola y el envío.
- Pruebas en [test/union](../../../../test/union).
