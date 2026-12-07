import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Avisos de licencia de lo que la APK con voz local distribuye y que el aviso
/// de Flutter (`NOTICES`, paquetes Dart y motor) no cubre: los binarios de
/// whisper.cpp y ggml, y los modelos de voz. Además, el código Java
/// que el plugin `integration_test` (dependencia de desarrollo) mete en las
/// compilaciones que no son release, como la *profile* de «AC F09».
///
/// Los textos están en `assets/licenses/`, copiados byte a byte de su fuente
/// oficial; `assets/licenses/README.md` dice de dónde sale cada uno (URL,
/// versión o commit y SHA-256). Aquí no se escribe ningún texto legal: sólo
/// una nota por componente que dice qué archivo de la APK cubre y su licencia.
@immutable
class ThirdPartyNotice {
  const ThirdPartyNotice({
    required this.package,
    required this.note,
    required this.assets,
    this.onlyOutsideRelease = false,
  });

  /// Nombre con el que aparece en la página de licencias.
  final String package;

  /// Nota de Agrocuentas (no es texto legal).
  final String note;

  /// Textos oficiales, en el orden en que se muestran.
  final List<String> assets;

  /// Sólo viaja en compilaciones debug y profile: el plugin de Gradle de
  /// Flutter no añade las dependencias de desarrollo a release.
  final bool onlyOutsideRelease;
}

const _apache2 = 'assets/licenses/apache-2.0/LICENSE-2.0.txt';
const _viaIntegrationTest = '(vía integration_test, compilación profile)';
const _itNote =
    'No es de Agrocuentas ni de la voz: lo trae el plugin integration_test, '
    'una dependencia de desarrollo que Flutter incluye en las compilaciones '
    'debug y profile, no en release. ';

