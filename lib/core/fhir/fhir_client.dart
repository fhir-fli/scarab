import 'dart:convert';

import 'package:fhir_r4/fhir_r4.dart';
import 'package:fhir_r4_at_rest/fhir_r4_at_rest.dart';
import 'package:http/http.dart' as http;

/// Thin wrapper around fhir_r4_at_rest that holds the server base URL
/// and authenticated HTTP client.
class FhirClient {
  const FhirClient({required this.base, required this.httpClient});

  final Uri base;
  final http.Client httpClient;

  /// Read a single resource by type and id.
  Future<Resource> read({
    required String resourceType,
    required String id,
  }) async {
    final request = FhirReadRequest(
      base: base,
      resourceType: resourceType,
      id: id,
      client: httpClient,
    );
    final response = await request.sendRequest();
    return _parseResource(response);
  }

  /// Search for resources of a given type.
  Future<Bundle> search({
    required String resourceType,
    SearchResource? search,
    RestfulParameters? parameters,
  }) async {
    final request = FhirSearchRequest(
      base: base,
      resourceType: resourceType,
      search: search,
      parameters: parameters,
      client: httpClient,
    );
    final response = await request.sendRequest();
    final resource = _parseResource(response);
    if (resource is! Bundle) {
      throw FhirClientException(
        'Search returned a ${resource.resourceTypeString}, not a Bundle',
      );
    }
    return resource;
  }

  /// Create a new resource on the server.
  Future<Resource> create({
    required String resourceType,
    required Resource resource,
  }) async {
    final request = FhirCreateRequest(
      base: base,
      resourceType: resourceType,
      resource: resource.toJson(),
      client: httpClient,
    );
    final response = await request.sendRequest();
    return _parseResource(response);
  }

  /// Update an existing resource.
  Future<Resource> update({
    required String resourceType,
    required String id,
    required Resource resource,
  }) async {
    final request = FhirUpdateRequest(
      base: base,
      resourceType: resourceType,
      id: id,
      resource: resource.toJson(),
      client: httpClient,
    );
    final response = await request.sendRequest();
    return _parseResource(response);
  }

  /// Delete a resource.
  Future<void> delete({
    required String resourceType,
    required String id,
  }) async {
    final request = FhirDeleteRequest(
      base: base,
      resourceType: resourceType,
      id: id,
      client: httpClient,
    );
    await request.sendRequest();
  }

  Resource _parseResource(http.Response response) {
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    final type = json['resourceType'] as String?;
    if (type == 'OperationOutcome') {
      final outcome = OperationOutcome.fromJson(json);
      final issue = outcome.issue.firstOrNull;
      throw FhirClientException(
        issue?.diagnostics?.valueString ?? 'Server returned OperationOutcome',
        operationOutcome: outcome,
      );
    }
    return Resource.fromJson(json);
  }
}

class FhirClientException implements Exception {
  const FhirClientException(this.message, {this.operationOutcome});

  final String message;
  final OperationOutcome? operationOutcome;

  @override
  String toString() => 'FhirClientException: $message';
}
