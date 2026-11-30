import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../services/app_log.dart';
import '../../../services/auth/local_owner_credential.dart'
    show OwnerAuthorizationRejected;
import '../../../services/sync/sync_api.dart' show SyncQueryException;
import '../../../domain/numeric_input.dart';

export '../../../domain/numeric_input.dart'
    show
        NumericInputResult,
        NumericInputStatus,
        formatForInput,
        parseNumericInput;
export '../../../domain/labels.dart'
    show
        campaignStatusLabel,
        conceptLabel,
        operationStatusLabel,
        personRoleLabel,
        transactionTypeLabel,
        transferNoDebtLabel,
        transferNoDebtNotice;
export '../../../domain/text_search.dart'
    show matchesSearch, normalizeForSearch;

/// Espacio que el contenido desplazable debe reservar por debajo.
///
/// Lo publica [AppShell] para que **cada pantalla no invente su propio relleno**
/// bajo el `FloatingActionButton` (UIBUG-008/009). Las rutas que viven fuera del
/// shell —los cuatro formularios— no tienen FAB y no encuentran este widget, así
/// que reservan 0.
class ContentInsets extends InheritedWidget {
  const ContentInsets({
    super.key,
    required this.bottomReserve,
    required super.child,
  });

  /// Alto que ocupan el FAB y su margen.
  final double bottomReserve;

  static double of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<ContentInsets>()
          ?.bottomReserve ??
      0;

  @override
  bool updateShouldNotify(ContentInsets oldWidget) =>
      oldWidget.bottomReserve != bottomReserve;
}

class PageFrame extends StatelessWidget {
  const PageFrame({
    super.key,
    required this.title,
    this.subtitle,
    required this.child,
    this.action,
  });
  final String title;
  final String? subtitle;
  final Widget child;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    // Una pantalla a la que se llegó apilando debe ofrecer siempre una salida:
    // sin esto, las de detalle eran callejones sin salida (UIBUG-004A).
    //
    // Se pregunta al ROUTER, no al `Navigator`: con `ShellRoute` la pila que
    // importa es la de go_router, y el `Navigator` más cercano no la refleja.
    // Los cuatro formularios no usan `PageFrame` (tienen `AppBar` propia), así
    // que no aparecen dos flechas.
    //
    // `maybeOf` y no `of`: varias suites montan una pantalla suelta sin router,
    // y una cabecera no debe hacer estallar la pantalla por eso.
    final router = GoRouter.maybeOf(context);
    if (router == null) return _frame(context, null, false);
    // Se recalcula con cada cambio de la pila. Sin esto, si la pantalla se
    // reconstruía con un formulario encima (p. ej. al abrirse el teclado en
    // él), guardaba `canPop` verdadero y, al volver, quedaba una flecha
    // «Volver» que no hacía nada (emulador, 2026-11-05).
    return ListenableBuilder(
      listenable: router.routerDelegate,
      builder: (context, _) => _frame(context, router, router.canPop()),
    );
  }

  Widget _frame(BuildContext context, GoRouter? router, bool canPop) {
    // El contenido termina por encima del FAB y del teclado, en vez de quedar
    // tapado justo al agotarse el scroll (UIBUG-008, UIBUG-009).
    final bottom =
        24 +
        ContentInsets.of(context) +
        MediaQuery.viewInsetsOf(context).bottom;
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(canPop ? 4 : 16, 16, 16, 8),
          sliver: SliverToBoxAdapter(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (canPop)
                  IconButton(
                    tooltip: 'Volver',
                    icon: const Icon(Icons.arrow_back),
                    // `maybePop` del Navigator de la página respeta su
                    // `PopScope`, como el Atrás del sistema: un borrador de
                    // voz empezado pregunta antes de perderse (D1, emulador,
                    // 2026-11-08). `router.pop()` lo saltaba. Si ese
                    // Navigator no puede retroceder (la pila que importa es
                    // la del router), se mantiene `router.pop()` para no
                    // volver a la flecha muerta del 2026-11-05.
                    onPressed: () {
                      final navigator = Navigator.of(context);
                      if (navigator.canPop()) {
                        navigator.maybePop();
                      } else {
                        router!.pop();
                      }
                    },
                  ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // **#97 — el título no se parte dentro de una palabra.**
                      // Con el título y la acción en una fila, la acción
                      // dejaba al título el ancho sobrante: «Sincronización»
                      // salía «Sincronizació / n» en el POCO aun al 100 %. En
                      // un `Wrap` el título conserva su ancho y, si no caben
                      // los dos, la acción baja a la línea siguiente: no se
                      // oculta ni se reduce la escala del texto.
                      // A todo el ancho: sin esto el `Wrap` medía sólo su
                      // contenido y la acción quedaba pegada al título en vez
                      // de a la derecha.
                      SizedBox(
                        width: double.infinity,
                        child: Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 12,
                          runSpacing: 8,
                          children: [
                            Text(
                              title,
                              key: const Key('page-frame-title'),
                              style: Theme.of(context).textTheme.headlineSmall
                                  ?.copyWith(fontWeight: FontWeight.w700),
                            ),
                            if (action != null) action!,
                          ],
                        ),
                      ),
                      if (subtitle != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          subtitle!,
                          style: Theme.of(context).textTheme.bodyLarge,
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(16, 6, 16, bottom),
          sliver: SliverToBoxAdapter(child: child),
        ),
      ],
    );
  }
}

