"""Mutation check for the allergy button in the patient banner
(lib/features/chart/widgets/chart_banner.dart, and the words it takes
from chart_card.dart and allergy_record.dart).

Each mutation breaks one thing the button or its popup shows. The chart
screen tests must fail for every one. Run from the repo root:

    python3 -I tool/mutations/allergy_banner_mutations.py OUT.tsv

Writes one line per mutation as it finishes; restores each file from the
copy read at the start, after each mutation and at the end.
"""
import pathlib
import subprocess
import sys

BANNER = 'lib/features/chart/widgets/chart_banner.dart'
CARD = 'lib/features/chart/widgets/chart_card.dart'
RECORD = 'lib/features/chart/allergy_record.dart'
SCREEN = [
    'test/widget/features/chart/chart_screen_test.dart',
    '--name', 'allerg|what is shown and what is not',
]

MUTATIONS = [
    ('the button counts none known as an allergy', BANNER,
     '    final listed = record.active.isNotEmpty;\n    final screen',
     '    final listed =\n        record.active.isNotEmpty || record.noneKnown.isNotEmpty;\n    final screen', SCREEN),
    ('the button says none known when nobody has asked', BANNER,
     '_ => l.allergiesNotAsked,',
     '_ => l.allergiesNone,', SCREEN),
    ('the button says not asked when somebody could not ask', BANNER,
     'AllergyState.couldNotAsk => l.allergiesCouldNotAsk,\n                  _ => l.allergiesNotAsked,',
     '_ => l.allergiesNotAsked,', SCREEN),
    ('the button never says none known', BANNER,
     'AllergyState.noneKnown => l.allergiesNone,\n                  AllergyState.couldNotAsk => l.allergiesCouldNotAsk,',
     'AllergyState.couldNotAsk => l.allergiesCouldNotAsk,', SCREEN),
    ('the button counts one too many', BANNER,
     'label: Text(l.allergiesKnown(record.active.length)),',
     'label: Text(l.allergiesKnown(record.active.length + record.oneKind.length)),', SCREEN),
    ('the popup shows the first allergy only', BANNER,
     '_FocusRow(child: _AllergyRow(a)),',
     'if (a == record.active.first) _FocusRow(child: _AllergyRow(a)),', SCREEN),
    ('the popup hides what the record says', BANNER,
     '                    if (!listed) _AllergyStatus(record),\n',
     '', SCREEN),
    ('the popup hides no known food allergy', BANNER,
     'for (final a in record.oneKind)',
     'for (final a in record.oneKind.skip(1))', SCREEN),
    ('the link reads View all allergies when nothing is listed', BANNER,
     'child: Text(listed ? l.allergiesViewAll : l.allergiesOpen),',
     'child: Text(l.allergiesViewAll),', SCREEN),
    ('the link does nothing', BANNER,
     '            onPressed: widget.onAll,\n',
     '            onPressed: () {},\n', SCREEN),
    ('a long list does not scroll', BANNER,
     '                controller: _scroll,\n                child: Column(',
     '                controller: _scroll,\n                physics: const NeverScrollableScrollPhysics(),\n                child: Column(', SCREEN),
    ('a long list pushes the link off the screen', BANNER,
     'constraints: BoxConstraints(maxHeight: widget.height - 16),',
     'constraints: const BoxConstraints(maxHeight: 5000),', SCREEN),
    ('the reason somebody could not ask is dropped', BANNER,
     '                why.isEmpty\n                    ? l.allergiesCouldNotAsk',
     '                true\n                    ? l.allergiesCouldNotAsk', SCREEN),
    ('the status line says none known when nobody asked', BANNER,
     '_ => l.allergiesNotAskedYet,',
     '_ => l.allergiesNone,', SCREEN),
    ('who asked is hidden', BANNER,
     '          if (asked != null)\n            Text(asked, style: TextStyle(color: muted, fontSize: 12.5)),\n',
     '', SCREEN),
    ('not asked reads as not confirmed', BANNER,
     '  if (record.state == AllergyState.notAsked) return null;\n',
     '', SCREEN),
    ('unconfirmed none known says nothing', BANNER,
     'if (asked == null || when.isEmpty) return l.allergiesNotConfirmed;',
     'if (asked == null || when.isEmpty) return null;', SCREEN),
    ('could not ask reads as confirmed', BANNER,
     'if (record.state == AllergyState.couldNotAsk) {',
     'if (false) {', SCREEN),
    ('who confirmed is dropped', BANNER,
     'return who.isEmpty\n      ? l.allergiesConfirmedAt(when)\n      : l.allergiesConfirmedBy(when, who);',
     'return l.allergiesConfirmedAt(when);', SCREEN),
    ('who tried is dropped', BANNER,
     'return who.isEmpty\n        ? l.allergiesTriedAt(when)\n        : l.allergiesTriedBy(when, who);',
     'return l.allergiesTriedAt(when);', SCREEN),
    ('a confirmation by nobody reads "by" and a blank', BANNER,
     'return who.isEmpty\n      ? l.allergiesConfirmedAt(when)',
     'return false\n      ? l.allergiesConfirmedAt(when)', SCREEN),
    ('the confirmation has the day and no time', BANNER,
     "final when = asked == null ? '' : writtenTime(l, record.list?.date);",
     "final when = asked == null\n      ? ''\n      : clinicalDay(l).format(asked.at ?? DateTime(0));", SCREEN),
    ('an onset date is dropped', BANNER,
     'final FhirDateTime d => writtenTime(l, d),',
     "final FhirDateTime _ => '',", SCREEN),
    ('an onset in words is dropped', BANNER,
     "final FhirString s => s.valueString?.trim() ?? '',",
     "final FhirString _ => '',", SCREEN),
    ('an onset age is dropped', BANNER,
     '      final years? => l.atAge(years),\n      null => ageText(l, age),',
     "      final _? => '',\n      null => ageText(l, age),", SCREEN),
    ('an onset age reads as a bare number', BANNER,
     'final years? => l.atAge(years),',
     'final years? => years,', SCREEN),
    ('an onset period loses its end', BANNER,
     "(final from, final to) => '$from – $to',",
     '(final from, final _) => from,', SCREEN),
    ('an onset range loses its upper age', CARD,
     "  if (years.every((y) => y != null)) return l.atAge(years.join('–'));",
     '  if (years.every((y) => y != null)) return l.atAge(years.first!);', SCREEN),
    ('an onset range loses its unit', CARD,
     "  return '${withUnit(low)}–${withUnit(high)}';",
     "  return '${low.value?.valueString}–${high.value?.valueString}';", SCREEN),
    ('only the first reaction is shown', BANNER,
     'for (final r in a.reaction ?? <AllergyIntoleranceReaction>[])',
     'for (final r in (a.reaction ?? <AllergyIntoleranceReaction>[]).take(1))', SCREEN),
    ('only the first sign of a reaction is shown', BANNER,
     '      r.manifestation\n          .map(reactionWords)',
     '      r.manifestation\n          .take(1)\n          .map(reactionWords)', SCREEN),
    ('the severity is dropped', BANNER,
     '      if (named.isEmpty) severity else named,\n',
     '', SCREEN),
    ('no reaction recorded is not said', BANNER,
     '          if (reactions.isEmpty)\n            Text(l.allergyReactionNone, style: TextStyle(color: muted))\n          else\n            for',
     '          for', SCREEN),
    ('when it happened is not said when unknown', BANNER,
     'when == null ? l.allergyWhenNone : l.allergyWhen(when),',
     "when == null ? '' : l.allergyWhen(when),", SCREEN),
    ('when it happened is not shown', BANNER,
     'when == null ? l.allergyWhenNone : l.allergyWhen(when),',
     'l.allergyWhenNone,', SCREEN),
    ('an allergy with no recorded date says recorded', BANNER,
     'final recorded = a.recordedDate?.valueDateTime == null\n        ? null\n        : writtenTime(l, a.recordedDate);',
     'final recorded = writtenTime(l, a.recordedDate);', SCREEN),
    ('when it was recorded is not shown', BANNER,
     '              if (recorded != null)\n                Text(l.allergyRecorded(recorded), style: small),\n',
     '', SCREEN),
    ('the substance is not named', BANNER,
     '            allergyName(l, a),\n            style',
     "            '',\n            style", SCREEN),
    ('allergies that cannot be read show nothing', BANNER,
     'return Text(l.allergiesUnread, style: TextStyle(color: scheme.error));',
     'return const SizedBox.shrink();', SCREEN),
    ('could not ask reads as not asked in the popup', BANNER,
     '              AllergyState.couldNotAsk =>\n                why.isEmpty\n                    ? l.allergiesCouldNotAsk\n                    : l.allergiesCouldNotAskWhy(why),\n',
     '', SCREEN),
    ('long lines are cut off at the edge of the popup', BANNER,
     '        SizedBox(\n          width: math.min(_popupWidth, screen.width - 2 * _popupMargin),\n          child: _AllergyPopup(record: record, onAll: onAll, height: height),\n        ),',
     '        _AllergyPopup(record: record, onAll: onAll, height: height),', SCREEN),
    ('the popup is wider than a phone', BANNER,
     'width: math.min(_popupWidth, screen.width - 2 * _popupMargin),',
     'width: 2 * _popupWidth,', SCREEN),
    ('a long list has no scroll bar shown', BANNER,
     '              thumbVisibility: true,\n',
     '', SCREEN),
    ('the keyboard cannot reach the allergies', BANNER,
     '_FocusRow(child: _AllergyRow(a)),',
     '_AllergyRow(a),', SCREEN),
    ('an allergy with no substance is a blank line', BANNER,
     'if (words.isEmpty) return l.allergySubstanceNone;',
     'if (words.isEmpty) return words;', SCREEN),
    ('a severity outside the three codes is dropped', BANNER,
     'if (named.isEmpty) severity else named,',
     'named,', SCREEN),
    ('when a reaction began is dropped', BANNER,
     '      writtenTime(l, r.onset),\n',
     '', SCREEN),
    ('what was written about a reaction is dropped', BANNER,
     "    r.description?.valueString?.trim() ?? '',\n",
     '', SCREEN),
    ('a blank onset reads as when', BANNER,
     "final FhirString s => s.valueString?.trim() ?? '',",
     "final FhirString s => s.valueString ?? '',", SCREEN),
    ('an onset age in months is dropped', BANNER,
     '      null => ageText(l, age),',
     "      null => '',", SCREEN),
    ('a period with only a start reads as the day', BANNER,
     "(final from, '') => l.allergyWhenFrom(from),",
     "(final from, '') => from,", SCREEN),
    ('a period with only an end reads as the day', BANNER,
     "('', final to) => l.allergyWhenUntil(to),",
     "('', final to) => to,", SCREEN),
    ('a period with only an end reads as its start', BANNER,
     "('', final to) => l.allergyWhenUntil(to),",
     "('', final to) => l.allergyWhenFrom(to),", SCREEN),
    ('an age range is dropped', BANNER,
     'final Range r => ageRangeText(l, r),',
     "final Range _ => '',", SCREEN),
    ('an age loses its comparator in years', CARD,
     '    ? _compared(a, a.value!.valueString!)\n',
     '    ? a.value!.valueString\n', SCREEN),
    ('an age loses its comparator in other units', CARD,
     "    if (a.value?.valueString case final v?) _compared(a, v),\n    a.unit?.valueString ?? a.code?.valueString,\n  ].nonNulls.join(' ');\n}\n\n/// An age range",
     "    ?a.value?.valueString,\n    a.unit?.valueString ?? a.code?.valueString,\n  ].nonNulls.join(' ');\n}\n\n/// An age range", SCREEN),
    ('an age range with one end reads as the other end', CARD,
     'final y? => low != null ? l.procAgeFrom(y) : l.procAgeTo(y),',
     'final y? => low == null ? l.procAgeFrom(y) : l.procAgeTo(y),', SCREEN),
    ('an age range with one end reads as that age', CARD,
     'final y? => low != null ? l.procAgeFrom(y) : l.procAgeTo(y),',
     'final y? => l.atAge(y),', SCREEN),
    ('blank words hide the name of the code', RECORD,
     "].map((s) => s?.trim() ?? '').firstWhere((s) => s.isNotEmpty, orElse: () => '');",
     "].map((s) => s ?? '').firstWhere((s) => s.isNotEmpty, orElse: () => '');", SCREEN),
    ('only the first coding is read for a name', RECORD,
     '  for (final x in c?.coding ?? <Coding>[]) x.display?.valueString,\n',
     '  c?.coding?.firstOrNull?.display?.valueString,\n', SCREEN),
    ('allergies still being read say not asked', BANNER,
     '    if (record == null) {\n      return const SizedBox.square(\n        dimension: 24,\n        child: CircularProgressIndicator(strokeWidth: 3),\n      );\n    }',
     '    if (record == null) return Text(l.allergiesNotAsked);', SCREEN),
    ('a confirmation dated to the day is given a time', BANNER,
     "final when = asked == null ? '' : writtenTime(l, record.list?.date);",
     "final when = asked?.at == null ? '' : dayAndTime(l, asked!.at!);", SCREEN),
    ('a comparator is drawn mirrored in right-to-left text', CARD,
     "  final c => '\\u2066$c$number\\u2069',",
     "  final c => '$c$number',", SCREEN),
    ('months are put into words that say years', CARD,
     '            ? l.ageOrOlder(ageText(l, end))\n            : l.ageOrYounger(ageText(l, end)),',
     '            ? l.procAgeFrom(ageText(l, end))\n            : l.procAgeTo(ageText(l, end)),', SCREEN),
    ('months or older reads as months or younger', CARD,
     '        low != null\n            ? l.ageOrOlder(ageText(l, end))',
     '        low == null\n            ? l.ageOrOlder(ageText(l, end))', SCREEN),
    ('an age range end with a unit and no number is shown', CARD,
     "    if (end.value == null) return '';\n",
     '', SCREEN),
    ('ends in different units lose the unit of years', CARD,
     "  return '${withUnit(low)}–${withUnit(high)}';",
     "  return '${ageText(l, low)}–${ageText(l, high)}';", SCREEN),
    ('the popup ignores the on-screen keyboard', BANNER,
     'final height = (screen.height - keyboard) * 0.7;',
     'final height = screen.height * 0.7;', SCREEN),
    ('the row in focus is not marked', BANNER,
     '          border: _focused\n',
     '          border: false\n', SCREEN),
    ('no known food allergy with a code alone shows the number', BANNER,
     '  return named.isEmpty ? words : named;',
     '  return words;', SCREEN),
    ('a substance that is a code alone is blanked', BANNER,
     '  return named.isEmpty ? words : named;',
     '  return named;', SCREEN),
]


def main() -> None:
    out = open(sys.argv[1], 'w')
    saved = {f: pathlib.Path(f).read_text() for f in {m[1] for m in MUTATIONS}}
    # Every target first, so a stale one stops the run before any test.
    for name, path, old, _, _ in MUTATIONS:
        assert saved[path].count(old) == 1, name
    missed = 0
    try:
        for name, path, old, new, tests in MUTATIONS:
            original = saved[path]
            pathlib.Path(path).write_text(original.replace(old, new))
            r = subprocess.run(
                ['flutter', 'test', *tests], capture_output=True, text=True)
            pathlib.Path(path).write_text(original)
            verdict = 'caught' if r.returncode != 0 else 'MISSED'
            missed += verdict == 'MISSED'
            out.write(f'{verdict}\t{name}\n')
            out.flush()
            print(verdict, name, flush=True)
    finally:
        for f, text in saved.items():
            pathlib.Path(f).write_text(text)
    sys.exit(1 if missed else 0)


if __name__ == '__main__':
    main()
