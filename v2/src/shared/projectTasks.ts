import type { HQTask } from './tasks'
import { taskColors, type ProjectLink, type TaskSection } from './taskActions'
import { taskPosition } from './taskViews'

// The rules behind a project page's Tasks block. Pure: no React, no gateway.
// The stored view string, the row cap, the empty words and the link rules are
// the ones the iPhone and iPad app uses (HermesKit ProjectTaskView and
// ProjectTasks), so a choice made on one device reads the same on the others.

// MARK: The view (Show, Sort, Who, Tag) and its stored string

export type ProjectTaskShow = 'today-needs' | 'all' | 'needs' | 'today' | 'upcoming' | 'hidden'
export type ProjectTaskSort = 'smart' | 'due' | 'priority' | 'list' | 'newest'
export type ProjectTaskWho = 'me' | 'bot' | 'together'
export type ProjectTaskView = { show: ProjectTaskShow; sort: ProjectTaskSort; who?: ProjectTaskWho; tag?: string }

export const showChoices: [ProjectTaskShow, string][] = [
  ['today-needs', 'Today & Needs You'],
  ['all', 'All Open'],
  ['needs', 'Needs You'],
  ['today', 'Today'],
  ['upcoming', 'Upcoming'],
  ['hidden', 'Hidden'],
]
export const sortChoices: [ProjectTaskSort, string][] = [
  ['smart', 'Smart'],
  ['due', 'Due Date'],
  ['priority', 'Priority'],
  ['list', 'List Order'],
  ['newest', 'Newest'],
]
export const whoChoices: [ProjectTaskWho, string][] = [
  ['me', 'Mine'],
  ['bot', 'Bots'],
  ['together', 'Together'],
]
const shows = new Set<string>(showChoices.map(([id]) => id))
const sorts = new Set<string>(sortChoices.map(([id]) => id))
const whos = new Set<string>(whoChoices.map(([id]) => id))

export const standardView: ProjectTaskView = { show: 'today-needs', sort: 'smart' }
export const viewHidden = (view: ProjectTaskView) => view.show === 'hidden'
export const viewNarrowed = (view: ProjectTaskView) => !!view.who || !!view.tag
export const viewStandard = (view: ProjectTaskView) =>
  view.show === 'today-needs' && view.sort === 'smart' && !view.who && !view.tag

// `show=…;sort=…;who=…;tag=…`: a part that is the default is left out, nothing
// stored is all defaults. The order of the parts is part of the format.
export function viewString(view: ProjectTaskView): string {
  const parts: string[] = []
  if (view.show !== 'today-needs') parts.push('show=' + view.show)
  if (view.sort !== 'smart') parts.push('sort=' + view.sort)
  if (view.who) parts.push('who=' + view.who)
  if (view.tag) parts.push('tag=' + view.tag.replaceAll(';', ' '))
  return parts.join(';')
}

// Anything unreadable reads as the default for that part.
export function parseView(raw: unknown): ProjectTaskView {
  const view: ProjectTaskView = { ...standardView }
  for (const part of (typeof raw === 'string' ? raw : '').split(';')) {
    const at = part.indexOf('=')
    if (at < 0) continue
    const key = part.slice(0, at),
      value = part.slice(at + 1)
    if (key === 'show') view.show = shows.has(value) ? (value as ProjectTaskShow) : 'today-needs'
    else if (key === 'sort') view.sort = sorts.has(value) ? (value as ProjectTaskSort) : 'smart'
    else if (key === 'who') {
      if (whos.has(value)) view.who = value as ProjectTaskWho
      else delete view.who
    } else if (key === 'tag') {
      if (value) view.tag = value
      else delete view.tag
    }
  }
  return view
}

export const projectViewKey = 'projectTaskViews'
export const sameView = (a: ProjectTaskView, b: ProjectTaskView) => viewString(a) === viewString(b)

// MARK: Which tasks

