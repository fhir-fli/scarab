"""Runs a list of mutations, several at once, for the lists beside it.

    python3 -I tool/mutations/LIST.py OUT.tsv WORKDIR [N] [NAME...]

Run from the repo root, on a committed tree. N (4) run at once, each in its
own git worktree of HEAD under WORKDIR, removed at the end: this checkout is
never changed. With NAMEs, only those whose name holds one. Writes one line
per mutation as it finishes: caught, MISSED, or NOT BUILT (it does not
compile, and is to be repaired).
"""
import pathlib
import queue
import subprocess
import sys
import threading


def main(mutations: list, baseline: list[list[str]]) -> None:
    out_path, work = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
    n = int(sys.argv[3]) if len(sys.argv) > 3 else 4
    names = sys.argv[4:]
    todo = [m for m in mutations
            if not names or any(x in m[0] for x in names)]
    # Every target first, so a stale one stops the run before any test.
    for name, path, old, _, _ in todo:
        found = pathlib.Path(path).read_text().count(old)
        assert found == 1, (name, found)
    out = out_path.open('w')
    lock, jobs, missed = threading.Lock(), queue.Queue(), []
    for m in todo:
        jobs.put(m)

    def work_in(tree: pathlib.Path) -> None:
        def sh(*a: str) -> subprocess.CompletedProcess:
            return subprocess.run(a, cwd=tree, capture_output=True, text=True)
        assert sh('flutter', 'pub', 'get').returncode == 0
        for tests in baseline:
            assert sh('flutter', 'test', *tests).returncode == 0, 'fails unbroken'
        while True:
            try:
                name, path, old, new, tests = jobs.get_nowait()
            except queue.Empty:
                return
            f = tree / path
            original = f.read_text()
            f.write_text(original.replace(old, new))
            r = sh('flutter', 'test', '--fail-fast', *tests)
            f.write_text(original)
            text = r.stdout + r.stderr
            # A mutation that does not compile proves nothing.
            verdict = ('MISSED' if r.returncode == 0 else
                       'NOT BUILT' if 'Compilation failed' in text else 'caught')
            with lock:
                if verdict != 'caught':
                    missed.append(name)
                out.write(f'{verdict}\t{name}\n')
                out.flush()
                print(verdict, name, flush=True)

    trees = [work / f'mut-{i}' for i in range(n)]
    try:
        for t in trees:
            subprocess.run(['git', 'worktree', 'add', '--detach', str(t), 'HEAD'],
                           check=True, capture_output=True)
        ts = [threading.Thread(target=work_in, args=(t,)) for t in trees]
        for t in ts:
            t.start()
        for t in ts:
            t.join()
    finally:
        for t in trees:
            subprocess.run(['git', 'worktree', 'remove', '--force', str(t)],
                           capture_output=True)
    ran = len(out_path.read_text().splitlines())
    print(f'{ran} of {len(todo)} ran, {len(missed)} not caught', flush=True)
    sys.exit(1 if missed or ran != len(todo) else 0)
