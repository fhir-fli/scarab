import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/helpers.dart';

/// A random (version 4) UUID, RFC 9562 §5.4: version nibble 4, variant 10.
final _uuidV4 = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
);

void main() {
  // bumblebee ADR-004: the id is made on the device at save, a random UUID,
  // and never changes, so nothing has to be rewritten at sync.
  test('a record saved without an id gets a random UUID', () async {
    final store = await memoryStore();
    final ids = <String>{};
    for (var i = 0; i < 50; i++) {
      final saved = await store.create(const Patient());
      final id = saved.id!.valueString!;
      expect(id, matches(_uuidV4));
      ids.add(id);
    }
    expect(ids, hasLength(50));
  });

  test('the id never changes when the record is updated', () async {
    final store = await memoryStore();
    final first = await store.create(
      Patient(name: [HumanName(family: FhirString('Okello'))]),
    );
    final id = first.id!.valueString!;
    final second = await store.update(
      (first as Patient).copyWith(gender: AdministrativeGender.female),
    );
    expect(second.id!.valueString, id);
    expect(
      second.meta!.versionId!.valueString,
      isNot(first.meta!.versionId!.valueString),
    );
    final read = await store.read(resourceType: 'Patient', id: id);
    expect((read! as Patient).gender, AdministrativeGender.female);
  });
}
