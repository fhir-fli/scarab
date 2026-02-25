import 'package:http/http.dart' as http;
import 'package:scarab/core/auth/auth_service.dart';

/// An HTTP client that attaches the JWT Bearer token to every request.
///
/// On a 401 response, clears the stored credentials so the auth provider
/// can redirect to login.
class AuthenticatedClient extends http.BaseClient {
  AuthenticatedClient({required this.authService, http.Client? inner})
      : _inner = inner ?? http.Client();

  final AuthService authService;
  final http.Client _inner;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final credentials = await authService.storedCredentials;
    if (credentials != null) {
      request.headers['Authorization'] = 'Bearer ${credentials.token}';
    }
    request.headers.putIfAbsent(
      'Content-Type',
      () => 'application/fhir+json',
    );
    request.headers.putIfAbsent('Accept', () => 'application/fhir+json');

    final response = await _inner.send(request);
    if (response.statusCode == 401) {
      await authService.logout();
    }
    return response;
  }
}
