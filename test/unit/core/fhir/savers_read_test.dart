// Who saved each version of a record, as a screen may ask it
// (FhirStore.savers): the Allergies page says who changed an entry.
// Scarab security's two conditions (2026-12-28): it answers only for a
// record the person signed in may read, by the check a read of that
// record goes through; and it gives person ids, never names.

import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/core/security/access.dart';
import 'package:scarab/core/security/roles.dart';
import 'package:scarab/features/chart/allergy_record.dart';
import 'package:scarab/features/chart/chart_data.dart';
import 'package:scarab/features/chart/screens/allergies_screen.dart';

import '../../../helpers/helpers.dart';

const _okello = 'urn:uuid:00000000-0000-4000-8000-000000000002';

AllergyIntolerance _allergy(String text, {String? clinical, String? sure}) =>
    AllergyIntolerance(
      id: FhirId('a1'),
      clinicalStatus: clinical == null ? null : _code(clinical),
      verificationStatus: sure == null ? null : _code(sure),
      code: CodeableConcept(text: FhirString(text)),
      patient: Reference(reference: FhirString('Patient/p1')),
    );

CodeableConcept _code(String code) =>
    CodeableConcept(coding: [Coding(code: FhirCode(code))]);

void main() {
  group('FhirStore.savers', () {
    test('gives each version its saver, by version id', () async {
      final device = await memoryDevice();
      final mine = await memoryStore(device: device);
      final theirs = await memoryStore(device: device, personId: _okello);
      await mine.create(_allergy('Penicillin'));
      await theirs.update(_allergy('Penicillin V'));
      // A version nobody is recorded as saving, as a sync brings one in.
      await device.update(_allergy('Penicillin VK'));

      final history = await mine.history(
        resourceType: 'AllergyIntolerance',
        id: 'a1',
      );
      final ids = [for (final v in history) v.meta!.versionId!.valueString!];
      expect(ids, hasLength(3));
      final savers = await mine.savers(
        resourceType: 'AllergyIntolerance',
        id: 'a1',
      );
      expect(savers, {ids[0]: testPersonId, ids[1]: _okello});
      // What tests have read all along is the same record.
      expect(
        (await device.saversForTest([
          'AllergyIntolerance/a1',
        ]))['AllergyIntolerance/a1'],
        savers,
      );
    });

    test('is empty for a record that is not there', () async {
      final store = await memoryStore();
      expect(
        await store.savers(resourceType: 'AllergyIntolerance', id: 'none'),
        isEmpty,
      );
    });

    test('is refused, and the refusal reported, to a person who may not '
        'read the record', () async {
      final device = await memoryDevice();
      await (await memoryStore(device: device)).create(_allergy('Penicillin'));
      final refusals = <AccessRefused>[];
      final desk = await memoryStore(
        device: device,
        access: Access.of({ScarabRole.registration}),
        refusals: refusals,
      );
      await expectLater(
        desk.savers(resourceType: 'AllergyIntolerance', id: 'a1'),
        throwsA(isA<AccessRefused>()),
      );
      expect(refusals.single.interaction, Interaction.read);
      expect(refusals.single.resourceType, 'AllergyIntolerance');
      expect(refusals.single.id, 'a1');
      // The same answer as a read of the record gets.
      await expectLater(
        desk.read(resourceType: 'AllergyIntolerance', id: 'a1'),
        throwsA(isA<AccessRefused>()),
      );
      // And for an id that names nothing: not told apart from one that
      // does.
      await expectLater(
        desk.savers(resourceType: 'AllergyIntolerance', id: 'none'),
        throwsA(isA<AccessRefused>()),
      );
    });

    test('a person who may search a type and not read it is refused', () async {
      final device = await memoryDevice();
      await (await memoryStore(device: device)).create(_allergy('Penicillin'));
      final store = await memoryStore(
        device: device,
        access: Access(const ['user/AllergyIntolerance.s']),
      );
      await expectLater(
        store.savers(resourceType: 'AllergyIntolerance', id: 'a1'),
        throwsA(isA<AccessRefused>()),
      );
    });
  });

  group('lastAllergyChange', () {
    test('none for one version, or for none', () {
      expect(lastAllergyChange([]), isNull);
      expect(lastAllergyChange([_allergy('Penicillin')]), isNull);
    });

    test('a status change, or a note, is not a change to what it says', () {
      final first = _allergy(
        'Penicillin',
        clinical: 'active',
        sure: 'confirmed',
      );
      expect(
        lastAllergyChange([
          first,
          _allergy('Penicillin', clinical: 'inactive', sure: 'confirmed'),
          _allergy(
            'Penicillin',
            clinical: 'active',
            sure: 'confirmed',
          ).copyWith(
            note: [Annotation(text: FhirMarkdown('Made active again.'))],
          ),
          // Entered in error: how sure is replaced, the clinical status
          // taken off.
          _allergy('Penicillin', sure: 'entered-in-error'),
        ]),
        isNull,
      );
    });

    test('how sure changed by the form is a change', () {
      final changed = _allergy('Penicillin', sure: 'confirmed');
      expect(
        lastAllergyChange([
          _allergy('Penicillin', sure: 'unconfirmed'),
          changed,
        ]),
        same(changed),
      );
    });

    test('the last version that changed what it says, not a later status '
        'change', () {
      final second = _allergy('Penicillin V', clinical: 'active');
      final third = _allergy('Penicillin VK', clinical: 'active');
      expect(
        lastAllergyChange([
          _allergy('Penicillin', clinical: 'active'),
          second,
          third,
          _allergy('Penicillin VK', clinical: 'inactive'),
        ]),
        same(third),
      );
    });
  });

  group('canReviveAllergy', () {
    AllergyIntolerance noneKnown(String clinical) =>
        _allergy('No known allergy', clinical: clinical).copyWith(
          code: CodeableConcept(
            coding: [
              Coding(
                system: FhirUri('http://snomed.info/sct'),
                code: FhirCode(noKnownAllergyCode),
              ),
            ],
          ),
        );

    test('an allergy made inactive or resolved can be made active again', () {
      expect(canReviveAllergy(_allergy('Latex', clinical: 'inactive')), isTrue);
      expect(canReviveAllergy(_allergy('Latex', clinical: 'resolved')), isTrue);
    });

    test('not one in force, refuted or entered in error', () {
      expect(canReviveAllergy(_allergy('Latex', clinical: 'active')), isFalse);
      expect(
        canReviveAllergy(
          _allergy('Latex', clinical: 'inactive', sure: 'refuted'),
        ),
        isFalse,
      );
      expect(
        canReviveAllergy(_allergy('Latex', sure: 'entered-in-error')),
        isFalse,
      );
    });

    test('not a record that said none is known', () {
      expect(isNoKnownAllergy(noneKnown('inactive')), isTrue);
      expect(canReviveAllergy(noneKnown('inactive')), isFalse);
    });
  });
}