const thirdPartyNotices = <ThirdPartyNotice>[
  ThirdPartyNotice(
    package: 'whisper.cpp',
    note:
        'Reconocimiento local: libagro_whisper.so, compilada desde '
        'whisper.cpp, commit 52a939a2a762224e255d366c1182b2af4dd1a032, con un '
        'puente JNI de Agrocuentas derivado de su ejemplo para Android. '
        'Licencia MIT.',
    assets: ['assets/licenses/whisper_cpp/LICENSE'],
  ),
  ThirdPartyNotice(
    package: 'ggml',
    note:
        'Bibliotecas de ggml compiladas desde la '
        'copia de ggml incluida en whisper.cpp, commit 52a939a (sincronizada '
        'con ggml, commit e91ded1). Licencia MIT.',
    assets: ['assets/licenses/ggml/LICENSE'],
  ),
  ThirdPartyNotice(
    package: 'Modelo de voz Whisper (OpenAI), formato ggml',
    note:
        'Pesos del modelo Whisper de OpenAI, licencia MIT, convertidos a '
        'formato ggml y publicados en https://huggingface.co/ggerganov/'
        'whisper.cpp (licencia MIT). Modelo multilingüe Small q5_1 '
        '(ggml-small-q5_1.bin).',
    assets: ['assets/licenses/whisper_model/LICENSE'],
  ),
  ThirdPartyNotice(
    package: 'Silero VAD (detección de voz)',
    note:
        'Pesos Silero v6.2.0 convertidos a ggml por ggml-org. '
        'Delimita el habla en modo local.',
    assets: ['assets/licenses/silero_vad/LICENSE'],
  ),
  ThirdPartyNotice(
    package: 'Khronos Vulkan-Headers y SPIRV-Headers',
    note:
        'Encabezados empleados en la compilación experimental de Vulkan. '
        'Se usa la opción MIT para los encabezados Vulkan y se conserva el '
        'aviso de Khronos de spirv.hpp del NDK.',
    assets: [
      'assets/licenses/vulkan_headers/LICENSE.md',
      'assets/licenses/vulkan_headers/MIT.txt',
      'assets/licenses/vulkan_headers/SPIRV-NOTICE',
    ],
  ),
  // Rediseño móvil (2026-11-12): tipografías de la interfaz, dentro de la APK
  // en assets/fonts/. Son instancias estáticas (pesos fijos) de las fuentes
  // variables de google/fonts; el procedimiento está en assets/licenses/
  // README.md. Ninguna declara «Reserved Font Name».
  ThirdPartyNotice(
    package: 'DM Sans (tipografía)',
    note:
        'Tipografía del texto de la interfaz: DMSans-400, -500 y -700.ttf, '
        'instancias estáticas de la fuente variable de google/fonts. SIL Open '
        'Font License 1.1.',
    assets: ['assets/licenses/fonts/dm_sans/OFL.txt'],
  ),
  ThirdPartyNotice(
    package: 'Bricolage Grotesque (tipografía)',
    note:
        'Tipografía de títulos y cifras: BricolageGrotesque-700 y -800.ttf, '
        'instancias estáticas de la fuente variable de google/fonts. SIL Open '
        'Font License 1.1.',
    assets: ['assets/licenses/fonts/bricolage_grotesque/OFL.txt'],
  ),
  ThirdPartyNotice(
    package: 'integration_test, plugin de Flutter 3.47.2 $_viaIntegrationTest',
    note:
        '${_itNote}Su parte Android (dev.flutter.plugins.integration_test) es '
        'del SDK de Flutter, licencia BSD.',
    assets: ['assets/licenses/integration_test/flutter/LICENSE'],
    onlyOutsideRelease: true,
  ),
  ThirdPartyNotice(
    package: 'JUnit 4.12 $_viaIntegrationTest',
    note: '${_itNote}junit:junit:4.12. Eclipse Public License 1.0.',
    assets: [
      'assets/licenses/integration_test/junit/LICENSE-junit.txt',
      'assets/licenses/integration_test/junit/NOTICE.txt',
    ],
    onlyOutsideRelease: true,
  ),
  ThirdPartyNotice(
    package: 'Hamcrest 1.3 $_viaIntegrationTest',
    note:
        '${_itNote}org.hamcrest:hamcrest-core, hamcrest-library y '
        'hamcrest-integration 1.3. Licencia BSD.',
    assets: ['assets/licenses/integration_test/hamcrest/LICENSE.txt'],
    onlyOutsideRelease: true,
  ),
  ThirdPartyNotice(
    package: 'AndroidX Test y Espresso $_viaIntegrationTest',
    note:
        '${_itNote}androidx.test:runner 1.3.0, monitor 1.3.0 y rules 1.2.0; '
        'androidx.test.espresso:espresso-core y espresso-idling-resource '
        '3.3.0. Licencia Apache 2.0.',
    assets: [_apache2],
    onlyOutsideRelease: true,
  ),
  ThirdPartyNotice(
    package: 'Guava 28.1-android y failureaccess 1.0.1 $_viaIntegrationTest',
    note:
        '${_itNote}com.google.guava:guava:28.1-android y failureaccess:1.0.1. '
        'Licencia Apache 2.0.',
    assets: [_apache2],
    onlyOutsideRelease: true,
  ),
  ThirdPartyNotice(
    package: 'J2ObjC Annotations 1.3 $_viaIntegrationTest',
    note:
        '${_itNote}com.google.j2objc:j2objc-annotations:1.3. Licencia Apache '
        '2.0.',
    assets: [_apache2],
    onlyOutsideRelease: true,
  ),
  ThirdPartyNotice(
    package: 'JavaWriter 2.1.1 $_viaIntegrationTest',
    note:
        '${_itNote}com.squareup:javawriter:2.1.1 (Square). Licencia Apache 2.0.',
    assets: [_apache2],
    onlyOutsideRelease: true,
  ),
  ThirdPartyNotice(
    package: 'javax.inject 1 $_viaIntegrationTest',
    note:
        '${_itNote}javax.inject:javax.inject:1. Su repositorio no trae archivo '
        'de licencia: se muestra la cabecera de sus fuentes y el texto de la '
        'licencia Apache 2.0.',
    assets: [
      'assets/licenses/integration_test/javax_inject/Inject.java-cabecera.txt',
      _apache2,
    ],
    onlyOutsideRelease: true,
  ),
  ThirdPartyNotice(
    package: 'Checker Framework compat-qual 2.5.5 $_viaIntegrationTest',
    note:
        '${_itNote}org.checkerframework:checker-compat-qual:2.5.5: sólo '
        'anotaciones, que según este archivo están bajo la licencia MIT.',
    assets: ['assets/licenses/integration_test/checker_framework/LICENSE.txt'],
    onlyOutsideRelease: true,
  ),
  ThirdPartyNotice(
    package: 'Animal Sniffer Annotations 1.18 $_viaIntegrationTest',
    note:
        '${_itNote}org.codehaus.mojo:animal-sniffer-annotations:1.18. Su '
        'repositorio no trae archivo de licencia: se muestra la cabecera MIT '
        'de su fuente.',
    assets: [
      'assets/licenses/integration_test/animal_sniffer/'
          'IgnoreJRERequirement.java-cabecera.txt',
    ],
    onlyOutsideRelease: true,
  ),
];

bool _registered = false;

/// Sólo para pruebas: permite registrar otra vez tras `LicenseRegistry.reset`.
@visibleForTesting
void resetThirdPartyLicensesForTest() => _registered = false;

/// Añade los avisos de [thirdPartyNotices] al `LicenseRegistry` de Flutter.
/// Se puede llamar varias veces: sólo registra la primera.
void registerThirdPartyLicenses({AssetBundle? bundle}) {
  if (_registered) return;
  _registered = true;
  LicenseRegistry.addLicense(() => _entries(bundle ?? rootBundle));
}

Stream<LicenseEntry> _entries(AssetBundle bundle) async* {
  for (final notice in thirdPartyNotices) {
    if (notice.onlyOutsideRelease && kReleaseMode) continue;
    yield LicenseEntryWithLineBreaks([notice.package], notice.note);
    for (final asset in notice.assets) {
      yield LicenseEntryWithLineBreaks([
        notice.package,
      ], await bundle.loadString(asset, cache: false));
    }
  }
}

/// Abre la página de licencias de Flutter con los avisos de terceros.
void showAgroLicenses(BuildContext context) {
  registerThirdPartyLicenses();
  showLicensePage(context: context, applicationName: 'Agrocuentas');
}