// What a task is, in the three words the counts use.
export type ProjectTaskState = 'question' | 'ready' | 'working' | 'open'
export function taskState(task: Pick<HQTask, 'status'>): ProjectTaskState {
  return task.status === 'needs_you' ? 'question'
    : task.status === 'ready' ? 'ready'
    : task.status === 'working' ? 'working'
    : 'open'
}
const stateRank: Record<ProjectTaskState, number> = { question: 0, ready: 1, working: 2, open: 3 }
export const needsYou = (task: Pick<HQTask, 'status'>) => ['question', 'ready'].includes(taskState(task))

export const shownRows = 3
export const hardCap = 5

// The calendar the rules count days in: `today` and a function that turns a due
// or start value into its day ('' for none). `taskDates` is one.
export type Clock = { today: string; day: (raw?: string | null) => string }

const startsByNow = (task: HQTask, clock: Clock) => {
  const start = clock.day(task.starts)
  return !start || start <= clock.today
}
// Today's work: due today or before, or with no due date, started by now. A task
// due later is not today's, even when it has started (it is Upcoming).
export function isToday(task: HQTask, clock: Clock) {
  const due = clock.day(task.due)
  if (due) return due <= clock.today && startsByNow(task, clock)
  return !!clock.day(task.starts) && startsByNow(task, clock)
}
// Later: due after today, or not started yet.
export function isUpcoming(task: HQTask, clock: Clock) {
  if (!startsByNow(task, clock)) return true
  const due = clock.day(task.due)
  return !!due && due > clock.today
}

export const foldedTag = (tag: string) => fold(tag)
// The tags the open tasks carry, folded and sorted (what Tag offers).
export function openTags(open: HQTask[]) {
  return [...new Set(open.flatMap((task) => task.tags ?? []).map(foldedTag).filter(Boolean))].sort()
}

export function openTasks(listId: string, tasks: HQTask[]) {
  return tasks.filter((task) => task.section === listId && task.status !== 'done').sort(own)
}
function own(a: HQTask, b: HQTask) {
  return taskPosition(a) - taskPosition(b) || (a.id < b.id ? -1 : a.id > b.id ? 1 : 0)
}

// `open` narrowed by the view's Show, Who and Tag. Hidden shows nothing.
export function filtered(open: HQTask[], view: ProjectTaskView, clock: Clock) {
  return open.filter((task) => {
    if (view.who && task.who !== view.who) return false
    if (view.tag && !(task.tags ?? []).map(foldedTag).includes(foldedTag(view.tag))) return false
    switch (view.show) {
      case 'hidden': return false
      case 'all': return true
      case 'needs': return needsYou(task)
      case 'today': return isToday(task, clock)
      case 'today-needs': return needsYou(task) || isToday(task, clock)
      case 'upcoming': return isUpcoming(task, clock)
    }
  })
}

const moment = (raw?: string | null) => {
  const time = Date.parse(raw || '')
  return Number.isFinite(time) ? time : undefined
}
// `tasks` in the view's order. Every order breaks a tie by the list's own
// order, then the id, so it never shuffles.
export function sorted(tasks: HQTask[], sort: ProjectTaskSort): HQTask[] {
  const rank = (task: HQTask) => (task.priority ? task.priority : 4)
  const due = (task: HQTask) => moment(task.due) ?? Infinity
  const created = (task: HQTask) => moment(task.created_at) ?? -Infinity
  const copy = [...tasks]
  switch (sort) {
    case 'list': return copy.sort(own)
    case 'due': return copy.sort((a, b) => (due(a) !== due(b) ? (due(a) < due(b) ? -1 : 1) : own(a, b)))
    case 'priority': return copy.sort((a, b) => rank(a) - rank(b) || own(a, b))
    case 'newest': return copy.sort((a, b) => (created(a) !== created(b) ? (created(a) > created(b) ? -1 : 1) : own(a, b)))
    default: return copy.sort(own).sort((a, b) => stateRank[taskState(a)] - stateRank[taskState(b)])
  }
}

