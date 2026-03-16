import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/core/services/connectivity_service.dart';

import '../../helpers/helpers.dart';

void main() {
  final base = Uri.parse('http://localhost:8080');

  group('ConnectivityService', () {
    test('returns true when server responds', () async {
      final httpClient = fakeHttpClient({
        '/metadata': (_) async => jsonResponse({
          'resourceType': 'CapabilityStatement',
        }),
      });

      final service = ConnectivityService(
        baseUrl: base,
        httpClient: httpClient,
      );

      expect(await service.isServerReachable(), isTrue);
    });

    test('returns false when server returns error', () async {
      final httpClient = fakeHttpClient({
        '/metadata': (_) async =>
            jsonResponse({'error': 'down'}, statusCode: 500),
      });

      final service = ConnectivityService(
        baseUrl: base,
        httpClient: httpClient,
      );

      expect(await service.isServerReachable(), isFalse);
    });

    test('returns false when request throws', () async {
      final httpClient = fakeHttpClient({
        // No /metadata route — will 404.
      });

      final service = ConnectivityService(
        baseUrl: base,
        httpClient: httpClient,
      );

      // 404 is not a success.
      expect(await service.isServerReachable(), isFalse);
    });
  });
}
