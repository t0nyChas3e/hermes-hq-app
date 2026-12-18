import test from 'node:test'
import assert from 'node:assert/strict'
import { mkdir, mkdtemp, realpath, rm } from 'node:fs/promises'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { agentOperations } from '../electron/agent'
import { Profiles } from '../electron/profiles'
import { taskChange } from '../electron/taskChanges'
import { projectFolder, projectLink } from '../src/shared/taskActions'
import { normalizeTaskList } from '../src/shared/tasks'
import { hasTasks, prepareTasks } from './support/tasks'

const studio = { key: '/work/Studio', label: 'Studio' }
const garden = { key: '/work/Garden', label: 'Garden' }

test('the list snapshot keeps project links and the capability, and drops what the add-on would drop', () => {
  const list = normalizeTaskList({
    rev: 2,
    project_links: true,
    tasks: [],
    sections: [
      { id: 'a', name: 'Studio', project: studio },
      { id: 'b', name: 'Loose', project: { key: 'relative/folder', label: 'x' } },
      { id: 'c', name: 'Id only', project: { key: 'id:jasper/p1', label: 'Notes' } },
      { id: 'd', name: 'Bare' },
    ],
  })
  assert.equal(list.projectLinks, true)
  assert.deepEqual(list.sections?.map((s) => s.project), [studio, undefined, { key: 'id:jasper/p1', label: 'Notes' }, undefined])
  assert.equal('project' in list.sections![1], false)
  assert.equal(normalizeTaskList({ rev: 1, tasks: [] }).projectLinks, false)
})

test('a project link needs a folder or id key and gets a label from the folder when none is sent', () => {
  assert.deepEqual(projectLink({ key: '/work/Studio/' }), { key: '/work/Studio/', label: 'Studio' })
  assert.deepEqual(projectLink({ key: 'C:\\Work\\Studio', label: 'Studio' }), { key: 'C:\\Work\\Studio', label: 'Studio' })
  for (const bad of [null, {}, { key: '' }, { key: 'Studio', label: 'Studio' }, { key: '/' + 'x'.repeat(512) }, 'Studio'])
    assert.equal(projectLink(bad), undefined)
  assert.equal(projectFolder('/work/Studio'), true)
  assert.equal(projectFolder('id:jasper/p1'), false)
})

test('the list change keeps, sets or clears the link and refuses a malformed one', () => {
  const change = (section: object) => taskChange({ kind: 'section', rev: 1, section: { id: 'a', name: 'Studio', ...section } }, () => true)
  const kept = change({}) as { section: object }
  assert.equal('project' in kept.section, false)
  assert.deepEqual((change({ project: studio }) as any).section.project, studio)
  assert.equal((change({ project: null }) as any).section.project, null)
  assert.throws(() => change({ project: { key: 'nowhere', label: 'x' } }), /project/)
  assert.throws(() => change({ project: 'Studio' }), /project/)
  assert.equal('icon' in (kept.section as object), false, 'leaving the icon out keeps the saved symbol')
  assert.equal((change({ icon: 'leaf' }) as any).section.icon, 'leaf')
  assert.throws(() => change({ icon: 'Not An Icon' }), /icon/)
})

test(
  'lists link to one project each, through the add-on’s own write, and unlink again',
  { skip: !hasTasks },
  async () => {
    const home = await realpath(await mkdtemp(join(tmpdir(), 'hq-project-links-')))
    const variables = ['HERMES_HOME', 'HERMES_HQ_PUSH_DATA_DIR'] as const
    const original = variables.map((key) => process.env[key])
    try {
      process.env.HERMES_HOME = home
      process.env.HERMES_HQ_PUSH_DATA_DIR = join(home, 'plugin-data', 'hermes-hq-push')
      const profiles = new Profiles(() => {
        throw Error('No gateway in unit tests')
      })
      profiles.rows.set('default', { name: 'default', path: home })
      const path = join(home, 'profiles', 'jasper')
      await mkdir(path, { recursive: true })
      profiles.rows.set('jasper', { name: 'jasper', path })
      await prepareTasks(home)
      const ops = agentOperations(profiles)
      const request = { profile: 'jasper' }
      const read = () => ops.tasks(request)
      const initial = await read()
      assert.equal(initial.projectLinks, true)

      // Create a linked list: the answer and the snapshot both carry the link.
      const first = await ops.taskListCreate({ ...request, rev: initial.rev, name: 'Studio', project: studio })
      assert.deepEqual(first.project, studio)
      const afterFirst = await read()
      assert.deepEqual(afterFirst.sections?.find((s) => s.id === first.id)?.project, studio)
      await assert.rejects(
        ops.taskListCreate({ ...request, rev: afterFirst.rev, name: 'Broken', project: { key: 'nowhere', label: 'x' } as any }),
        /project/,
      )

      // A new list can wear a project's colour and symbol, and keeps them through a rename.
      const styled = await ops.taskListCreate({ ...request, rev: (await read()).rev, name: 'Garden tasks', color: 'teal', icon: 'leaf' })
      assert.equal(styled.color, 'teal')
      assert.equal(styled.icon, 'leaf')
      await assert.rejects(ops.taskListCreate({ ...request, rev: (await read()).rev, name: 'Odd', color: 'plaid' }), /colour/)
      await assert.rejects(ops.taskListCreate({ ...request, rev: (await read()).rev, name: 'Odd', icon: 'not an icon' }), /icon/)

      // A second list takes the same project: the new holder keeps it (1:1).
      const second = await ops.taskListCreate({ ...request, rev: (await read()).rev, name: 'Studio tasks', project: studio })
      const moved = await read()
      assert.equal(moved.sections?.find((s) => s.id === first.id)?.project, undefined)
      assert.deepEqual(moved.sections?.find((s) => s.id === second.id)?.project, studio)

      // A rename leaves the link; setting another project moves it; null clears it.
      const apply = async (id: string, fields: object) => {
        const now = await read()
        const section = now.sections!.find((s) => s.id === id)!
        return ops.taskChange({ ...request, change: { kind: 'section', rev: now.rev, section: { ...section, ...fields } } })
      }
      const kept = await apply(styled.id, { name: 'Garden work' })
      assert.equal(kept.sections?.find((s) => s.id === styled.id)?.icon, 'leaf')
      const renamed = await apply(second.id, { name: 'Studio work' })
      assert.deepEqual(renamed.sections?.find((s) => s.id === second.id)?.project, studio)
      await apply(first.id, { project: studio })
      const swapped = await read()
      assert.deepEqual(swapped.sections?.find((s) => s.id === first.id)?.project, studio)
      assert.equal(swapped.sections?.find((s) => s.id === second.id)?.project, undefined)
      await apply(first.id, { project: garden })
      assert.deepEqual((await read()).sections?.find((s) => s.id === first.id)?.project, garden)
      await apply(first.id, { project: null })
      assert.equal((await read()).sections?.find((s) => s.id === first.id)?.project, undefined)

      // Deleting a linked list frees the project.
      await apply(second.id, { project: studio })
      const now = await read()
      await ops.taskChange({ ...request, change: { kind: 'section', rev: now.rev, section: now.sections!.find((s) => s.id === second.id)!, remove: true } })
      assert.equal((await read()).sections?.some((s) => s.project), false)
    } finally {
      variables.forEach((key, i) => {
        if (original[i] === undefined) delete process.env[key]
        else process.env[key] = original[i]
      })
      await rm(home, { recursive: true, force: true })
    }
  },
)
