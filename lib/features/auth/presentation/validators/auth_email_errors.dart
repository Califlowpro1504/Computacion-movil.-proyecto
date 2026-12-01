import 'package:supabase_flutter/supabase_flutter.dart';

String? authEmailRateLimitMessage(Object error) {
  if (error is AuthException &&
      (error.statusCode == '429' ||
          error.code == 'over_email_send_rate_limit' ||
          error.code == 'over_request_rate_limit')) {
    return 'Se alcanzó el límite de envío de correos. Espera antes de volver a intentarlo.';
  }
  return null;
}