/// Encabezado de sección con una acción opcional (#129).
///
/// Título y acción en una fila con `Expanded` dejaban al título sólo el ancho
/// sobrante, y en 360 dp con la fuente al 130 % «Productos (1)» salía
/// «Producto / s (1)». Como en el título de [PageFrame] (#97), van en un `Wrap`
/// a todo el ancho: el título conserva su ancho natural y, si no caben los dos,
/// la acción baja a la línea siguiente. No se abrevia ni se limita la escala.
class SectionHeading extends StatelessWidget {
  const SectionHeading({super.key, required this.title, this.action});

  final String title;
  final Widget? action;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 12,
      runSpacing: 4,
      children: [
        Text(
          title,
          style: Theme.of(context).textTheme.titleLarge
              ?.copyWith(fontWeight: FontWeight.w700),
        ),
        if (action != null) action!,
      ],
    ),
  );
}

/// Ancho en píxeles lógicos que ocupa [text] con [style] y la escala de fuente
/// vigente en [context] (o [textScaler], si se indica).
///
/// Sirve para que una disposición se decida por lo que mide el texto real con
/// la fuente del dispositivo, y no por un ancho fijo en dp que sólo vale para
/// una fuente y una escala (#129).
double measureText(
  BuildContext context,
  String text,
  TextStyle? style, {
  TextScaler? textScaler,
}) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: Directionality.of(context),
    textScaler: textScaler ?? MediaQuery.textScalerOf(context),
  )..layout();
  final width = painter.width;
  painter.dispose();
  return width;
}

class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.message});
  final IconData icon;
  final String message;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(40),
    child: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 46, color: Theme.of(context).colorScheme.outline),
          const SizedBox(height: 12),
          Text(message, textAlign: TextAlign.center),
        ],
      ),
    ),
  );
}

void showError(BuildContext context, Object error) => showErrorOn(
  ScaffoldMessenger.of(context),
  Theme.of(context).colorScheme.error,
  error,
);

/// Como [showError], con el `ScaffoldMessenger` y el color tomados antes de
/// una espera: el aviso se muestra aunque la pantalla se haya desmontado
/// entretanto (p. ej. si el router la cambia al recalcular el acceso).
void showErrorOn(
  ScaffoldMessengerState messenger,
  Color background,
  Object error,
) {
  // Punto único por el que pasan todos los errores que ve el usuario: es el
  // mejor sitio para dejar rastro sin instrumentar cada pantalla.
  AppLog.error('Error mostrado al usuario', error: error);
  messenger.showSnackBar(
    SnackBar(content: Text(friendlyError(error)), backgroundColor: background),
  );
}

void showSuccess(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}

