import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// Creates a [MockClient] that responds to requests based on a route table.
///
/// Each key is a path pattern (e.g., '/auth/login'), and the value is a
/// handler function that receives the request and returns a response.
///
/// Unmatched paths return 404.
http.Client fakeHttpClient(
  Map<String, Future<http.Response> Function(http.Request)> routes,
) {
  return MockClient((request) async {
    for (final entry in routes.entries) {
      if (request.url.path.endsWith(entry.key)) {
        return entry.value(request);
      }
    }
    return http.Response('{"error": "Not found"}', 404);
  });
}

/// Helper to build a JSON response.
http.Response jsonResponse(
  Map<String, dynamic> body, {
  int statusCode = 200,
}) {
  return http.Response(
    jsonEncode(body),
    statusCode,
    headers: {'content-type': 'application/json'},
  );
}
