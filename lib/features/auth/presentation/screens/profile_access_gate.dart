import 'package:flutter/material.dart';

import '../../../../core/widgets/auth_panel.dart';
import 'role_selection_screen.dart';

class ProfileAccessGate extends StatefulWidget {
  const ProfileAccessGate({
    super.key,
    required this.userId,
    required this.selectedRole,
    required this.loadProfile,
    required this.onSignOut,
    required this.authorizedBuilder,
    this.adminBuilder,
  });

  final String? userId;
  final AccessRole? selectedRole;
  final Future<Map<String, dynamic>?> Function() loadProfile;
  final Future<void> Function() onSignOut;
  final WidgetBuilder authorizedBuilder;

  /// Opcional: pantalla propia para administradores. Si no se indica,
  /// el administrador entra por [authorizedBuilder] como los demás roles.
  final WidgetBuilder? adminBuilder;

  @override
  State<ProfileAccessGate> createState() => _ProfileAccessGateState();
}

class _ProfileAccessGateState extends State<ProfileAccessGate> {
  late Future<Map<String, dynamic>?> _profileFuture;
  bool _closing = false;
  String? _actionError;

  /// Roles de la base de datos que puede usar cada opción de acceso.
  /// `comercio` entra por la opción Cliente.
  static final Map<String, Set<String>> _rolesPorAcceso = {
    'cliente': {'cliente', 'comercio'},
    'propietario': {'propietario'},
    'barbero': {'barbero'},
  };

  static const Set<String> _rolesConAcceso = {
    'cliente',
    'comercio',
    'propietario',
    'barbero',
    'admin',
  };

  @override
  void initState() {
    super.initState();
    _profileFuture = widget.loadProfile();
  }

  void _retry() {
    setState(() {
      _actionError = null;
      _profileFuture = widget.loadProfile();
    });
  }

  Future<void> _signOut() async {
    setState(() {
      _closing = true;
      _actionError = null;
    });

    try {
      await widget.onSignOut();
    } catch (_) {
      if (mounted) {
        setState(() {
          _actionError = 'No pudimos cerrar la sesión. Inténtalo de nuevo.';
        });
      }
    } finally {
      if (mounted) {
        setState(() => _closing = false);
      }
    }
  }

  bool _isAdmin(Map<String, dynamic>? profile) =>
      profile?['rol'] == 'admin' || profile?['es_admin'] == true;

  String _nombreRol(String rol, bool esAdmin) {
    switch (rol) {
      case 'admin':
        return 'Administrador';
      case 'propietario':
        return esAdmin ? 'Propietario o Administrador' : 'Propietario';
      case 'barbero':
        return 'Barbero';
      default:
        return 'Cliente';
    }
  }

  String? _validateProfile(Map<String, dynamic>? profile) {
    if (widget.userId == null ||
        profile == null ||
        profile['id'] != widget.userId) {
      return 'No encontramos un perfil válido para esta sesión.';
    }

    if (profile['activo'] != true) {
      return 'Tu cuenta no está activa. Contacta al administrador.';
    }

    final rol = profile['rol']?.toString() ?? '';
    final esAdmin = _isAdmin(profile);

    if (!_rolesConAcceso.contains(rol)) {
      return 'Este rol todavía no tiene un acceso configurado.';
    }

    final seleccionado = widget.selectedRole;

    if (seleccionado != null) {
      final coincide = seleccionado == AccessRole.administrador
          ? esAdmin
          : (_rolesPorAcceso[seleccionado.name]?.contains(rol) ?? false);

      if (!coincide) {
        return 'Tu cuenta es ${_nombreRol(rol, esAdmin)}. '
            'Regresa al acceso y selecciona ${_nombreRol(rol, esAdmin)}.';
      }
    }

    return null;
  }

  Widget _blocked(String message) {
    return Scaffold(
      body: AuthPanel(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Icon(Icons.lock_outline, size: 40),
            const SizedBox(height: 20),
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 20),
            if (_actionError != null) ...[
              Text(
                _actionError!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
              const SizedBox(height: 16),
            ],
            ElevatedButton(
              onPressed: _closing ? null : _signOut,
              child: Text(_closing ? 'Cerrando sesión…' : 'Volver al acceso'),
            ),
            TextButton(
              onPressed: _closing ? null : _retry,
              child: const Text('Reintentar comprobación'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Map<String, dynamic>?>(
      future: _profileFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }

        if (snapshot.hasError) {
          return _blocked(
            'No pudimos verificar tu acceso. Revisa tu conexión e inténtalo nuevamente.',
          );
        }

        final error = _validateProfile(snapshot.data);

        if (error != null) {
          return _blocked(error);
        }

        final adminBuilder = widget.adminBuilder;
        if (adminBuilder != null &&
            _isAdmin(snapshot.data) &&
            (widget.selectedRole == null ||
                widget.selectedRole == AccessRole.administrador)) {
          return adminBuilder(context);
        }

        return widget.authorizedBuilder(context);
      },
    );
  }
}