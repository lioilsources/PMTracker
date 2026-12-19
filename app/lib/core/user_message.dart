import 'dart:async';
import 'dart:io';

import 'package:supabase_flutter/supabase_flutter.dart';

/// An error whose text is already written for the person using the app.
class UserFacingException implements Exception {
  final String message;
  const UserFacingException(this.message);

  @override
  String toString() => message;
}

// Shown when the server cannot be reached. The app does not queue anything
// for later, so each text says what did not happen and what to do instead.
const offlineStartMessage =
    'Nejste připojeni k internetu. Měření se nezahájilo. '
    'Zapište si čas a zkuste to znovu, až budete mít signál.';
const offlineStopMessage =
    'Nejste připojeni k internetu. Měření se neukončilo a běží dál. '
    'Zapište si čas a zkuste to znovu, až budete mít signál.';
const offlineLoadMessage =
    'Nejste připojeni k internetu. Bez připojení aplikace neukáže, '
    'jestli měření běží.';
const locationTimeoutMessage =
    'Polohu se nepodařilo zjistit. Vyjděte ven nebo k oknu a zkuste to znovu.';

/// True when [error] means the request never reached the server.
bool isNetworkError(Object error) {
  if (error is SocketException ||
      error is HandshakeException ||
      error is TimeoutException ||
      error is AuthRetryableFetchException) {
    return true;
  }
  // http's ClientException wraps the socket error; the http package is not a
  // direct dependency, so it is recognised by its text.
  final text = error.toString();
  return text.contains('SocketException') ||
      text.contains('ClientException') ||
      text.contains('Failed host lookup') ||
      text.contains('Connection refused') ||
      text.contains('Connection closed') ||
      text.contains('Network is unreachable');
}

// Exceptions raised by the tracking functions in the database.
const _serverMessages = {
  'Already tracking time': 'Měření už běží. Nejdřív ho ukončete.',
  'Not assigned to this active job':
      'K této zakázce nejste přiřazeni, nebo už není aktivní.',
  'Time entry not found': 'Tohle měření už neběží.',
  'Profile not found':
      'Váš účet není přiřazený k firmě. Obraťte se na správce.',
  'Job not found': 'Zakázka neexistuje.',
};

/// The text to show for [error]; [offline] is used when there is no connection.
String userMessage(Object error, {required String offline}) {
  if (error is UserFacingException) return error.message;
  if (error is PostgrestException) {
    for (final entry in _serverMessages.entries) {
      if (error.message.contains(entry.key)) return entry.value;
    }
    return 'Server požadavek odmítl: ${error.message}';
  }
  if (isNetworkError(error)) return offline;
  return 'Nepovedlo se to. Zkuste to znovu.';
}
