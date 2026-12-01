import 'package:supabase_flutter/supabase_flutter.dart';

import '../../domain/entities/user.dart';
import '../../domain/repositories/auth_repository.dart';
import '../services/auth_email_redirect.dart';

class AuthRepositoryImpl implements AuthRepository {
  final SupabaseClient _client = Supabase.instance.client;

  @override
  Future<AppUser> register({
    required String nombre,
    required String apellido,
    required String correo,
    required String telefono,
    required String password,
  }) async {
    final response = await _client.auth.signUp(
      email: correo,
      password: password,
      emailRedirectTo: authEmailRedirect,
      data: {'nombre': nombre, 'apellido': apellido, 'telefono': telefono},
    );

    final userId = response.user?.id;
    if (userId == null) {
      throw Exception('No se pudo crear la cuenta.');
    }

    return AppUser(
      id: userId,
      nombre: nombre,
      apellido: apellido,
      correo: correo,
      telefono: telefono,
      rol: 'cliente',
      terminosAceptados: true,
      fechaRegistro: DateTime.now(),
    );
  }

  @override
  Future<AppUser> login({
    required String correo,
    required String password,
  }) async {
    try {
      final response = await _client.auth.signInWithPassword(
        email: correo,
        password: password,
      );

      final user = response.user;
      if (user == null) {
        throw Exception('No se pudo iniciar sesión.');
      }

      final data = await _client
          .from('profiles')
          .select()
          .eq('id', user.id)
          .single();

      return AppUser(
        id: user.id,
        nombre: data['nombre'],
        apellido: data['apellido'],
        correo: correo,
        telefono: data['telefono'],
        rol: data['rol'],
        terminosAceptados: data['terminos_aceptados'],
        fechaRegistro: DateTime.parse(
          data['fecha_registro'] as String? ?? user.createdAt,
        ),
        activo: data['activo'],
      );
    } on AuthException catch (_) {
      throw Exception('Correo o contraseña incorrectos.');
    }
  }

  @override
  Future<void> logout() async {
    await _client.auth.signOut();
  }

  @override
  Future<AppUser?> get usuarioActual async {
    final user = _client.auth.currentUser;
    if (user == null) return null;

    try {
      final data = await _client
          .from('profiles')
          .select()
          .eq('id', user.id)
          .single();

      if (data['activo'] != true) {
        await _client.auth.signOut(scope: SignOutScope.local);
        return null;
      }

      return AppUser(
        id: user.id,
        nombre: (data['nombre'] ?? '').toString(),
        apellido: (data['apellido'] ?? '').toString(),
        correo: user.email ?? '',
        telefono: (data['telefono'] ?? '').toString(),
        rol: (data['rol'] ?? 'cliente').toString(),
        terminosAceptados: data['terminos_aceptados'] == true,
        fechaRegistro:
            DateTime.tryParse(data['fecha_registro']?.toString() ?? '') ??
            DateTime.tryParse(user.createdAt) ??
            DateTime.now(),
        activo: true,
        esAdmin: data['es_admin'] == true,
      );
    } on PostgrestException {
      await _client.auth.signOut(scope: SignOutScope.local);
      return null;
    }
  }
}
