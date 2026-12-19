import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pmtracker/core/user_message.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  group('isNetworkError', () {
    test('recognises socket, timeout and http client errors', () {
      expect(isNetworkError(const SocketException('Failed host lookup')), isTrue);
      expect(isNetworkError(TimeoutException('slow')), isTrue);
      expect(
        isNetworkError(Exception(
            'ClientException with SocketException: Failed host lookup')),
        isTrue,
      );
      expect(isNetworkError(AuthRetryableFetchException()), isTrue);
    });

    test('a server answer is not a network error', () {
      expect(
        isNetworkError(PostgrestException(message: 'Job not found')),
        isFalse,
      );
      expect(isNetworkError(const FormatException('bad')), isFalse);
    });
  });

  group('userMessage', () {
    test('no connection gives the text for the action', () {
      expect(
        userMessage(const SocketException('x'), offline: offlineStopMessage),
        offlineStopMessage,
      );
    });

    test('never shows the raw exception with the server address', () {
      final text = userMessage(
        Exception('ClientException with SocketException: Failed host lookup: '
            "'abc.supabase.co', uri=https://abc.supabase.co/rest/v1/rpc/x"),
        offline: offlineStartMessage,
      );
      expect(text, offlineStartMessage);
      expect(text, isNot(contains('supabase')));
    });

    test('database exceptions are translated', () {
      expect(
        userMessage(
          PostgrestException(
              message: 'Already tracking time — stop current entry first'),
          offline: offlineStartMessage,
        ),
        'Měření už běží. Nejdřív ho ukončete.',
      );
      expect(
        userMessage(
          PostgrestException(message: 'Not assigned to this active job'),
          offline: offlineStartMessage,
        ),
        contains('nejste přiřazeni'),
      );
    });

    test('a text written for the user passes through', () {
      expect(
        userMessage(const UserFacingException(locationTimeoutMessage),
            offline: offlineStartMessage),
        locationTimeoutMessage,
      );
    });

    test('anything else is a plain sentence', () {
      expect(
        userMessage(const FormatException('<html>'), offline: offlineStartMessage),
        'Nepovedlo se to. Zkuste to znovu.',
      );
    });
  });
}
