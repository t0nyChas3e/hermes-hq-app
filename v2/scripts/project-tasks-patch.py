#!/usr/bin/env python3
"""Regenerate native/project-tasks.patch (the Tasks block on the iPhone/iPad project page).

The original app's branch holds the feature as plain source changes. v2 builds iOS from the pinned archive plus
ordered native/*.patch files, so this script re-cuts those changes against the tree those patches produce:

  1. assemble the mobile tree without this patch (scripts/workspace.py, same steps as `npm run build:ios`)
  2. apply the branch's non-test App/ and HermesKit/ changes (FROM..BRANCH) to it
  3. rework the hunks that no longer fit once v2's patches have run (REWORKS below; each asserts its anchor)
  4. write the result as one patch and check it applies to a clean copy of that tree

Run it again after a pin move or a new commit on the branch:

  python3 scripts/project-tasks-patch.py [--source ~/Projects/hq/app] [--branch feat/project-tasks-work] [--from 83273eb8]

If the branch is merged upstream and REV moves past it, delete native/project-tasks.patch and the hook in
workspace.py instead of running this. Test-only paths (Tests/, UITests/, project.yml) are not part of the patch;
the unit tests live in tests/ios-models and are copied in by workspace.py.
"""
import argparse
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import workspace  # noqa: E402

BASE = workspace.BASE
PATCH = BASE / 'native/project-tasks.patch'
PATHS = ('App', 'HermesKit')
SESSIONS = 'App/Sessions/SessionsViewController.swift'

# (file, old, new): the two hunks of SessionsViewController.swift that v2's phone-sessions and page-input patches
# move out from under the branch's version. The old text is v2's, the new text is the branch's change on top of it.
REWORKS = [
    (SESSIONS,
     "            groups = store.listGroups(order: chipBots.map(\\.id), botNames: names, phoneSessions: compactSessions)\n",
     "            groups = projectTasks.withTaskCounts(store.listGroups(order: chipBots.map(\\.id), botNames: names, phoneSessions: compactSessions), sessions: store)   // [tasks-projects]\n"
     "            store.projectTaskStates = ProjectTasksBlock.pillStates(store.projectEntries(order: chipBots.map(\\.id), bot: store.botFilter), sessions: store)\n"),
    (SESSIONS,
     "    private func filterElements(_ state: SessionFilterState) -> [UIMenuElement] {\n"
     "        var elements = SessionFilterMenu",
     "    private func filterElements(_ state: SessionFilterState) -> [UIMenuElement] {\n"
     "        let base = baseFilterElements(state)\n"
     "        // [tasks-projects] The project page's own Tasks section, first.\n"
     "        guard let tasks = projectTasks.filterMenu(pageKey: projectPageKey, sessions: store, changed: { [weak self] in self?.reload(animated: true) }) else { return base }\n"
     "        return [tasks] + base\n"
     "    }\n\n"
     "    private func baseFilterElements(_ state: SessionFilterState) -> [UIMenuElement] {\n"
     "        var elements = SessionFilterMenu"),
]


def git(*args, cwd=None, env=None, check=True, **kw):
    return subprocess.run(['git', *map(str, args)], cwd=cwd, check=check, env=env, **kw)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('--source', default=str(Path.home() / 'Projects/hq/app'), help='repo holding the branch')
    parser.add_argument('--branch', default='feat/project-tasks-work')
    parser.add_argument('--from', dest='base_rev', default='83273eb8', help='where the branch left upstream main')
    parser.add_argument('--keep', action='store_true', help='keep the assembled tree and print its path')
    args = parser.parse_args()

    # The assembled tree sits under v2/release, inside this repo. Stop git from finding it: the icon check
    # would otherwise compare the tree against this repo's own `main`.
    os.environ['GIT_CEILING_DIRECTORIES'] = str(BASE / 'release')
    raw = subprocess.run(['git', '-C', args.source, 'diff', '--binary', args.base_rev, args.branch, '--', *PATHS],
                         check=True, capture_output=True).stdout
    if not raw:
        sys.exit(f'No App/ or HermesKit/ changes in {args.base_rev}..{args.branch}.')

    workspace.BUILD.mkdir(parents=True, exist_ok=True)
    workspace.PROJECT_TASKS = False
    tmp = tempfile.mkdtemp(dir=workspace.BUILD, prefix='project-tasks-')
    src = Path(tmp)
    try:
        workspace.assemble(src, True)
        ident = ['-c', 'user.email=hq@example.invalid', '-c', 'user.name=hq']
        git('init', '-q', '.', cwd=src)
        git('add', '-A', '-f', cwd=src, stdout=subprocess.DEVNULL)
        git(*ident, 'commit', '-qm', 'base', cwd=src, stdout=subprocess.DEVNULL)

        # Apply with --reject; only SessionsViewController.swift may reject, and the reworks below cover it.
        done = subprocess.run(['git', 'apply', '--reject', '--whitespace=nowarn', '-'], cwd=src, input=raw,
                              capture_output=True)
        rejects = sorted(p.relative_to(src).as_posix() for p in src.rglob('*.rej'))
        unexpected = [r for r in rejects if r != SESSIONS + '.rej']
        if unexpected or (done.returncode and not rejects):
            sys.exit('Hunks outside SessionsViewController.swift did not apply:\n' + done.stderr.decode()[-2000:])
        for name in rejects:
            (src / name).unlink()
        for orig in src.rglob('*.orig'):
            orig.unlink()
        for path, old, new in REWORKS:
            file = src / path
            text = file.read_text()
            if text.count(old) != 1:
                sys.exit(f'Rework anchor for {path} is gone or ambiguous; v2 moved. Update REWORKS.\n---\n{old}')
            file.write_text(text.replace(old, new))

        git('add', '-A', '-f', '--', *PATHS, cwd=src)
        patch = git('diff', '--cached', '--binary', '--', *PATHS, cwd=src, capture_output=True).stdout
        PATCH.write_bytes(patch)
        print(f'Wrote {PATCH.relative_to(BASE)}: {patch.count(b"diff --git")} files, {len(patch.splitlines())} lines '
              f'(rejects reworked: {len(rejects)} file, {len(REWORKS)} edits)')

        # It must apply to a clean copy of the tree it was cut from.
        git('reset', '-q', '--hard', 'HEAD', cwd=src)
        git('clean', '-fdq', '--', *PATHS, cwd=src)
        git('apply', '--check', PATCH, cwd=src)
        print('Applies cleanly to the assembled tree without it.')
        if args.keep:
            print('Tree kept at', src)
            return
    finally:
        if not args.keep:
            shutil.rmtree(tmp, ignore_errors=True)


if __name__ == '__main__':
    main()
