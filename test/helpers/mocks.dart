import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:mocktail/mocktail.dart';
import 'package:scarab/core/auth/auth_service.dart';
import 'package:scarab/core/fhir/fhir_store.dart';

// --- HTTP ---

class MockHttpClient extends Mock implements http.Client {}

class FakeBaseRequest extends Fake implements http.BaseRequest {}

// --- Auth ---

class MockAuthService extends Mock implements AuthService {}

class MockFlutterSecureStorage extends Mock implements FlutterSecureStorage {}

// --- FHIR store ---

/// For widget tests, whose subject is what a screen does with what the
/// store answers, not the store's search; those run on [memoryStore].
class MockFhirStore extends Mock implements FhirStore {}

// --- Registration ---

/// Call this in setUpAll to register fallback values for mocktail.
void registerFallbackValues() {
  registerFallbackValue(FakeBaseRequest());
  registerFallbackValue(Uri.parse('http://localhost'));
}
