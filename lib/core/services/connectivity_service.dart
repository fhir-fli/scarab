import 'package:http/http.dart' as http;

/// Checks whether the FHIR server is reachable.
class ConnectivityService {
  const ConnectivityService({
    required this.baseUrl,
    required this.httpClient,
  });

  final Uri baseUrl;
  final http.Client httpClient;

  /// Pings the server's /metadata endpoint.
  /// Returns true if the server responds with 200.
  Future<bool> isServerReachable() async {
    try {
      final response = await httpClient.get(
        baseUrl.replace(path: '${baseUrl.path}/metadata'),
      );
      return response.statusCode == 200;
    } on Exception catch (_) {
      // Any failure to reach the server is "not connected".
      return false;
    }
  }
}
