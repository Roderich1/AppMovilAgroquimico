# Compra por voz con orden flexible

## Origen del fallo

La comparación partió de `fc3593bc02d86096096c1d1afba0aa024c1c98bd`. Antes del cambio fallaron 15 de 19 casos de regresión con texto controlado. «Por litro» y «el litro» funcionaban cuando la línea seguía el orden cantidad → producto → precio. Si el nombre iba primero, el escáner buscaba otro nombre después de la medida y podía perder la línea. Tampoco leía la unidad antes del importe en «el precio por litro fue…». El clasificador rechazaba «pagué» antes de comprobar si la frase describía productos comprados.

| Dictado con Boro Foliar en el catálogo | Resultado con el cambio |
|---|---|
| «Compré Boro Foliar, dos litros, a doce bolivianos el litro» | Boro Foliar, 2 L, 12 BOB/L. |
| «Del Boro Foliar compré dos litros. El precio por litro fue doce bolivianos» | Los mismos campos, aunque la unidad preceda al importe. |
| «Pagué veinticuatro bolivianos en total por dos litros de Boro Foliar, a doce bolivianos el litro» | Los mismos campos después de comprobar `2 × 12 = 24`. |
| «Compré Boro Foliar, dos litros» | Tarjeta editable con precio pendiente. |
| «Compré Boro Foliar, dos litros a doce bolivianos» | Tarjeta con cantidad y pregunta sobre el total o el precio por litro. |
| «Compré Boro Foliar, dos litros a doce bolivianos por litro por un total de veinticinco bolivianos» | Producto y cantidad editables. El importe contradictorio se muestra para revisión, sin prellenar el precio. |

El escáner conserva por separado las cláusulas de precio hasta asociarlas con una línea. Un total global queda por aclarar si hay varios productos. Una cantidad con dos nombres candidatos pide selección. La resolución del catálogo conserva los nombres comerciales con números y las coincidencias aproximadas requieren confirmación. Una frase aislada sobre un pago sigue fuera de Compra por voz. El borrador conserva la transcripción original para el flujo de evidencia existente y el intérprete trabaja con tokens normalizados. Las revisiones pasan por la misma conciliación con el formulario, las correcciones manuales y la confirmación de compra.

## Whisper Small y tiempos

Compra conserva Small multilingüe `q5_1`, `whisper.cpp` `52a939a`, español, haz 5, temperatura 0, CPU con hasta cuatro hilos e inferencia de turno completo. La carga inicial se solapa con la grabación. El diagnóstico ahora cuenta esa primera carga aunque termine antes de pulsar «Terminar». También mide por separado el tiempo dentro del intérprete y el tiempo desde «Terminar» hasta el primer cuadro con cambios editables. El registro contiene tiempos y códigos. Los diagnósticos existentes informan duración del audio, inferencia, silencios inicial y final y bloques descartados de la cola. La captura acepta pausas internas y procesa los bloques que entraron en la cola. «Terminar» pide cerrar el micrófono de inmediato. Queda pendiente medir en un teléfono qué margen necesita ese cierre para evitar perder la última sílaba.

Las monedas, unidades y expresiones de precio van antes de los nombres en la pista, para quedar dentro de los 400 caracteres con catálogos extensos. El ensayo de abajo usa esa pista fija sin cifras esperadas.

### Comparación en PC

Se ejecutaron 18 WAV sintéticos de seis dictados por tres voces de Windows en un i7-13700HX. Cada audio se repitió con haz 1, 3 y 5, en orden intercalado, con el mismo archivo Small, la misma pista y cuatro hilos. La inferencia es la suma de etapas del CLI y la carga corresponde a un proceso nuevo por audio. Los percentiles se expresan en milisegundos. La duración del audio fue 4.735 ms en p50 y 6.630 ms en p95.

| Haz | Carga p50 / p95 | Codificador p50 / p95 | Inferencia p50 / p95 | Campos completos con intérprete anterior → actualizado |
|---|---|---|---|---|
| 1 | 146 / 183 | 2.366 / 2.697 | 2.685 / 3.142 | 6/18 → 12/18 |
| 3 | 141 / 231 | 2.382 / 2.840 | 2.836 / 3.399 | 6/18 → 14/18 |
| 5 | 143 / 156 | 2.381 / 2.611 | 3.018 / 3.185 | 6/18 → 14/18 |

Con haz 5, el intérprete actualizado obtuvo 14/18 en producto, cantidad y unidad, y 15/18 en moneda y precio. La interpretación en PC quedó por debajo de 1 ms de mediana. El resultado de 6/18 → 14/18 procede de aplicar ambos intérpretes a las mismas transcripciones. El haz 1 perdió campos críticos y el haz 3 tuvo un p95 mayor que el haz 5 en esta ronda. La configuración habitual queda en haz 5. Estas mediciones no demuestran una mejora de precisión acústica ni de velocidad en un teléfono.

### Repetir en PC y Android

```powershell
powershell -NoProfile -File tool/voice_local/synth_reference_audio.ps1 <carpeta-audio> tool/voice_local/purchase_turn_cases.tsv
python tool/voice_local/purchase_turn_compare.py <whisper-cli.exe> <ggml-small-q5_1.bin> <carpeta-audio> <resultados.json>
$env:AGRO_PURCHASE_VOICE_RESULTS = '<ruta a resultados.json>'
flutter test --reporter expanded tool/voice_local/score_purchase_turns_test.dart
```

La prueba de Android `flutter test -d <emulador> --dart-define=AGRO_VOICE_DIAG=true integration_test/compra_voz_orden_device_test.dart` alimenta el formulario con texto controlado. Comprueba que se vea la tarjeta, se pueda corregir el precio y se guarde una sola compra con su lote en SQLite después de confirmar. El transporte permanece simulado y el micrófono queda fuera de la comprobación.

Para medir en un teléfono, preparar tres compilaciones equivalentes con `--dart-define=AGRO_VOICE_DIAG=true` y `--dart-define=AGRO_VOICE_DIAG_BEAM=1`, `3` o `5`. En el mismo dispositivo, usar los WAV sintéticos con altavoz a distancia y volumen fijos o grabaciones autorizadas. Alternar configuraciones sobre los mismos dictados, anotar carga en frío y repetir con el modelo cargado. Verificar producto, cantidad, unidad, moneda y precio contra la referencia. Consultar las líneas `voz turno:` y `voz compra:` de `adb logcat` y comparar p50 y p95 del tiempo hasta campos editables. Mantener separadas la transcripción, la propuesta y la corrección. La prueba en emulador y la comparación de PC quedan como evidencias distintas.
