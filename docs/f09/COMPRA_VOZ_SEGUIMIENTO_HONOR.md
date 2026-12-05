# Seguimiento de Compra por voz en HONOR JDY-LX3P

Este seguimiento conserva la [evaluación anterior del PR #213](https://github.com/Roderich1/AppMovilAgroquimico/pull/213). La APK original y la instalación anterior de evaluación se conservaron. Las compilaciones de esta ronda usan identificadores separados y un origen local sin Backend.

## Diagnóstico sobre los turnos anteriores

Con consentimiento vigente, se encontraron ocho registros en la base local. La pantalla había mostrado siete durante la revisión inicial. La lectura posterior encontró los ocho intentos con texto, incluidos los dos rechazados por intención. Una entrada guarda los textos y propuestas de un borrador al salir. El contador de diagnósticos también incluye abortos y cancelaciones y puede avanzar antes que el guardado de la evidencia. La causa exacta de la diferencia temporal inicial quedó sin observar. La nueva traza numérica vincula cada borrador y el resultado de persistencia con los turnos que aportaron texto, sin registrar su contenido.

| Registro local / turno nativo | Caso | Causa comprobada y tratamiento |
|---|---|---|
| 1 / 1 | Calcio, 3 L a 18 Bs/L | Whisper conservó la cifra y añadió una coma después de la moneda. El intérprete tomaba ese separador como posible palabra de moneda. Ahora lo consume cuando precede a una unidad de precio o a un total explícito. Los separadores dentro de 18,50 se conservan. |
| 2 / 2 | Fosfito, 2 L a 21 Bs/L | El texto contiene «Fofito Claro». La coincidencia aproximada del catálogo ya lo sugiere. Se conserva la elección manual y la cifra dictada. |
| 3 / 1 tras recrear la vista | Total anticipado de 54 Bs | El importe y los 3 L se reconocen. Se mantiene la revisión del importe descrito sólo como total. |
| 4 / 4 | Dos productos, Azufre 80 y Potasio | La transcripción ya contiene 84 como importe y omite el sufijo del catálogo en el nombre. La reproducción permite separar ese fallo acústico del análisis del precio. Al faltar el sufijo numérico, ahora se pide elegir el producto y escribir el precio. Un 84 dictado con un nombre comercial completo conserva el importe. |
| 5 y 6 / 5 y 7 | Total incompatible con el precio por litro | Ambas transcripciones contienen la forma con «y pagué». El clasificador veía compra y pago. Ahora un importe final explícitamente identificado como total puede asociarse a la única línea. Un pago separado sigue fuera del flujo. Si el total no coincide, quedan producto y cantidad, y el precio requiere revisión. |
| 7 / 10 | Precio ausente | El precio permanece vacío y se conservan producto y cantidad. |
| 8 / 11 | Pausa y cantidad ausente | El precio desapareció en la transcripción. Se conserva el producto y se deja pendiente el precio, sin sustituir el texto por una cifra conjeturada. |

La repetición sintética tras editar el precio generaba una línea adicional por el criterio de incorporación del formulario. Ahora una coincidencia idéntica conserva la línea. Si lo dictado difiere, se pregunta qué línea revisar o si se quiere añadir otra. La elección de revisar conserva los valores manuales hasta que la persona resuelva cada campo. La adición explícita admite el mismo producto. Deshacer revierte la aplicación o incorporación elegida.

Las transcripciones originales, las propuestas y las correcciones autorizadas se analizaron como datos privados de la evaluación. Las pruebas de regresión usan frases sintéticas, el informe publica resultados por registro y el repositorio carece del archivo privado. Nunca se reconstruyeron grabaciones.
