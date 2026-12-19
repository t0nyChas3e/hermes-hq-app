import test from 'node:test'
import assert from 'node:assert/strict'
import type { HQTask } from '../src/shared/tasks'
import type { TaskSection } from '../src/shared/taskActions'
import { taskDates } from '../src/shared/taskViews'
import {
  addPlan, allTasksWords, blockRows, countTasks, countWords, emptyWords, filtered, holderOf, linkPrompt, linking,
  listForProject, listLook, nameMatches, newListFields, openTags, parseView, picks, projectOfList, sorted, standardView,
  viewHidden, viewString, workBot, type ProjectEntry, type ProjectTaskView,
} from '../src/shared/projectTasks'

// Noon, 14 Dec 2026. The cases and strings below are the ones the iPhone and
// iPad app tests (ProjectTaskViewTests, ProjectTasksTests) use.
const clock = taskDates('en', 'UTC', new Date('2026-12-14T12:00:00Z'))

function task(id: string, f: Partial<HQTask> & { who?: HQTask['who'] } = {}): HQTask {
  return { id, rev: 1, title: id, status: 'open', who: 'me', bot: null, position: 0, priority: 0, tags: [], starts: '', ...f } as HQTask
}
const ids = (rows: HQTask[]) => rows.map((t) => t.id)
const view = (show: ProjectTaskView['show'], rest: Partial<ProjectTaskView> = {}): ProjectTaskView => ({ ...standardView, show, ...rest })

test('the default view stores nothing and nothing stored is the default', () => {
  assert.equal(viewString(standardView), '')
  assert.deepEqual(parseView(undefined), standardView)
  assert.deepEqual(parseView(''), standardView)
  assert.deepEqual(parseView(null), standardView)
})

test('strings written by the Swift codec read the same here, and ours match them', () => {
  // Every string here was produced by compiling and running the Swift ProjectTaskView.swift (its `raw` and
  // `init(raw:)`) on the same choices, 18 Dec 2026.
  const fixtures: [string, ProjectTaskView][] = [
    ['show=hidden', view('hidden')],
    ['show=all', view('all')],
    ['show=upcoming;sort=priority;who=bot;tag=home', view('upcoming', { sort: 'priority', who: 'bot', tag: 'home' })],
    ['show=needs;sort=due', view('needs', { sort: 'due' })],
    ['sort=list;who=together', view('today-needs', { sort: 'list', who: 'together' })],
    ['sort=newest;tag=Q4 plan', view('today-needs', { sort: 'newest', tag: 'Q4 plan' })],
    ['show=today;who=me', view('today', { who: 'me' })],
  ]
  for (const [raw, expected] of fixtures) {
    assert.deepEqual(parseView(raw), expected, raw)
    assert.equal(viewString(expected), raw, raw)
  }
})

test('unreadable parts read as the default for that part, as on the iPhone', () => {
  assert.deepEqual(parseView('show=nope;sort=??;who=x;junk;='), standardView)
  assert.equal(viewHidden(parseView('show=hidden')), true)
  assert.deepEqual(parseView('show=hidden;show=nope'), standardView)
  assert.deepEqual(parseView(';;sort=due;;'), { ...standardView, sort: 'due' })
  assert.deepEqual(parseView('tag='), standardView)
  // A semicolon inside a tag cannot survive the format: both clients write a space.
  assert.equal(viewString(view('all', { tag: 'a;b' })), 'show=all;tag=a b')
  // The value keeps everything after the first "=".
  assert.equal(parseView('tag=a=b').tag, 'a=b')
  assert.equal(parseView(42 as unknown).show, 'today-needs')
})

test('Today is due today or before, or started; Upcoming is later or not started', () => {
  const overdue = task('overdue', { due: '2026-12-10' }), today = task('today', { due: '2026-12-14' }), later = task('later', { due: '2026-12-20' })
  const none = task('none'), started = task('started', { starts: '2026-12-13' }), notYet = task('notyet', { due: '2026-12-14', starts: '2026-12-16' })
  const open = [overdue, today, later, none, started, notYet]
  assert.deepEqual(ids(filtered(open, view('today'), clock)), ['overdue', 'today', 'started'])
  assert.deepEqual(ids(filtered(open, view('upcoming'), clock)), ['later', 'notyet'])
  assert.equal(filtered(open, view('all'), clock).length, 6)
  // A time on the due day is still that day.
  assert.deepEqual(ids(filtered([task('t', { due: '2026-12-14T08:30:00Z' })], view('today'), clock)), ['t'])
})