// The block's rows: the open tasks the view lets through, in its order, up to
// three, widened to the number that need you (five at most). A chip overrides
// Show: it lists every task in its state (five at most). `keeping` are tasks
// this page just made: a new task has no date, so Today & Needs You would drop
// it the moment it was filed; these stay, whatever the view, until it changes.
export function blockRows(
  open: HQTask[],
  view: ProjectTaskView,
  clock: Clock,
  { chip, keeping = [] }: { chip?: ProjectTaskState; keeping?: string[] } = {},
): HQTask[] {
  if (viewHidden(view)) return []
  if (chip) {
    const state = filtered(open, { ...view, show: 'all' }, clock).filter((task) => taskState(task) === chip)
    return sorted(state, view.sort).slice(0, hardCap)
  }
  const ordered = sorted(filtered(open, view, clock), view.sort)
  const limit = Math.min(hardCap, Math.max(shownRows, ordered.filter(needsYou).length))
  const head = ordered.slice(0, limit)
  const missing = keeping.length ? open.filter((task) => keeping.includes(task.id) && !head.includes(task)) : []
  if (!missing.length) return head
  return sorted([...head.slice(0, Math.max(0, limit - missing.length)), ...missing], view.sort)
}

// What a narrowed block says when nothing matches (its foot still says "All Tasks, N").
export function emptyWords(view: ProjectTaskView, chip?: ProjectTaskState) {
  if (chip) return chipWords(chip)
  if (viewNarrowed(view)) return 'No tasks match'
  switch (view.show) {
    case 'today-needs':
    case 'today': return 'Nothing for today'
    case 'upcoming': return 'Nothing upcoming'
    case 'needs': return 'No tasks need you'
    default: return 'No open tasks'
  }
}
export function chipWords(chip?: ProjectTaskState) {
  return chip === 'question' ? 'No tasks need you'
    : chip === 'ready' ? 'No tasks are new'
    : chip === 'working' ? 'No tasks are working'
    : 'No open tasks'
}
export const allTasksWords = (open: number) => 'All Tasks, ' + open
export const headingWords = (open: number) => (open > 0 ? 'Tasks, ' + open : 'Tasks')

// One line for the Tasks menu: "Today & Needs You · Smart", plus who and tag when set.
export function viewSummary(view: ProjectTaskView) {
  return [
    showChoices.find(([id]) => id === view.show)![1],
    sortChoices.find(([id]) => id === view.sort)![1],
    view.who && whoChoices.find(([id]) => id === view.who)![1],
    view.tag && '#' + view.tag,
  ].filter(Boolean).join(' · ')
}

// MARK: Counts

export type ProjectCounts = { needs: number; ready: number; busy: number }
export const noCounts: ProjectCounts = { needs: 0, ready: 0, busy: 0 }
export function countTasks(open: HQTask[]): ProjectCounts {
  const out = { ...noCounts }
  for (const task of open) {
    const state = taskState(task)
    if (state === 'question') out.needs++
    else if (state === 'ready') out.ready++
    else if (state === 'working') out.busy++
  }
  return out
}
// What a project's tasks add to its header, pill and badge: nothing without a list.
export function projectCounts(sections: TaskSection[], tasks: HQTask[], key: string, paths: string[] = []): ProjectCounts {
  const list = listForProject(key, paths, sections)
  return list ? countTasks(openTasks(list.id, tasks)) : noCounts
}
export const addCounts = (a: ProjectCounts, b: ProjectCounts): ProjectCounts => ({
  needs: a.needs + b.needs,
  ready: a.ready + b.ready,
  busy: a.busy + b.busy,
})
export const hasCounts = (c: ProjectCounts) => c.needs + c.ready + c.busy > 0
export function countWords(c: ProjectCounts) {
  return [c.needs && c.needs + ' need you', c.ready && c.ready + ' new', c.busy && c.busy + ' working'].filter(Boolean).join(' · ')
}

