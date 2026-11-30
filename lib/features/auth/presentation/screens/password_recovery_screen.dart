import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/widgets/auth_panel.dart';
import '../validators/auth_validators.dart';

class PasswordRecoveryScreen extends StatefulWidget {
  const PasswordRecoveryScreen({
    super.key,
    required this.initialEmail,
    required this.onRequest,
  });

  final String initialEmail;
  final Future<void> Function(String email, String? redirectTo) onRequest;

  @override
  State<PasswordRecoveryScreen> createState() => _PasswordRecoveryScreenState();
}

class _PasswordRecoveryScreenState extends State<PasswordRecoveryScreen> {
  final _formKey = GlobalKey<FormState>();
  late final _email = TextEditingController(text: widget.initialEmail);
  bool _sending = false;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_sending || !_formKey.currentState!.validate()) return;
    setState(() => _sending = true);
    try {
      final redirectTo = kIsWeb
          ? Uri.base.resolve(Uri.base.path).toString()
          : null;
      await widget.onRequest(_email.text.trim(), redirectTo);
      if (!mounted) return;
      _showMessage(
        context,
        'Si el correo está registrado, recibirás un enlace. Ábrelo en el mismo navegador.',
      );
    } on AuthException catch (error) {
      if (!mounted) return;
      _showMessage(context, switch (error.code) {
        'over_email_send_rate_limit' || 'over_request_rate_limit' =>
          'Espera un momento antes de solicitar otro enlace.',
        _ => 'No pudimos enviar el enlace. Inténtalo de nuevo.',
      });
    } catch (_) {
      if (mounted) {
        _showMessage(
          context,
          'No pudimos enviar el enlace. Revisa tu conexión.',
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Recuperar contraseña')),
      body: AuthPanel(
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(
                  labelText: 'Correo electrónico',
                ),
                validator: AuthValidators.validarCorreo,
              ),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: _sending ? null : _send,
                child: Text(_sending ? 'Enviando…' : 'Enviar enlace'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class NewPasswordScreen extends StatefulWidget {
  const NewPasswordScreen({
    super.key,
    required this.onSave,
    required this.onCancel,
  });

  final Future<void> Function(String password) onSave;
  final Future<void> Function() onCancel;

  @override
  State<NewPasswordScreen> createState() => _NewPasswordScreenState();
}

class _NewPasswordScreenState extends State<NewPasswordScreen> {
  final _formKey = GlobalKey<FormState>();
  final _password = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action, String failure) async {
    setState(() => _busy = true);
    try {
      await action();
    } on AuthException catch (error) {
      if (!mounted) return;
      _showMessage(context, switch (error.code) {
        'same_password' => 'Elige una contraseña distinta a la anterior.',
        'weak_password' => 'Supabase requiere una contraseña más segura.',
        _ => failure,
      });
    } catch (_) {
      if (mounted) _showMessage(context, failure);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    if (_busy || !_formKey.currentState!.validate()) return;
    await _run(
      () => widget.onSave(_password.text),
      'No pudimos cambiar la contraseña. Inténtalo de nuevo.',
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Nueva contraseña')),
      body: AuthPanel(
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                controller: _password,
                obscureText: true,
                enableSuggestions: false,
                autocorrect: false,
                decoration: const InputDecoration(
                  labelText: 'Nueva contraseña',
                ),
                validator: AuthValidators.validarPassword,
              ),
              const SizedBox(height: 16),
              TextFormField(
                obscureText: true,
                enableSuggestions: false,
                autocorrect: false,
                decoration: const InputDecoration(
                  labelText: 'Confirma tu contraseña',
                ),
                validator: (value) =>
                    AuthValidators.validarConfirmacion(_password.text, value),
              ),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: _busy ? null : _save,
                child: const Text('Guardar contraseña'),
              ),
              TextButton(
                onPressed: _busy
                    ? null
                    : () => _run(
                        widget.onCancel,
                        'No pudimos cerrar la sesión. Inténtalo de nuevo.',
                      ),
                child: const Text('Cancelar'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

void _showMessage(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}