test('Needs You is a question or a finished part; the default adds today', () => {
  const open = [task('q', { status: 'needs_you' }), task('r', { status: 'ready' }), task('w', { status: 'working' }), task('o')]
  assert.deepEqual(ids(filtered(open, view('needs'), clock)), ['q', 'r'])
  const mixed = [task('today', { due: '2026-12-14' }), task('q', { status: 'needs_you', due: '2026-12-30' }),
    task('later', { due: '2026-12-30' }), task('w', { status: 'working' })]
  assert.deepEqual(ids(filtered(mixed, standardView, clock)), ['today', 'q'])
})

test('Hidden shows nothing; Who and Tag narrow, tags fold', () => {
  const open = [task('a', { who: 'bot', tags: ['Home'] }), task('b', { who: 'me', tags: ['work'] }), task('c', { who: 'together' })]
  assert.deepEqual(filtered(open, view('hidden'), clock), [])
  assert.deepEqual(ids(filtered(open, view('all', { who: 'bot' }), clock)), ['a'])
  assert.deepEqual(ids(filtered(open, view('all', { tag: 'home' }), clock)), ['a'])
  assert.deepEqual(openTags(open), ['home', 'work'])
})

test('every sort is stable and a tie falls to the list’s order', () => {
  const a = task('a', { due: '2026-12-20', priority: 3, position: 3, created_at: '2026-12-01T10:00:00Z' })
  const b = task('b', { due: '2026-12-15', priority: 1, position: 2, created_at: '2026-12-03T10:00:00Z' })
  const c = task('c', { priority: 0, position: 1, created_at: '2026-12-02T10:00:00Z' })
  const d = task('d', { due: '2026-12-15', priority: 1, position: 4, created_at: '2026-12-04T10:00:00Z' })
  const all = [a, b, c, d]
  assert.deepEqual(ids(sorted(all, 'list')), ['c', 'b', 'a', 'd'])
  assert.deepEqual(ids(sorted(all, 'due')), ['b', 'd', 'a', 'c'])
  assert.deepEqual(ids(sorted(all, 'priority')), ['b', 'd', 'a', 'c'])
  assert.deepEqual(ids(sorted(all, 'newest')), ['d', 'b', 'c', 'a'])
  assert.deepEqual(ids(sorted([...all].reverse(), 'due')), ['b', 'd', 'a', 'c'])
})

test('Smart puts needs you, then finished, then working, then the rest', () => {
  const open = [task('o', { position: 1 }), task('w', { status: 'working', position: 2 }), task('r', { status: 'ready', position: 3 }),
    task('q', { status: 'needs_you', position: 4 })]
  assert.deepEqual(ids(sorted(open, 'smart')), ['q', 'r', 'w', 'o'])
})

test('the block shows three but never hides what needs you, five at most', () => {
  const plain = [1, 2, 3, 4, 5, 6].map((n) => task('p' + n, { due: '2026-12-14', position: n }))
  assert.equal(blockRows(plain, standardView, clock).length, 3)
  const urgent = [1, 2, 3, 4].map((n) => task('q' + n, { status: 'needs_you', position: n }))
  assert.equal(blockRows([...urgent, ...plain], standardView, clock).length, 4)
  const many = [1, 2, 3, 4, 5, 6, 7, 8, 9].map((n) => task('m' + n, { status: 'needs_you', position: n }))
  assert.equal(blockRows(many, standardView, clock).length, 5)
  assert.deepEqual(blockRows(plain, view('hidden'), clock), [])
})

test('a chip lists its state whatever Show says', () => {
  const open = [task('w', { status: 'working' }), task('o', { due: '2026-12-14' })]
  assert.deepEqual(ids(blockRows(open, standardView, clock)), ['o'])
  assert.deepEqual(ids(blockRows(open, standardView, clock, { chip: 'working' })), ['w'])
})