// MARK: Which list is a project's

export type ProjectEntry = { key: string; label: string; paths: string[] }

// The folder as the project key writes it: trimmed, no trailing slash.
export function normal(path: string) {
  let root = path.trim()
  while (root.length > 1 && root.endsWith('/')) root = root.slice(0, -1)
  return root
}
// A name as the match compares it: case, accents and edge spaces folded away.
export function fold(name: string) {
  return name.normalize('NFKD').replace(/\p{M}/gu, '').toLowerCase().trim()
}
const inside = (linked: string, root: string) => linked === root || linked.startsWith(root + '/')

// The list that is `key`'s: the one linked to the key itself, else the one linked
// to a folder one of the project's `paths` holds (a repo added later finds it).
export function listForProject(key: string, paths: string[], sections: TaskSection[]) {
  const here = normal(key)
  if (!here) return
  const hit = sections.find((s) => s.project && normal(s.project.key) === here)
  if (hit) return hit
  const roots = paths.map(normal).filter(Boolean)
  if (!roots.length) return
  return sections.find((s) => {
    const linked = s.project ? normal(s.project.key) : ''
    return !!linked && roots.some((root) => inside(linked, root))
  })
}
// The project a list is linked to, if the link still points at one. Undefined is
// a dangling link ("Folder not found").
export function projectOfList(section: TaskSection, entries: ProjectEntry[]) {
  const linked = section.project ? normal(section.project.key) : ''
  if (!linked) return
  return entries.find((e) => normal(e.key) === linked) ?? entries.find((e) => e.paths.map(normal).some((root) => inside(linked, root)))
}
// The list that already holds `key`, other than `besides`: the move prompt's "X is on Y".
export function holderOf(key: string, besides: string | undefined, sections: TaskSection[]) {
  return sections.find((s) => s.id !== besides && s.project && normal(s.project.key) === normal(key))
}
// The lists after linking `listId` to `project`: the holder before is cleared, as
// the add-on does in the same write, so what shows at once is what the gateway keeps.
export function linking(listId: string, project: ProjectLink | null, sections: TaskSection[]): TaskSection[] {
  return sections.map((s) => {
    if (s.id === listId) return project ? { ...s, project } : withoutProject(s)
    if (project && s.project && normal(s.project.key) === normal(project.key)) return withoutProject(s)
    return s
  })
}
function withoutProject(section: TaskSection) {
  const { project: _drop, ...rest } = section
  return rest
}

// MARK: Linking questions

export type ListMatch = { list: TaskSection; project: ProjectEntry; openCount: number }
// Lists with no project whose folded name is exactly one project's, where that
// project has no list yet. One pair per list and per project; never fuzzy.
export function nameMatches(lists: TaskSection[], projects: ProjectEntry[], tasks: HQTask[] = []): ListMatch[] {
  const taken = new Set(lists.flatMap((l) => (l.project ? [normal(l.project.key)] : [])))
  const used = new Set<string>()
  const out: ListMatch[] = []
  for (const list of lists) {
    if (list.project) continue
    const name = fold(list.name)
    if (!name) continue
    const project = projects.find((p) => !used.has(p.key) && !taken.has(normal(p.key)) && fold(p.label) === name)
    if (!project) continue
    used.add(project.key)
    out.push({ list, project, openCount: tasks.filter((t) => t.section === list.id && t.status !== 'done').length })
  }
  return out
}
export type LinkPrompt = { list: TaskSection; openCount: number; others: ListMatch[] }
// "Show your HQ list here?": only when the project has no list, an unlinked list
// carries its folded name, and Not Now has not been said for it.
export function linkPrompt(
  key: string,
  paths: string[],
  lists: TaskSection[],
  projects: ProjectEntry[],
  tasks: HQTask[],
  dismissed: string[],
): LinkPrompt | undefined {
  const here = normal(key)
  if (!here || dismissed.map(normal).includes(here) || listForProject(key, paths, lists)) return
  const matches = nameMatches(lists, projects, tasks)
  const mine = matches.find((m) => normal(m.project.key) === here)
  if (!mine) return
  return { list: mine.list, openCount: mine.openCount, others: matches.filter((m) => m !== mine) }
}
export type ProjectPick = { entry: ProjectEntry; holder?: TaskSection }
// The projects a picker offers, none archived: those with no list first, then
// the ones a list already holds (choosing one of those moves its link).
export function picks(entries: ProjectEntry[], lists: TaskSection[], archived: string[], excludingList?: string): ProjectPick[] {
  const all = entries
    .filter((e) => !archived.includes(e.key))
    .map((entry) => ({ entry, holder: holderOf(entry.key, excludingList, lists) }))
  return [...all.filter((p) => !p.holder), ...all.filter((p) => p.holder)]
}

