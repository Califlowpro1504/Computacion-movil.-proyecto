import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'features/auth/presentation/screens/login_screen.dart';
import 'features/auth/presentation/screens/password_recovery_screen.dart';
import 'core/theme/app_theme.dart';
import 'features/auth/presentation/screens/session_gate.dart';
import 'features/home/presentation/screens/home_screen.dart';
import 'features/auth/presentation/screens/role_selection_screen.dart';
import 'features/auth/data/services/auth_profile_service.dart';
import 'features/auth/presentation/screens/profile_access_gate.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Supabase.initialize(
    url: 'https://klutoeyuqrhtpdhblzxy.supabase.co', // ← tu Project URL
    publishableKey: 'sb_publishable_o7avjQLm3WXkL-R9wNT1VQ_sj0lVxH2', // ← pega aquí la key que copiaste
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

  late final StreamSubscription<AuthState> _recoverySubscription;
  bool _recoveringPassword = false;

  @override
  void initState() {
    super.initState();
    _recoverySubscription = _auth.onAuthStateChange.listen(
      (state) {
        if (!mounted) return;
        if (state.event == AuthChangeEvent.passwordRecovery &&
            state.session != null) {
          setState(() => _recoveringPassword = true);
        } else if (state.event == AuthChangeEvent.signedOut &&
            _recoveringPassword) {
          setState(() => _recoveringPassword = false);
        }
      },
      onError: (Object error, StackTrace stack) {
        // SessionGate handles auth stream errors.
      },
    );
  }

  @override
  void dispose() {
    unawaited(_recoverySubscription.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'CUT & GO',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.dark,
      home: _recoveringPassword
          ? NewPasswordScreen(
              onSave: (password) async {
                await _auth.updateUser(UserAttributes(password: password));
                if (!mounted) return;
                setState(() => _recoveringPassword = false);
              },
              onCancel: () => _auth.signOut(scope: SignOutScope.local),
            )
          : SessionGate(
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
                authorizedBuilder: (_) => HomeScreen(
                  email: _auth.currentUser?.email,
                  onSignOut: () => _auth.signOut(scope: SignOutScope.local),
                ),
              ),
            ),
    );
  }
}
