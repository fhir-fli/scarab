// A save or delete made against an old version is refused: the screen that
// read version 1 and changed it never writes over a version 2 it has not
// read (HIPAA item 17, 164.312(c)(1); Grey 2026-12-30). FHIR's own rule:
// "If the version id given in the If-Match header does not match, the
// server returns a 412 Precondition Failed status code instead of updating
// the resource" (FHIR R4B http.html 3.1.0.5, read 2026-12-30).

import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/core/fhir/fhir_store.dart';

import '../../../helpers/helpers.dart';

Condition _problem(String text) => Condition(
  id: FhirId('c1'),
  subject: Reference(reference: FhirString('Patient/p1')),
  code: CodeableConcept(text: FhirString(text)),
);

void main() {
  late FhirStore store;
  late String v1;
  late String v2;

  Future<String?> text() async => ((await store.read(
    resourceType: 'Condition',
    id: 'c1',
  )) as Condition?)?.code?.text?.valueString;

  Future<int> versions() async =>
      (await store.history(resourceType: 'Condition', id: 'c1')).length;

  setUp(() async {
    store = await memoryStore(
      seed: [Patient(id: FhirId('p1'))],
    );
    v1 = (await store.create(_problem('one'))).meta!.versionId!.valueString!;
    v2 = (await store.update(_problem('two'))).meta!.versionId!.valueString!;
    expect(v2, isNot(v1));
  });

  test('an update against the stored version is saved', () async {
    final saved = await store.update(_problem('three'), ifVersion: v2);
    expect(saved.meta?.versionId?.valueString, isNot(v2));
    expect(await text(), 'three');
  });

  test('an update against an old version is refused and stores '
      'nothing', () async {
    await expectLater(
      store.update(_problem('three'), ifVersion: v1),
      throwsA(
        isA<VersionConflict>()
            .having((c) => c.expected, 'expected', v1)
            .having((c) => c.actual, 'actual', v2),
      ),
    );
    expect(await text(), 'two');
    expect(await versions(), 2);
  });

  test('an update with no version named is saved, as before', () async {
    await store.update(_problem('three'));
    expect(await text(), 'three');
  });

  test('a delete against an old version is refused; against the stored '
      'one it is made', () async {
    await expectLater(
      store.delete(resourceType: 'Condition', id: 'c1', ifVersion: v1),
      throwsA(isA<VersionConflict>()),
    );
    expect(await text(), 'two');
    expect(
      await store.delete(resourceType: 'Condition', id: 'c1', ifVersion: v2),
      isTrue,
    );
    expect(await text(), isNull);
  });

  test('an update against a version of a record since deleted is refused, '
      'naming no stored version', () async {
    await store.delete(resourceType: 'Condition', id: 'c1');
    await expectLater(
      store.update(_problem('three'), ifVersion: v2),
      throwsA(
        isA<VersionConflict>().having((c) => c.actual, 'actual', isNull),
      ),
    );
    expect(await text(), isNull);
  });

  group('written together', () {
    Condition other() => Condition(
      id: FhirId('c2'),
      subject: Reference(reference: FhirString('Patient/p1')),
      code: CodeableConcept(text: FhirString('new')),
    );

    test('against an old version: refused, and neither the update nor the '
        'new record is stored', () async {
      await expectLater(
        store.writeTogether(
          update: [_problem('three')],
          create: [other()],
          ifVersions: {'Condition/c1': v1},
        ),
        throwsA(
          isA<VersionConflict>()
              .having((c) => c.expected, 'expected', v1)
              .having((c) => c.actual, 'actual', v2),
        ),
      );
      expect(await text(), 'two');
      expect(await versions(), 2);
      expect(await store.read(resourceType: 'Condition', id: 'c2'), isNull);
    });

    test('against the stored version: both are stored', () async {
      expect(
        await store.writeTogether(
          update: [_problem('three')],
          create: [other()],
          ifVersions: {'Condition/c1': v2},
        ),
        isTrue,
      );
      expect(await text(), 'three');
      expect(await store.read(resourceType: 'Condition', id: 'c2'), isNotNull);
    });

    test('a version named for a record that is not being updated is an '
        'error, and nothing is stored', () async {
      await expectLater(
        store.writeTogether(
          update: [_problem('three')],
          create: [other()],
          ifVersions: {'Condition/other': 'x'},
        ),
        throwsArgumentError,
      );
      expect(await text(), 'two');
      expect(await store.read(resourceType: 'Condition', id: 'c2'), isNull);
    });
  });

  test('two overlapping saves of the same new record: one is stored, the '
      'other is told it is held', () async {
    Condition named(String text) =>
        _problem(text).copyWith(id: FhirId('c-new'));
    final saved = await Future.wait([
      store.createAll([named('first')]),
      store.createAll([named('second')]),
    ]);
    expect(saved.where((s) => s), hasLength(1));
    final held = await store.history(resourceType: 'Condition', id: 'c-new');
    expect(held, hasLength(1));
    expect(
      (held.single as Condition).code?.text?.valueString,
      saved.first ? 'first' : 'second',
    );
  });
}
