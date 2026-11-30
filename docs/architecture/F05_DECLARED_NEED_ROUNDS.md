# Rondas e historial de necesidades declaradas

La vigencia es la fecha hasta la que necesita el producto. La app guarda la declaración sin conexión y la envía cuando tiene acceso al sindicato. «Ronda anterior» indica que el sindicato confirmó una ronda posterior para el mismo producto y campaña. La cantidad y el acuse anteriores permanecen en la tarjeta y el historial. «Publicar en la ronda actual» consulta el estado del sindicato, permite elegir una vigencia y pide confirmación. Si otra instalación ya publicó un valor vigente, la app avisa antes de sustituirlo.

SQLite v24 conserva cada versión local con su cantidad, estado, fechas, ronda y referencia de operación, incluso si varias ediciones pendientes comparten un envío. En bases anteriores solo se completa la vigencia y la ronda del último estado activo que puede relacionarse con su versión. Los datos históricos sin evidencia quedan vacíos.
## Contrato de sincronización

Mobile consulta `GET /api/v1/sync/v1/need-rounds` con el titular vigente y guarda la última ronda conocida por sindicato, campaña, producto y unidad. Sin una ronda confirmada muestra «Ronda sin confirmar». La consulta de referencias no crea envíos. Si llega un rechazo `ROUND_STALE` para una operación pendiente, sigue disponible la conciliación de esa operación.

Para volver a publicar una declaración aceptada de otra ronda se usa `GET /api/v1/sync/v1/operations/{id}`. Si Central la archivó, se crea un `PUBLISH` para la nueva ronda. Si hay un valor activo de la misma cuenta, se pide confirmación y el nuevo `SUPERSEDE` usa el antecesor devuelto por Central. Una divergencia posterior se resuelve mediante la causalidad habitual de Sync v1.

Una sucesora que todavía no salió conserva su identificador, cantidad, vigencia y ronda cuando Central rechaza a su antecesora. Una operación ya intentada conserva su documento de envío. `CANCEL` sigue enviando las referencias y la unidad sin cantidad, vigencia ni ronda.