test('a task this page just made stays under Today & Needs You', () => {
  const open = [task('a', { due: '2026-12-14' }), task('fresh'), task('b', { due: '2026-12-20' })]
  assert.deepEqual(ids(blockRows(open, standardView, clock)), ['a'], 'an undated task is not today’s')
  assert.deepEqual(new Set(ids(blockRows(open, standardView, clock, { keeping: ['fresh'] }))), new Set(['a', 'fresh']))
  assert.deepEqual(ids(blockRows(open, standardView, clock, { keeping: ['gone'] })), ['a'], 'a kept id that is not open adds nothing')
  const full = [1, 2, 3, 4, 5].map((n) => task('t' + n, { due: '2026-12-14', position: n })).concat(task('fresh'))
  const rows = blockRows(full, standardView, clock, { keeping: ['fresh'] })
  assert.equal(rows.length, 3)
  assert.ok(ids(rows).includes('fresh'))
})

test('the empty words say what was filtered, and the foot counts open tasks', () => {
  assert.equal(emptyWords(standardView), 'Nothing for today')
  assert.equal(emptyWords(view('upcoming')), 'Nothing upcoming')
  assert.equal(emptyWords(view('needs')), 'No tasks need you')
  assert.equal(emptyWords(view('all')), 'No open tasks')
  assert.equal(emptyWords(view('all', { who: 'me' })), 'No tasks match')
  assert.equal(emptyWords(standardView, 'working'), 'No tasks are working')
  assert.equal(allTasksWords(7), 'All Tasks, 7')
})

test('counts add up what needs you, what is new and what is working', () => {
  const counts = countTasks([task('q', { status: 'needs_you' }), task('r', { status: 'ready' }), task('w', { status: 'working' }),
    task('w2', { status: 'working' }), task('o')])
  assert.deepEqual(counts, { needs: 1, ready: 1, busy: 2 })
  assert.equal(countWords(counts), '1 need you · 1 new · 2 working')
})

// MARK: Lists and projects

const section = (id: string, name: string, project?: { key: string; label: string }): TaskSection => ({ id, name, today: true, ...(project ? { project } : {}) })
const entry = (key: string, label: string, paths: string[] = []): ProjectEntry => ({ key, label, paths })

test('a project’s list is the one linked to its key or to a folder inside its paths', () => {
  const lists = [section('a', 'Studio', { key: '/work/Studio/', label: 'Studio' }), section('b', 'Garden', { key: '/work/Garden/app', label: 'Garden' })]
  assert.equal(listForProject('/work/Studio', [], lists)?.id, 'a', 'trailing slash folds away')
  assert.equal(listForProject('/work/Garden', ['/work/Garden'], lists)?.id, 'b', 'a repo inside a path finds it')
  assert.equal(listForProject('/work/Other', ['/work/Oth'], lists), undefined, 'a prefix of a name is not a folder')
  assert.equal(listForProject('', [], lists), undefined)
  assert.equal(projectOfList(lists[1], [entry('/work/Garden', 'Garden', ['/work/Garden'])])?.label, 'Garden')
  assert.equal(projectOfList(lists[0], [entry('/work/Other', 'Other')]), undefined, 'a dangling link has no project')
})

test('names match exactly, folded, once per list and per project, and never to a project that has a list', () => {
  const lists = [section('a', ' STUDIO '), section('b', 'Café'), section('c', 'Design', { key: '/work/Design', label: 'Design' }), section('d', 'Studio')]
  const projects = [entry('/work/Studio', 'Studio'), entry('/work/Cafe', 'Cafe'), entry('/work/Design', 'Design'), entry('/work/Studios', 'Studios')]
  const matches = nameMatches(lists, projects, [task('t1', { section: 'a' }), task('t2', { section: 'a', status: 'done' })])
  assert.deepEqual(matches.map((m) => [m.list.id, m.project.key, m.openCount]), [['a', '/work/Studio', 1], ['b', '/work/Cafe', 0]])
})

test('the prompt appears for the page whose project matches, once, unless Not Now was said', () => {
  const lists = [section('a', 'Studio'), section('b', 'Garden')]
  const projects = [entry('/work/Studio', 'Studio'), entry('/work/Garden', 'Garden')]
  const asked = linkPrompt('/work/Studio', [], lists, projects, [], [])
  assert.equal(asked?.list.id, 'a')
  assert.equal(asked?.others.length, 1)
  assert.equal(linkPrompt('/work/Studio', [], lists, projects, [], ['/work/Studio/']), undefined)
  assert.equal(linkPrompt('/work/Other', [], lists, projects, [], []), undefined)
  assert.equal(linkPrompt('/work/Studio', [], [section('a', 'Studio', { key: '/work/Studio', label: 'Studio' })], projects, [], []), undefined)
})

