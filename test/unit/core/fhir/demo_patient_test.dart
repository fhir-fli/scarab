import 'dart:convert';
import 'dart:io';

import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/core/fhir/demo_patient.dart';
import 'package:scarab/core/fhir/fhir_store.dart';

import '../../../helpers/store_helpers.dart';

void main() {
  final json = File('assets/demo_patient.json').readAsStringSync();
  // uuid5(URL, 'https://fhir-fli.dev/scarab/demo/patient'), as
  // tool/demo_patient.py makes it.
  const patientId = 'a8f59b39-fd98-51c1-98cc-09c3315fbad8';

  Future<int> count(FhirStore store, String type) async =>
      (await store.search(resourceType: type)).length;

  test('loads the fake patient with every record under its own id', () async {
    final device = await memoryDevice();
    await loadDemoPatient(device, json);
    final store = await memoryStore(device: device);

    final patients = await store.search(resourceType: 'Patient');
    expect(patients, hasLength(1));
    final patient = patients.single as Patient;
    expect(patient.name!.single.family!.valueString, 'Ramírez');
    expect(patient.id!.valueString, patientId);
    expect(await count(store, 'Encounter'), 1);
    // 5 problems and the transportation need.
    expect(await count(store, 'Condition'), 6);
    expect(await count(store, 'AllergyIntolerance'), 2);
    // 28 vitals and pain scores, 4 social history answers, 3 social needs
    // screening answers, the 60 lab values of the Studies table and the
    // ECG machine's own reading.
    expect(await count(store, 'Observation'), 95);
    // 13 lab reports (one per panel drawn, or per test ordered alone), 4
    // imaging reports and the ECG.
    expect(await count(store, 'DiagnosticReport'), 18);
    expect(await count(store, 'FamilyMemberHistory'), 2);
    // The prototype's 7 medicines: 7 orders, 2 home records, 4 last doses.
    expect(await count(store, 'MedicationRequest'), 7);
    expect(await count(store, 'MedicationStatement'), 2);
    expect(await count(store, 'MedicationAdministration'), 4);
    expect(await count(store, 'DocumentReference'), 7);
    expect(await count(store, 'Procedure'), 3);
    // The prototype's orders: 8 care orders and a diet, 4 tests, 2
    // referrals; where 4 of them have got to.
    expect(await count(store, 'ServiceRequest'), 14);
    expect(await count(store, 'NutritionOrder'), 1);
    expect(await count(store, 'Task'), 4);

    final bp = await store.search(
      resourceType: 'Observation',
      parameters: {
        'subject': ['Patient/$patientId'],
        'code': ['http://loinc.org|85354-9'],
      },
    );
    expect(bp, hasLength(5));
  });

  test(
    'every record is labelled as test data and as the DEMO deployment',
    () async {
      final device = await memoryDevice();
      await loadDemoPatient(device, json);
      final store = await memoryStore(device: device);
      final labelled = await store.search(
        resourceType: 'Patient',
        parameters: {
          '_security': [
            'http://terminology.hl7.org/CodeSystem/v3-ActReason|HTEST',
          ],
        },
      );
      expect(labelled, hasLength(1));

      final bundle = Bundle.fromJson(
        jsonDecode(json) as Map<String, dynamic>,
      );
      for (final e in bundle.entry!) {
        final r = e.resource! as DomainResource;
        expect(r.meta!.security!.single.code!.valueString, 'HTEST');
        expect(
          r.extension_!.map((x) => x.url.valueString),
          contains(
            'http://fhir-fli.dev/bumblebee/StructureDefinition/deployment-tag',
          ),
        );
      }
    },
  );

  test('a second load stores nothing again', () async {
    final device = await memoryDevice();
    await loadDemoPatient(device, json);
    await loadDemoPatient(device, json);
    final store = await memoryStore(device: device);

    expect(await count(store, 'Patient'), 1);
    expect(await count(store, 'Observation'), 95);
    final patient = await store.read(resourceType: 'Patient', id: patientId);
    expect(patient!.meta!.versionId!.valueString, '1');
  });

  group('the Patients screen bundle (patients-v15)', () {
    final list = File('assets/demo_patients.json').readAsStringSync();

    test('ten patients and three caregivers, labelled fake', () async {
      final device = await memoryDevice();
      await loadDemoPatient(device, list);
      final store = await memoryStore(device: device);
      expect(await count(store, 'Patient'), 10);
      expect(await count(store, 'RelatedPerson'), 3);
      final labelled = await store.search(
        resourceType: 'Patient',
        parameters: {
          '_security': [
            'http://terminology.hl7.org/CodeSystem/v3-ActReason|HTEST',
          ],
        },
      );
      expect(labelled, hasLength(10));
    });

    test('loads beside the chart patient, each once', () async {
      final device = await memoryDevice();
      for (final b in [json, list, json, list]) {
        await loadDemoPatient(device, b);
      }
      final store = await memoryStore(device: device);
      expect(await count(store, 'Patient'), 11);
    });
  });
}
