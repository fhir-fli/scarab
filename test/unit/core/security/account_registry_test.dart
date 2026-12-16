import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/core/security/account_registry.dart';
import 'package:scarab/core/security/pin_rules.dart';
import 'package:scarab/core/security/roles.dart';

import '../../../helpers/helpers.dart';

void main() {
  late Directory dir;
  late AccountRegistry registry;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('scarab_registry_');
    addTearDown(() => dir.deleteSync(recursive: true));
    registry = AccountRegistry(File('${dir.path}/accounts.json'));
  });

  const a = DeviceAccount(
    id: 'a1',
    name: 'Achieng',
    practitionerId: 'pr1',
    personId: 'urn:uuid:00000000-0000-4000-8000-000000000001',
    salt: [1, 2, 3],
    kdf: fastKdf,
    roles: {ScarabRole.clinician},
    occupation: Occupation.isco('2211', 'Generalist Medical Practitioners'),
  );

  test('no file is no accounts', () async {
    expect(await registry.read(), isEmpty);
  });

  test('round-trips every field', () async {
    final changed = a.copyWith(
      failures: 3,
      disabled: true,
      addsPeople: true,
      mustChangePin: true,
      secretKind: SecretKind.password,
      biometric: true,
      biometricFailures: 2,
      roles: {ScarabRole.registration, ScarabRole.protection},
      occupation: const Occupation.other('Interpreter'),
    );
    await registry.write([changed]);
    final back = (await registry.read()).single;
    expect(back.toJson(), changed.toJson());
    expect(back.roles, {ScarabRole.registration, ScarabRole.protection});
    expect(back.occupation.code, isNull);
    expect(back.occupation.title, 'Interpreter');
  });

  test(
    'a coded occupation reads back with its ISCO-08 code and title',
    () async {
      await registry.write([a]);
      final back = (await registry.read()).single;
      expect(back.roles, {ScarabRole.clinician});
      expect(back.occupation.code, '2211');
      expect(back.occupation.title, 'Generalist Medical Practitioners');
    },
  );

  test('an account written before passwords and biometrics is a PIN, '
      'fingerprint off', () async {
    final old = a.toJson()
      ..remove('secretKind')
      ..remove('biometric')
      ..remove('biometricFailures');
    final back = DeviceAccount.fromJson(old);
    expect(back.secretKind, SecretKind.pin);
    expect(back.biometric, isFalse);
    expect(back.biometricFailures, 0);
  });

  test('the biometric copy of the key has its own vault name', () {
    expect(a.biometricVaultName, isNot(a.vaultName));
  });

  test('update changes one account and keeps the rest', () async {
    const b = DeviceAccount(
      id: 'a2',
      name: 'Okello',
      practitionerId: 'pr2',
      personId: 'urn:uuid:00000000-0000-4000-8000-000000000002',
      salt: [4],
      kdf: fastKdf,
      roles: {ScarabRole.clinician},
      occupation: Occupation.isco('2211', 'Generalist Medical Practitioners'),
    );
    await registry.write([a, b]);
    await registry.update('a2', (x) => x.copyWith(failures: 1));
    final back = await registry.read();
    expect(back.map((x) => x.failures), [0, 1]);
    expect(back.map((x) => x.name), ['Achieng', 'Okello']);
  });

  // Review of #27: each change read the file, then wrote it back; two at
  // once both read the old file and the second write lost the first.
  test('changes made at once are all kept', () async {
    await registry.write([a]);
    await Future.wait([
      for (var i = 0; i < 5; i++)
        registry.update('a1', (x) => x.copyWith(failures: x.failures + 1)),
      registry.writeOpenSession(
        OpenSession(accountId: 'a1', since: DateTime.utc(2026, 12, 16)),
      ),
      registry.deviceId(),
    ]);
    expect((await registry.read()).single.failures, 5);
    expect((await registry.readOpenSession())?.accountId, 'a1');
    final id = await registry.deviceId();
    expect(id, isNotEmpty);
  });

  // Review of #29: adding someone read the list and wrote it back in two
  // turns, losing a change queued between them.
  test('an account added while another changes: both kept', () async {
    const b = DeviceAccount(
      id: 'a2',
      name: 'Okello',
      practitionerId: 'pr2',
      personId: 'urn:uuid:00000000-0000-4000-8000-000000000002',
      salt: [4],
      kdf: fastKdf,
      roles: {ScarabRole.clinician},
      occupation: Occupation.isco('2211', 'Generalist Medical Practitioners'),
    );
    await registry.write([a]);
    await Future.wait([
      registry.add(b),
      registry.update('a1', (x) => x.copyWith(failures: 2)),
    ]);
    final back = await registry.read();
    expect(back.map((x) => x.id), ['a1', 'a2']);
    expect(back.first.failures, 2);
  });

  test('leaves no temporary file behind', () async {
    await registry.write([a]);
    expect(dir.listSync().map((e) => e.uri.pathSegments.last), [
      'accounts.json',
    ]);
  });
}
