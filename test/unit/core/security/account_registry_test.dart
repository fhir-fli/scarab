import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/core/security/account_registry.dart';
import 'package:scarab/core/security/pin_rules.dart';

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
  );

  test('no file is no accounts', () async {
    expect(await registry.read(), isEmpty);
  });

  test('round-trips every field', () async {
    final changed = a.copyWith(
      failures: 3,
      disabled: true,
      lead: true,
      mustChangePin: true,
      secretKind: SecretKind.password,
      biometric: true,
      biometricFailures: 2,
    );
    await registry.write([changed]);
    final back = (await registry.read()).single;
    expect(back.toJson(), changed.toJson());
  });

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
    );
    await registry.write([a, b]);
    await registry.update('a2', (x) => x.copyWith(failures: 1));
    final back = await registry.read();
    expect(back.map((x) => x.failures), [0, 1]);
    expect(back.map((x) => x.name), ['Achieng', 'Okello']);
  });

  test('leaves no temporary file behind', () async {
    await registry.write([a]);
    expect(dir.listSync().map((e) => e.uri.pathSegments.last), [
      'accounts.json',
    ]);
  });
}
