// No "lead" title (Grey 2026-12-14; the-tinkering people-v2): what the
// People list, the switch and the stop messages say about who can add
// people, with one person on the phone and with more.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/security/account_registry.dart';
import 'package:scarab/core/security/pin_rules.dart';
import 'package:scarab/core/security/roles.dart';
import 'package:scarab/core/security/session_message.dart';
import 'package:scarab/features/auth/screens/sign_in_screens.dart';
import 'package:scarab/features/auth/session_message_text.dart';
import 'package:scarab/l10n/app_localizations.dart';

import '../../../helpers/helpers.dart';

void main() {
  final l10n = lookupAppLocalizations(const Locale('en'));
  const secretary = Occupation.isco('3344', 'Medical Secretaries');
  DeviceAccount person({
    required bool adds,
    Set<ScarabRole> roles = const {},
  }) => DeviceAccount(
    id: 'a1',
    name: 'Achieng',
    practitionerId: 'pr1',
    personId: 'urn:uuid:00000000-0000-4000-8000-000000000001',
    salt: const [1, 2, 3],
    kdf: fastKdf,
    roles: roles,
    occupation: secretary,
    addsPeople: adds,
  );

  group("a person's line on People", () {
    test('one person who can add people and holds nothing else: the '
        'occupation alone, no "No role" and no stray dot', () {
      expect(
        personLine(l10n, person(adds: true), people: 1),
        'Medical secretary',
      );
    });
    test('with two people the ability is named', () {
      expect(
        personLine(l10n, person(adds: true), people: 2),
        'Adds people · Medical secretary',
      );
    });
    test('someone with no role and no ability: "No role"', () {
      expect(
        personLine(l10n, person(adds: false), people: 2),
        'No role · Medical secretary',
      );
    });
    test('roles follow the ability', () {
      expect(
        personLine(
          l10n,
          person(adds: true, roles: {ScarabRole.clinician}),
          people: 3,
        ),
        'Adds people, Clinician · Medical secretary',
      );
    });
  });

  group('the note under "Can add people and set PINs"', () {
    test('the only one who can, seen by someone who can: give it away', () {
      expect(
        addsPeopleNote(l10n, lastWhoAdds: true, viewerCan: true),
        'Nobody else on this phone can. Give it to someone else first',
      );
    });
    test('seen by someone who cannot: no instruction they cannot follow', () {
      expect(
        addsPeopleNote(l10n, lastWhoAdds: true, viewerCan: false),
        l10n.peopleCanAddPeopleHint,
      );
    });
    test('not the only one: the plain hint', () {
      expect(
        addsPeopleNote(l10n, lastWhoAdds: false, viewerCan: true),
        l10n.peopleCanAddPeopleHint,
      );
    });
  });

  group('a stopped PIN', () {
    const stopped = PinStopped('Achieng', 10);
    test('someone else can set a new one: ask them, or the recovery code', () {
      expect(
        sessionMessageText(l10n, stopped),
        "Achieng's PIN has stopped working after 10 wrong tries. Ask "
        'someone who can add people on this phone to set a new one, or use '
        'the recovery code.',
      );
    });
    test('nobody else can: only the recovery code, and no ability named', () {
      final t = sessionMessageText(l10n, stopped, alone: true);
      expect(
        t,
        "Achieng's PIN has stopped working after 10 wrong tries. Use the "
        'recovery code.',
      );
      expect(t, isNot(contains('add people')));
    });
    test('a password, alone', () {
      expect(
        sessionMessageText(
          l10n,
          const PinStopped('Achieng', 10, kind: SecretKind.password),
          alone: true,
        ),
        "Achieng's password has stopped working after 10 wrong tries. Use "
        'the recovery code.',
      );
    });
  });
}
