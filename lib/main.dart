import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/theme/app_theme.dart';
import 'features/auth/data/services/auth_profile_service.dart';
import 'features/auth/presentation/screens/login_screen.dart';
import 'features/auth/presentation/screens/profile_access_gate.dart';
import 'features/auth/presentation/screens/role_selection_screen.dart';
import 'features/auth/presentation/screens/session_gate.dart';
import 'features/home/presentation/screens/role_based_home_screen.dart';

// Cambia entre Supabase remoto y local mediante dart-define.
const bool usarSupabaseLocal = bool.fromEnvironment('SUPABASE_LOCAL');

const String supabaseUrl = usarSupabaseLocal
    ? 'http://127.0.0.1:54321'
    : 'https://klutoeyuqrhtpdhblzxy.supabase.co';

const String supabasePublishableKey = usarSupabaseLocal
    ? String.fromEnvironment('SUPABASE_LOCAL_PUBLISHABLE_KEY')
    : 'sb_publishable_o7avjQLm3WXkL-R9wNT1VQ_sj0lVxH2';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  if (supabasePublishableKey.isEmpty) {
    throw StateError('Falta configurar SUPABASE_LOCAL_PUBLISHABLE_KEY.');
  }

  await Supabase.initialize(
    url: supabaseUrl,
    publishableKey: supabasePublishableKey,
  );

  runApp(const MyApp());
}

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  AccessRole? _selectedAccessRole;

  final _auth = Supabase.instance.client.auth;
  final _profileService = AuthProfileService();

  late final Stream<bool> _sessionChanges = _auth.onAuthStateChange
      .map((event) => event.session != null)
      .distinct();

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'CUT & GO',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.dark,
      home: SessionGate(
        sessionChanges: _sessionChanges,
        initiallySignedIn: _auth.currentSession != null,
        signedOutBuilder: (_) {
          final selectedRole = _selectedAccessRole;

          if (selectedRole == null) {
            return RoleSelectionScreen(
              onRoleSelected: (role) {
                setState(() => _selectedAccessRole = role);
              },
            );
          }

          return LoginScreen(
            key: ValueKey(selectedRole),
            accessRole: selectedRole,
            onBack: () {
              setState(() => _selectedAccessRole = null);
            },
          );
        },
        signedInBuilder: (_) => ProfileAccessGate(
          key: ValueKey(_auth.currentUser?.id),
          userId: _auth.currentUser?.id,
          selectedRole: _selectedAccessRole,
          loadProfile: _profileService.obtenerPerfilDeAcceso,
          onSignOut: () => _auth.signOut(scope: SignOutScope.local),
          authorizedBuilder: (_) => RoleBasedHomeScreen(
            email: _auth.currentUser?.email,
            onSignOut: () => _auth.signOut(scope: SignOutScope.local),
          ),
        ),
      ),
    );
  }
}