export type ProjectAdd =
  | { kind: 'use'; list: TaskSection }
  | { kind: 'ask'; list: TaskSection }
  | { kind: 'make' }
// What the block's ＋ does: the project's list, else a list of its name no
// project holds yet (asked about), else a new list.
export function addPlan(key: string, label: string, paths: string[], sections: TaskSection[]): ProjectAdd {
  const list = listForProject(key, paths, sections)
  if (list) return { kind: 'use', list }
  const name = fold(label)
  const same = name ? sections.find((s) => !s.project && fold(s.name) === name) : undefined
  return same ? { kind: 'ask', list: same } : { kind: 'make' }
}

// MARK: Look

// The list colour nearest each project colour (the project palette's order).
const colourOfProject = ['red', 'orange', 'yellow', 'green', 'green', 'teal', 'teal', 'blue', 'blue', 'purple', 'pink', 'pink']
export type ProjectLookValue = { symbol?: string; emoji?: string; color?: number }
// What a linked list's tile wears: the project's symbol (a folder when none) and
// its colour (undefined when the project has none: the list keeps its own).
export function listLook(look: ProjectLookValue) {
  const colour = typeof look.color === 'number' ? colourOfProject[look.color] : undefined
  return { icon: look.symbol || 'folder', color: colour }
}
// The list a first ＋ makes: the project's name (60 characters at most), its
// colour (the next unused list colour when the project has none) and symbol.
export function newListFields(label: string, look: ProjectLookValue, sections: TaskSection[]) {
  const { color } = listLook(look)
  const used = new Set(sections.map((s) => s.color))
  const next = taskColors.find((c) => c !== 'gray' && !used.has(c)) ?? taskColors[sections.length % (taskColors.length - 1)]
  return {
    name: label.trim().slice(0, 60),
    color: color && taskColors.includes(color) ? color : next,
    ...(look.symbol ? { icon: look.symbol } : {}),
  }
}

// Work on It: which Bot opens the task chat. The task's own Bot first (assigned,
// already chatting, or the Bot that captured it), then the list's Bot, then the
// project's default Bot, else nothing: the page asks.
export function workBot(
  task: Pick<HQTask, 'who' | 'bot' | 'chat' | 'sourceProfile' | 'createdBy'>,
  available: (id: string) => boolean,
  listBot?: string,
  projectBot?: string,
): { bot: string; own: boolean } | undefined {
  if (task.who !== 'me') return task.bot ? { bot: task.bot, own: true } : undefined
  if (task.chat) return { bot: task.chat.profile, own: true }
  const own = [task.sourceProfile, task.createdBy].find((id): id is string => !!id && id !== 'you' && available(id))
  if (own) return { bot: own, own: true }
  const other = [listBot, projectBot].find((id): id is string => !!id && available(id))
  return other ? { bot: other, own: false } : undefined
}
