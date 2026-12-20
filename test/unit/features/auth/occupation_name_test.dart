// Job names on screen (Grey 2026-12-19): ISCO-08 titles name groups
// ("Nursing Professionals"); the screen names one person ("Professional
// nurse") in the reader's language, and the record keeps the ILO's title.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/security/roles.dart';
import 'package:scarab/features/auth/widgets/work_form.dart';
import 'package:scarab/l10n/app_localizations.dart';

void main() {
  final en = lookupAppLocalizations(const Locale('en'));

  test('English: one person, from the ILO examples or the title in the '
      'singular', () {
    expect(
      {
        for (final o in Occupation.usual) o.code: occupationName(en, o),
      },
      {
        '2211': 'Generalist medical practitioner',
        '2212': 'Specialist medical practitioner',
        '2221': 'Professional nurse',
        '2222': 'Professional midwife',
        '2240': 'Paramedical practitioner',
        '3221': 'Associate professional nurse',
        '3258': 'Ambulance worker',
        '3253': 'Community health worker',
        '3344': 'Medical secretary',
        '3252': 'Medical records technician',
        '4132': 'Data entry clerk',
        '1342': 'Health service manager',
      },
    );
  });

  test('every language names every usual job, never the English group '
      'title, and no two jobs alike', () {
    for (final locale in AppLocalizations.supportedLocales) {
      final l10n = lookupAppLocalizations(locale);
      final names = [for (final o in Occupation.usual) occupationName(l10n, o)];
      for (final (i, o) in Occupation.usual.indexed) {
        expect(names[i], isNot(o.title), reason: '$locale ${o.code}');
        expect(names[i].trim(), isNotEmpty, reason: '$locale ${o.code}');
      }
      expect(names.toSet(), hasLength(names.length), reason: '$locale');
    }
  });

  test('their own words, and a code with no name here, show as stored', () {
    expect(
      occupationName(en, const Occupation.other('Interpreter')),
      'Interpreter',
    );
    expect(
      occupationName(en, const Occupation.isco('2261', 'Dentists')),
      'Dentists',
    );
  });

  // French and Spanish: the ILO's 2008 resolution titles (resol08.pdf) in
  // the singular, except French 2221: "Cadre infirmier" reads as a nurse
  // manager, so it pairs with 3221's "(niveau intermédiaire)" instead.
  test('French and Spanish follow the ILO resolution titles', () {
    String names(String lang) => [
      for (final o in Occupation.usual)
        occupationName(lookupAppLocalizations(Locale(lang)), o),
    ].join(' | ');
    expect(
      names('fr'),
      'Médecin généraliste | Médecin spécialiste | '
      'Infirmier (niveau supérieur) | Sage-femme | Praticien paramédical | '
      'Infirmier (niveau intermédiaire) | Ambulancier | '
      'Agent de santé communautaire | Secrétaire médical | '
      'Technicien de dossiers médicaux | Opérateur sur clavier numérique | '
      'Cadre de direction, services de santé',
    );
    expect(
      names('es'),
      'Médico general | Médico especialista | Profesional de enfermería | '
      'Profesional de partería | Practicante paramédico | '
      'Profesional de nivel medio de enfermería | Ayudante de ambulancia | '
      'Trabajador comunitario de la salud | Secretario médico | '
      'Técnico en documentación sanitaria | Grabador de datos | '
      'Director de servicios de salud',
    );
  });
}