/// Confirmación para acciones destructivas o contablemente irreversibles.
///
/// Las reversiones ajustan inventario y saldos y no se pueden deshacer desde la
/// interfaz, así que no deben ejecutarse con un solo toque accidental. El
/// [detail] debe describir *qué* registro se ve afectado y *qué* efecto tendrá,
/// para que la confirmación sea informada y no un trámite.
Future<bool> confirmDestructiveAction(
  BuildContext context, {
  required String title,
  required String detail,
  String confirmLabel = 'Revertir',
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: const Icon(Icons.warning_amber_outlined),
        title: Text(title),
        // Rediseño (lámina «Revertir»): las dos salidas a lo ancho, la
        // destructiva en rojo arriba y «Cancelar» debajo.
        content: SingleChildScrollView(child: Text(detail)),
        actionsOverflowDirection: VerticalDirection.down,
        actions: [
          SizedBox(
            width: double.infinity,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: Theme.of(context).colorScheme.error,
                    foregroundColor: Theme.of(context).colorScheme.onError,
                    minimumSize: const Size.fromHeight(52),
                  ),
                  onPressed: () => Navigator.pop(dialogContext, true),
                  child: Text(confirmLabel),
                ),
                const SizedBox(height: 4),
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext, false),
                  child: const Text('Cancelar'),
                ),
              ],
            ),
          ),
        ],
      ),
    ) ??
    false;

/// Interpreta [value] con convenio es-BO: la coma separa decimales y el punto
/// separa miles, igual que la salida de `formatBob`/`formatQuantity`.
///
/// Devuelve `null` si la cadena está vacía, es ambigua o no respeta el
/// convenio. La regla vive en [parseNumericInput] (`lib/domain/numeric_input.dart`,
/// especificada en `docs/44_NUMERIC_INPUT_SPEC.md`); aquí sólo se adapta al
/// `num?` que esperan las pantallas.
num? tryParseDecimal(String value) => parseNumericInput(value).value;

int? tryParseMinor(String value) {
  final parsed = tryParseDecimal(value);
  return parsed == null ? null : (parsed * 100).round();
}

int? tryParseBase(String value) {
  final parsed = tryParseDecimal(value);
  return parsed == null ? null : (parsed * 1000).round();
}

int parseMinor(String value) => tryParseMinor(value) ?? 0;
int parseBase(String value) => tryParseBase(value) ?? 0;

String friendlyError(Object error) {
  // El motivo ya está escrito para la persona; sin el nombre de la clase.
  if (error is OwnerAuthorizationRejected) return error.reason;
  // OE3 (2026-11-03): una consulta al sindicato fallida (p. ej. 404 al
  // resolver un conflicto) llegaba como «SyncQueryException(404, …)». Mismos
  // textos que la pantalla de vínculos para 401/403.
  if (error is SyncQueryException) {
    if (error.forbidden) {
      return 'El sindicato no autorizó esta cuenta o este dispositivo.';
    }
    if (error.authRequired) {
      return 'Se requiere volver a verificar el acceso en línea.';
    }
    return 'No se pudo consultar al sindicato. Sus datos se conservan; '
        'inténtelo más tarde.';
  }
  final message = error.toString().replaceFirst('BusinessRuleException: ', '');
  if (message.contains('FormatException')) {
    return 'Revise los valores numéricos ingresados.';
  }
  if (message.contains('StateError')) {
    return 'Falta seleccionar información requerida.';
  }
  // Los errores de SQLite llegaban al usuario en inglés y con la sentencia
  // dentro (UIBUG-015 / KI-16). El detalle técnico ya queda en el log local, que
  // es donde sirve; aquí se dice qué pasó y qué hacer.
  if (message.contains('DatabaseException') ||
      message.contains('SQLITE') ||
      message.contains('sqlite')) {
    if (message.toUpperCase().contains('UNIQUE')) {
      return 'Ese registro ya existe. Revise los datos e inténtelo de nuevo.';
    }
    if (message.toUpperCase().contains('FOREIGN KEY')) {
      return 'No se puede completar: hay información relacionada que lo impide.';
    }
    return 'No se pudo completar la operación sobre los datos. Inténtelo de '
        'nuevo; si el problema persiste, exporte un respaldo y reinicie.';
  }
  return message;
}
