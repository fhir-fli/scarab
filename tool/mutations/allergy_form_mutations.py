"""Mutation check for the allergy form
(lib/features/chart/widgets/allergy_form.dart), its place in the chart and
the page's buttons for it.

Each mutation breaks one thing; the tests named must fail for every one.
Run from the repo root (see
run_mutations.py):

    python3 -I tool/mutations/allergy_form_mutations.py OUT.tsv WORKDIR [N] [NAME...]
"""
import pathlib
import sys

FORM = 'lib/features/chart/widgets/allergy_form.dart'
CHART = 'lib/features/chart/screens/chart_screen.dart'
PAGE = 'lib/features/chart/screens/allergies_screen.dart'
RECORD = 'lib/features/chart/allergy_record.dart'
T = ['test/widget/features/chart/allergy_form_test.dart']
NOTE = ['test/widget/features/chart/write_pane_test.dart',
        '--name', 'Copy into my note']

MUTATIONS = [
    ('a suggested reaction is saved with no code', FORM,
     '(text: r, snomed: allergyReactionCodes[r])', '(text: r, snomed: null)', T),
    ('a typed name does not become the suggestion it matches', FORM,
     '.where((r) => r.toLowerCase() == typed.toLowerCase())', '.where((r) => false)', T),
    ('the severity is not saved', FORM, '      severity: severity,\n', '', T),
    ('who said is not saved', FORM, '      who: who,\n', '', T),
    ('how sure is not saved', FORM, '      confirmed: confirmed,\n', '', T),
    ('Change opens with no reactions', FORM, '          reactionWords(m),\n',
     '          if (false) reactionWords(m),\n', T),
    ('Change opens with no severity', FORM,
     '      severity = reaction?.severity?.valueString;\n', '', T),
    ('Change opens with nobody having said', FORM,
     '      who = whoSaidOf(a.asserter);\n', '', T),
    ('Change opens with no words for when', FORM,
     "      when.text = allergyWhen(a)?.trim() ?? '';\n", '', T),
    ('another status reads as unconfirmed', FORM,
     "          ? false\n          : null;", "          ? false\n          : false;", T),
    ('words for when left alone get a new day', FORM,
     '          : kept || RegExp(', '          : RegExp(', T),
    ('words with no year get no day', FORM,
     ': l.allergyWhenEntered(typed, clinicalDay(l).format(now)),', ': typed,', T),
    ('Arabic digits are not read', FORM, 'c - 0x660 + 0x30', 'c', T),
    ('a severity stays when its reaction goes', FORM,
     "    // A severity is the reaction's: without one it has nothing to say.\n    if (!hasReaction) severity = null;\n", '', T),
    ('a severity is offered with no reaction', FORM,
     'open && d.hasReaction ? (v)', 'open ? (v)', T),
    ('a reaction typed and not added is dropped at the save', FORM,
     '    if (d.busy) return;\n    d.addTyped();\n', '    if (d.busy) return;\n', T),
    ('no substance is needed', FORM,
     '    if (d.substance.text.trim().isEmpty) {', '    if (false) {', T),
    ('the allergy is read again before it is changed', FORM,
     '        change: (w, _) =>\n            d.held == null ? w.add(now, entry) : w.change(now, d.held!, entry),',
     '        change: (w, r) => d.held == null\n            ? w.add(now, entry)\n            : w.change(\n                now,\n                r.active.firstWhere((a) => a.id == d.held!.id),\n                entry,\n              ),', T),
    ('one already listed says nothing', FORM,
     '        if (desk.draft == d) d.substanceError = wrong;\n', '', T),
    ('a change by somebody else says nothing', FORM,
     '        _ when d.held != null => l.allergyFormChanged,', "        _ when d.held != null => '',", T),
    ('Save and add another closes the form', FORM,
     '      again: again,\n', '      again: false,\n', T),
    ('the page is not told a save was made', FORM, '    saves++;\n', '', T),
    ('Cancel drops what was typed', FORM,
     '    if (!now.dirty) return close();', '    if (true) return close();', T),
    ('Cancel asks with nothing typed', FORM,
     '    if (!now.dirty) return close();\n', '', T),
    ('another entry takes the form without asking', FORM,
     '      if (now.dirty) {\n        now.set', '      if (false) {\n        now.set', T),
    ('the note taking the dock drops the form', FORM,
     '    if (now.dirty || now.busy) {', '    if (false) {', T),
    ('the entry in the form can be retired under it', FORM,
     '    if (now == null || now.heldId != id) return false;', '    if (now == null || now.heldId != null) return false;', T),
    ('Today writes over what was typed', FORM,
     '    if (_d.when.text.trim().isNotEmpty) {', '    if (false) {', T),
    ('the fields are built anew as the keyboard comes up', FORM,
     '      key: _fields,\n', '', T),
    ('picking a suggestion drops what was typed before it', FORM,
     "      _d.reaction.text = '${s.lead}${s.name}';\n", '', T),
    ('Enter never picks the suggestion moved to', FORM,
     '        if (_arrowed) pick();\n', '', T),
    ('Enter always picks the first suggestion', FORM,
     '        if (_arrowed) pick();\n', '        pick();\n', T),
    ('names that start with the words do not come first', FORM,
     '        for (final starts in [true, false])', '        for (final starts in [false, true])', T),
    ('an entry with no substance cannot be given one', FORM,
     '            readOnly: named,', '            readOnly: !adding,', T),
    ('the substance can be changed', FORM, '            readOnly: named,', '            readOnly: false,', T),
    ('a box keeps its button beside it at large text', FORM, '.scale(1) > 1.3;', '.scale(1) > 9;', T),
    ('signs worded alike can be changed', RECORD,
     '              }.length ==\n              r.manifestation.length &&\n', '              }.isNotEmpty &&\n', T),
    ('several reactions can be changed', RECORD,
     '    (a.reaction?.length ?? 0) <= 1 &&\n', '', T),
    ('the form is not shown in the dock', CHART,
     '    final form = _allergies.shown ? _allergies.draft : null;',
     '    const AllergyDraft? form = null;', T),
    ('an unsaved allergy put aside is not said', CHART,
     '                if (_allergies.held && !typing)', '                if (false)', T),
    ('leaving the chart drops the form', CHART,
     '          canPop: _allergies.draft == null,', '          canPop: true,', T),
    ('Back acts on the form behind the open menu', CHART,
     '    if (_scaffold.currentState?.isDrawerOpen ?? false) {', '    if (false) {', T),
    ('a save from another page is not said', CHART,
     '      if (_section != ChartSection.allergies) {', '      if (false) {', T),
    ('Copy into my note leaves the form in the dock', CHART,
     '    _toNote();\n    return', '    setState(() => _writing = true);\n    return', NOTE),
    ('the page does not say a save was made', PAGE, '    _say(desk.said);\n', '', T),
    ('an entry that cannot be changed does not say why', PAGE,
     '          if (writes && allergyInIt && !changes)', '          if (false)', T),
    ('an entry the form cannot show has Change', PAGE,
     '    final changes = allergyInIt && canChangeAllergy(a);', '    final changes = allergyInIt;', T),
]


if __name__ == '__main__':
    sys.path.insert(0, str(pathlib.Path(__file__).parent))
    import run_mutations
    run_mutations.main(MUTATIONS, [T])
