"""List every function in the HL7 EHR System Functional Model (ISO/HL7 10781).

Downloads the published FHIR package of the model (hl7.ehrs.uv.ehrsfmr2) and
writes one row per function: id, title, number of conformance criteria. The
roadmap uses this list to say, function by function, what scarab does, will
do, or does not do. The model is the reference for what an EHR system covers.

Run: python3 tool/ehrsfm/functions.py
Writes: tool/ehrsfm/functions.tsv (and prints the counts per section)
"""
import io
import json
import tarfile
import urllib.request
from collections import Counter
from pathlib import Path

URL = 'https://build.fhir.org/ig/HL7/ehrsfm-ig/package.tgz'
OUT = Path(__file__).with_name('functions.tsv')


def main() -> None:
    raw = urllib.request.urlopen(URL).read()
    with tarfile.open(fileobj=io.BytesIO(raw), mode='r:gz') as tar:
        meta = json.load(tar.extractfile('package/package.json'))
        names = sorted(n for n in tar.getnames()
                       if n.startswith('package/Requirements-EHRSFMR2-'))
        counts = Counter()
        criteria = 0
        with OUT.open('w') as out:
            out.write(f"# {meta['name']} {meta['version']} "
                      f"(package date {meta.get('date')})\n")
            out.write('id\ttitle\tcriteria\n')
            for name in names:
                d = json.load(tar.extractfile(name))
                fid = d['id'].removeprefix('EHRSFMR2-')
                n = len(d.get('statement', []))
                counts[fid.split('.')[0]] += 1
                criteria += n
                out.write(f"{fid}\t{d.get('title', '')}\t{n}\n")
                out.flush()
    print(f'{len(names)} functions, {criteria} criteria', flush=True)
    for section, n in sorted(counts.items()):
        print(f'  {section}\t{n}', flush=True)


if __name__ == '__main__':
    main()
