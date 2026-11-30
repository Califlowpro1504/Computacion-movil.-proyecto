import 'package:computacion_movil_proyecto/features/auth/presentation/screens/password_recovery_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('envía el enlace solo con un correo válido', (tester) async {
    final emails = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: PasswordRecoveryScreen(
          initialEmail: '',
          onRequest: (email, _) async => emails.add(email),
        ),
      ),
    );

    await tester.tap(find.text('Enviar enlace'));
    await tester.pumpAndSettle();
    expect(emails, isEmpty);

    await tester.enterText(find.byType(TextFormField), ' cliente@example.com ');
    await tester.tap(find.text('Enviar enlace'));
    await tester.pumpAndSettle();

    expect(emails, ['cliente@example.com']);
    expect(find.textContaining('recibirás un enlace'), findsOneWidget);
  });

  testWidgets('solo guarda cuando coinciden las contraseñas', (tester) async {
    const password = 'Una frase larga 25';
    final saves = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: NewPasswordScreen(
          onSave: (value) async => saves.add(value),
          onCancel: () async {},
        ),
      ),
    );

    final fields = find.byType(TextFormField);
    await tester.enterText(fields.first, password);
    await tester.enterText(fields.last, 'Una frase distinta 25');
    await tester.tap(find.text('Guardar contraseña'));
    await tester.pumpAndSettle();
    expect(saves, isEmpty);
    expect(find.text('Las contraseñas no coinciden.'), findsOneWidget);

    await tester.enterText(fields.last, password);
    await tester.tap(find.text('Guardar contraseña'));
    await tester.pumpAndSettle();
    expect(saves, [password]);
  });
}
