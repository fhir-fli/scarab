"""Mutation check for the recovery code (EMERGENCY-ACCESS.md).

Each mutation removes one rule from lib/core/security/session.dart. The
recovery tests must fail for every one. Run from the repo root:

    python3 -I tool/mutations/recovery_mutations.py OUT.tsv

Writes one line per mutation as it finishes; restores the file after each.
"""
import pathlib
import subprocess
import sys

SRC = pathlib.Path('lib/core/security/session.dart')
TESTS = [
    'test/unit/core/security/recovery_test.dart',
    'test/widget/features/auth/recovery_flow_test.dart',
]

MUTATIONS = [
    ('used code is not replaced',
     """    final (newCode, newRecord) = await _lockUnderNewCode(storeKey);
    await _registry.writeRecovery(newRecord);
    await store.create(RecoveryAudit.used(at: _now()));""",
     """    final newCode = code;
    await store.create(RecoveryAudit.used(at: _now()));"""),
    ('wrong code counted after the try',
     """    record = record.copyWith(failures: record.failures + 1);
    await _registry.writeRecovery(record);
    final storeKey = await _pinWrap.unwrap(
      params: record.kdf,
      wrapped: wrapped,
      pin: code,
      salt: record.salt,
      accountId: RecoveryRecord.vaultName,
    );""",
     """    final storeKey = await _pinWrap.unwrap(
      params: record.kdf,
      wrapped: wrapped,
      pin: code,
      salt: record.salt,
      accountId: RecoveryRecord.vaultName,
    );
    record = record.copyWith(failures: record.failures + 1);
    await _registry.writeRecovery(record);"""),
    ('no stop after ten wrong codes',
     """      if (record.failures >= maxFailures) {
        await _vault.remove(RecoveryRecord.vaultName);""",
     """      if (record.failures >= maxFailures * 1000) {
        await _vault.remove(RecoveryRecord.vaultName);"""),
    ('malformed input counted',
     """    if (code == null) {
      // Not counted""",
     """    if (code == null && input.isEmpty) {
      // Not counted"""),
    ('acknowledged notices shown again',
     """        if (!seen.contains(e.id!.valueString) &&""",
     """        if (true &&"""),
    ('no audit for a PIN set in recovery',
     """    final account = await _setPin(current.storeKey, accountId, newPin);
    await current.store.create(""",
     """    final account = await _setPin(current.storeKey, accountId, newPin);
    if (account.id.isEmpty) await current.store.create("""),
    ('recovery session never times out',
     """        await lock(message: const RecoveryEnded());""",
     """        _schedule();"""),
    ('first account gets no code',
     """      await _signIn(account, store, storeKey, recoveryCode: code);""",
     """      await _signIn(account, store, storeKey);"""),
    ('written-down mark never set',
     """      await _registry.writeRecovery(record.copyWith(recorded: true));""",
     """      await _registry.writeRecovery(record);"""),
    ('recovery may reset PINs as if signed in',
     """    final current = _requireRecovering();
    _requireGoodPin(newPin);""",
     """    final current = _requireRecovering();"""),
]


def main() -> None:
    out = open(sys.argv[1], 'w')
    original = SRC.read_text()
    try:
        for name, old, new in MUTATIONS:
            assert original.count(old) == 1, name
            SRC.write_text(original.replace(old, new))
            r = subprocess.run(
                ['flutter', 'test', *TESTS],
                capture_output=True, text=True)
            verdict = 'caught' if r.returncode != 0 else 'MISSED'
            out.write(f'{verdict}\t{name}\n')
            out.flush()
            print(verdict, name, flush=True)
    finally:
        SRC.write_text(original)


if __name__ == '__main__':
    main()