test('pickers list projects without a list first and never an archived one', () => {
  const lists = [section('a', 'Studio', { key: '/work/Studio', label: 'Studio' })]
  const projects = [entry('/work/Studio', 'Studio'), entry('/work/Garden', 'Garden'), entry('/work/Old', 'Old')]
  const list = picks(projects, lists, ['/work/Old'])
  assert.deepEqual(list.map((p) => p.entry.label), ['Garden', 'Studio'])
  assert.equal(list[1].holder?.id, 'a')
  assert.equal(picks(projects, lists, [], 'a')[0].holder, undefined, 'the list’s own project is free for it')
})

test('linking moves the project one to one and unlinking clears it', () => {
  const lists = [section('a', 'Studio', { key: '/work/Studio', label: 'Studio' }), section('b', 'Notes')]
  const moved = linking('b', { key: '/work/Studio', label: 'Studio' }, lists)
  assert.equal(moved[0].project, undefined)
  assert.deepEqual(moved[1].project, { key: '/work/Studio', label: 'Studio' })
  assert.equal(holderOf('/work/Studio', 'b', lists)?.id, 'a')
  assert.equal('project' in linking('a', null, lists)[0], false)
})

test('the first ＋ uses the list, asks about a same-name list, or makes one', () => {
  const lists = [section('a', 'Studio', { key: '/work/Studio', label: 'Studio' }), section('b', 'Garden')]
  assert.deepEqual(addPlan('/work/Studio', 'Studio', [], lists), { kind: 'use', list: lists[0] })
  assert.deepEqual(addPlan('/work/Garden', ' garden', [], lists), { kind: 'ask', list: lists[1] })
  assert.deepEqual(addPlan('/work/Else', 'Else', [], lists), { kind: 'make' })
})

test('a new list wears the project’s look, its name stops at 60 and the colour falls back to the next free one', () => {
  assert.deepEqual(listLook({ symbol: 'leaf', color: 4 }), { icon: 'leaf', color: 'green' })
  assert.deepEqual(listLook({}), { icon: 'folder', color: undefined })
  const lists = [{ ...section('a', 'One'), color: 'blue' }, { ...section('b', 'Two'), color: 'green' }]
  assert.deepEqual(newListFields('  Studio ', { symbol: 'hammer', color: 0 }, lists), { name: 'Studio', color: 'red', icon: 'hammer' })
  assert.deepEqual(newListFields('Studio', {}, lists), { name: 'Studio', color: 'orange' })
  assert.equal(newListFields('x'.repeat(80), {}, []).name.length, 60)
})

test('the choice travels with the other project prefs under the iPhone’s key', async () => {
  const { sessionKeys } = await import('../src/shared/sync')
  assert.ok(sessionKeys.has('projectTaskViews'))
})

test('Work on It picks the task’s Bot, then the list’s, then the project’s, else asks', () => {
  const have = (...ids: string[]) => (id: string) => ids.includes(id)
  const personal = task('p')
  assert.deepEqual(workBot(task('a', { who: 'bot', bot: 'atlas' }), have('jasper'), 'jasper', 'jasper'), { bot: 'atlas', own: true })
  assert.deepEqual(workBot({ ...personal, chat: { profile: 'sage', session_id: 's' } }, have(), 'jasper'), { bot: 'sage', own: true })
  assert.deepEqual(workBot({ ...personal, sourceProfile: 'cove' }, have('cove', 'jasper'), 'jasper', 'atlas'), { bot: 'cove', own: true })
  assert.deepEqual(workBot({ ...personal, sourceProfile: 'gone' }, have('jasper', 'atlas'), 'jasper', 'atlas'), { bot: 'jasper', own: false })
  assert.deepEqual(workBot(personal, have('atlas'), undefined, 'atlas'), { bot: 'atlas', own: false })
  assert.equal(workBot(personal, have(), undefined, 'atlas'), undefined)
  assert.equal(workBot(personal, have('atlas')), undefined)
  assert.equal(workBot(task('a', { who: 'bot', bot: null }), have('atlas'), 'atlas', 'atlas'), undefined)
})
