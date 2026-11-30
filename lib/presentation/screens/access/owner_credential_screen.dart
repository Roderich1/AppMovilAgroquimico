import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../domain/access/installation_access.dart';
import '../../../app/installation_access.dart';
import '../../../services/auth/local_owner_credential.dart';
import '../../../services/auth/local_owner_credential_providers.dart';
import '../../widgets/agro_ui.dart';

/// Configuración opcional del PIN desde Ajustes y datos.
class OwnerCredentialScreen extends ConsumerStatefulWidget {
  const OwnerCredentialScreen({super.key});

  @override
  ConsumerState<OwnerCredentialScreen> createState() =>
      _OwnerCredentialScreenState();
}

class _OwnerCredentialScreenState extends ConsumerState<OwnerCredentialScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _pin = TextEditingController();
  final _pinConfirmation = TextEditingController();
  OnlineOwnerProof? _proof;
  OwnerBindingContext? _binding;
  bool _busy = false;
  String? _message;
  bool _done = false;

  @override
  void dispose() {
    for (final c in [_email, _password, _pin, _pinConfirmation]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _verifyOnline() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final binding = await ref.read(ownerBindingContextReaderProvider)();
      if (!mounted) return;
      if (binding == null) {
        setState(
          () => _message = 'No hay un titular vinculado en este teléfono.',
        );
        return;
      }
      final proof = await ref
          .read(ownerOnlineVerificationProvider)
          .verify(
            email: _email.text.trim(),
            password: _password.text,
            binding: binding,
          );
      if (!mounted) return;
      setState(() {
        _binding = binding;
        _proof = proof;
        _message = proof == null
            ? 'No se pudo acreditar al titular en línea. Revise la cuenta, la '
                  'contraseña y la conexión, o espere un momento si el teléfono '
                  'se está sincronizando, y vuelva a intentarlo.'
            : null;
      });
    } finally {
      if (mounted) {
        _password.clear();
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _enroll() async {
    final binding = _binding;
    if (_busy || _proof == null || binding == null) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final current = await ref.read(ownerBindingContextReaderProvider)();
      if (!mounted) return;
      if (!_sameOwner(binding, current)) {
        setState(() {
          _proof = null;
          _binding = null;
          _message = 'Cambió el titular. Confirme la cuenta nuevamente.';
        });
        return;
      }
      await ref
          .read(localOwnerCredentialProvider)
          .enroll(
            pin: _pin.text,
            pinConfirmation: _pinConfirmation.text,
            proof: _proof,
            binding: binding,
          );
      if (!mounted) return;
      setState(() {
        _done = true;
        _message = 'PIN del titular configurado. Funciona sin conexión.';
      });
    } on CredentialException catch (error) {
      if (mounted) setState(() => _message = error.message);
    } finally {
      if (mounted) {
        _pin.clear();
        _pinConfirmation.clear();
        setState(() => _busy = false);
      }
    }
  }

  /// Vía (b): la forma y la igualdad del PIN se comprueban antes de tocar la
  /// acreditación, para que un error de tecleo no la gaste.
  void _leave() {
    if (_busy) return;
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/');
    }
  }

  Widget _pinField(TextEditingController c, String label, Key key) => TextField(
    key: key,
    controller: c,
    enabled: !_busy,
    obscureText: true,
    keyboardType: TextInputType.number,
    maxLength: 6,
    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
    enableSuggestions: false,
    autocorrect: false,
    decoration: InputDecoration(labelText: label, counterText: ''),
  );

  @override
  Widget build(BuildContext context) {
    final activated =
        ref.watch(installationAccessProvider) ==
        InstallationAccessState.activated;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Scaffold(
        appBar: const AgroAppBar(title: 'PIN del titular'),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              AgroGroup(
                children: [
                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: Text(
                      'Configurar un PIN es opcional. Las operaciones locales se '
                      'confirman en la pantalla de cada acción, también sin conexión. '
                      'El PIN no se guarda en el '
                      'respaldo y no sirve para descifrar copias: la clave de '
                      'recuperación del respaldo es otra.',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              AgroGroup(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (!activated)
                          const Text(
                            'Para configurar o restablecer el PIN, la instalación debe '
                            'estar activada con la sesión del titular disponible.',
                            key: Key('pin-requires-activated'),
                          )
                        else if (_done)
                          Text(_message ?? '', key: const Key('pin-done'))
                        else if (_proof == null) ...[
                          const Text(
                            'Primero confirme la cuenta del titular en línea.',
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            key: const Key('pin-email'),
                            controller: _email,
                            enabled: !_busy,
                            keyboardType: TextInputType.emailAddress,
                            autocorrect: false,
                            enableSuggestions: false,
                            decoration: const InputDecoration(
                              labelText: 'Correo',
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            key: const Key('pin-password'),
                            controller: _password,
                            enabled: !_busy,
                            obscureText: true,
                            enableSuggestions: false,
                            autocorrect: false,
                            decoration: const InputDecoration(
                              labelText: 'Contraseña',
                            ),
                          ),
                          const SizedBox(height: 12),
                          FilledButton(
                            key: const Key('pin-verify-online'),
                            onPressed: _busy ? null : _verifyOnline,
                            child: const Text('Confirmar en línea'),
                          ),
                        ] else ...[
                          const Text(
                            'Elija un PIN de 6 dígitos que no sea una secuencia.',
                          ),
                          const SizedBox(height: 12),
                          _pinField(_pin, 'PIN', const Key('pin-new')),
                          const SizedBox(height: 12),
                          _pinField(
                            _pinConfirmation,
                            'Repita el PIN',
                            const Key('pin-confirm'),
                          ),
                          const SizedBox(height: 12),
                          FilledButton(
                            key: const Key('pin-save'),
                            onPressed: _busy ? null : _enroll,
                            child: const Text('Guardar PIN'),
                          ),
                        ],
                        if (_busy) const LinearProgressIndicator(),
                        if (_message != null && !_done) ...[
                          const SizedBox(height: 12),
                          Text(_message!, key: const Key('pin-message')),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              TextButton(
                key: const Key('pin-back'),
                onPressed: _busy ? null : _leave,
                child: const Text('Volver'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

bool _sameOwner(OwnerBindingContext binding, OwnerBindingContext? current) =>
    current?.bindingId == binding.bindingId &&
    current?.personId == binding.personId &&
    current?.scope == binding.scope;

/// Confirma una acción local con el vínculo vigente de esta instalación.
Future<OwnerAuthorization?> requestLocalOwnerConfirmation(
  BuildContext context,
  WidgetRef ref, {
  required AuthorizationPurpose purpose,
  required String subjectRef,
  required String title,
  required String effects,
  Future<String?> Function()? revalidate,
}) async {
  final readBinding = ref.read(ownerBindingContextReaderProvider);
  final binding = await readBinding();
  if (!context.mounted) return null;
  if (binding == null) {
    await _showConfirmationUnavailable(
      context,
      title,
      'Active la aplicación y elija al titular.',
    );
    return null;
  }
  try {
    return await ref
        .read(localOwnerCredentialProvider)
        .confirmLocally(
          purpose: purpose,
          subjectRef: subjectRef,
          binding: binding,
          confirm: () async {
            final confirmed = await showDialog<bool>(
              context: context,
              builder: (dialogContext) => AlertDialog(
                title: Text(title),
                content: Text(effects),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(dialogContext),
                    child: const Text('Cancelar'),
                  ),
                  FilledButton(
                    key: const Key('local-confirm-action'),
                    onPressed: () => Navigator.pop(dialogContext, true),
                    child: const Text('Confirmar'),
                  ),
                ],
              ),
            );
            if (confirmed != true || !context.mounted) return false;
            String? blocked;
            try {
              blocked = await revalidate?.call();
              if (!_sameOwner(binding, await readBinding())) {
                blocked = 'cambió el titular. Abra la operación de nuevo';
              }
            } on Object {
              blocked = 'no se pudo comprobar el estado de la operación';
            }
            if (!context.mounted) return false;
            if (blocked != null) {
              await _showConfirmationUnavailable(
                context,
                title,
                'No se puede continuar: $blocked.',
              );
              return false;
            }
            return true;
          },
        );
  } on OwnerAuthorizationRejected catch (error) {
    if (context.mounted) {
      await _showConfirmationUnavailable(context, title, error.reason);
    }
    return null;
  }
}

Future<void> _showConfirmationUnavailable(
  BuildContext context,
  String title,
  String message,
) => showDialog<void>(
  context: context,
  builder: (dialogContext) => AlertDialog(
    title: Text(title),
    content: Text(message),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(dialogContext),
        child: const Text('Volver'),
      ),
    ],
  ),
);
