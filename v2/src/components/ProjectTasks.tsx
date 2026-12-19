import { useEffect, useMemo, useState } from 'react'
import { createPortal } from 'react-dom'
import { ChevronDown, ChevronRight, CircleCheck, CalendarClock, ListFilter, Plus, Sparkles, SquareArrowOutUpRight } from 'lucide-react'
import { errorText, record } from '../shared/identity'
import {
  allTasksWords, blockRows, emptyWords, filtered, headingWords, linkPrompt, listForProject, needsYou, openTags, openTasks,
  parseView, showChoices, sortChoices, standardView, viewHidden, viewStandard, viewString, whoChoices, addPlan, workBot,
  type ProjectEntry, type ProjectTaskView,
} from '../shared/projectTasks'
import { offsetDate, taskCalendar } from '../shared/taskSchedule'
import { projectFolder } from '../shared/taskActions'
import { taskRequest, type HQTask } from '../shared/tasks'
import { get, guardWorkspace, navigate, selectBot, set, setDraft, startDraft, toast, useHQ } from '../store'
import { createProjectList, LinkOthersDialog, linkList, type TaskStore } from './ProjectTaskLink'
import { saveView } from './SessionView'
import { TaskRow } from './TaskRow'
import { anchor, Menu, Button, Row, Section, Spinner, type Action, type MenuPoint } from './ui'
import './tasks.css'

// This device only: which projects are folded, said Not Now to the link prompt,
// or have shown a list before (so a failed load can say so). Never synced.
function useDeviceList(name: string) {
  const gateway = useHQ((s) => s.host?.gatewayId) || ''
  const storage = 'hq.projectTasks.' + name + '.' + gateway
  const read = () => {
    try {
      const value = JSON.parse(localStorage.getItem(storage) || '[]')
      return Array.isArray(value) ? value.filter((v): v is string => typeof v === 'string') : []
    } catch {
      return []
    }
  }
  const [value, setValue] = useState(read)
  useEffect(() => setValue(read()), [storage])
  const write = (next: string[]) => {
    try {
      localStorage.setItem(storage, JSON.stringify(next.slice(-500)))
    } catch {
      /* Private mode: it lasts until the window closes. */
    }
    setValue(next)
  }
  return [value, write] as const
}

// A project's own view (Show, Sort, Who, Tag), kept like the other project prefs
// and synced under the same key and format as on iPhone and iPad.
export function useProjectView(key: string) {
  const raw = useHQ((s) => record(s.prefs.sessionPrefs.projectTaskViews)[key])
  const view = useMemo(() => parseView(raw), [raw])
  const save = (next: ProjectTaskView) =>
    saveView({ projectTaskViews: { ...record(get().prefs.sessionPrefs.projectTaskViews), [key]: viewString(next) } })
  return [view, save] as const
}

// A load that failed is told apart from "no list" only for a project that has shown one here before.
export function useWasLinked(key: string) {
  return useDeviceList('linked')[0].includes(key)
}

// "Show Tasks": the way back from Hidden, in the project's options.
export function ShowTasksRow({ project }: { project: ProjectEntry }) {
  const [view, save] = useProjectView(project.key)
  if (!viewHidden(view)) return null
  return (
    <Row action={() => save({ ...view, show: standardView.show })} detail="The Tasks block is hidden on this project’s page.">
      Show Tasks
    </Row>
  )
}

export function ProjectTasks({
  profile, store, project, entries,
}: { profile: string; store: TaskStore; project: ProjectEntry; entries: ProjectEntry[] }) {
  const [view, saveProjectView] = useProjectView(project.key)
  const [folded, setFolded] = useDeviceList('folded')
  const [notNow, setNotNow] = useDeviceList('notNow')
  const [linked, setLinked] = useDeviceList('linked')
  const language = useHQ((s) => s.prefs.language)
  const zone = useHQ((s) => s.prefs.timezone)
  const bots = useHQ((s) => s.bots)
  const roster = useMemo(() => new Map(bots.filter((b) => !b.members).map((b) => [b.id, b])), [bots])
  const name = (id: string) => roster.get(id)?.name || id
  const dates = useMemo(() => taskCalendar(language, zone), [language, zone, store.list])
  const [menu, showMenu] = useState<MenuPoint>()
  const [adding, setAdding] = useState(false)
  const [title, setTitle] = useState('')
  const [asking, ask] = useState<{ title: string; list: string; name: string }>()
  const [busy, wait] = useState(false)
  const [error, fail] = useState('')
  const [others, showOthers] = useState(false)
  const [pick, setPick] = useState<{ task: HQTask; at: MenuPoint }>()
  const mac = useHQ((s) => s.host?.platform === 'darwin' && !s.host.readOnly && s.host.gatewayName === undefined)
  const projectBot = useHQ((s) => String(record(s.prefs.sessionPrefs.projectBots)[project.key] ?? ''))
  const [completed, setCompleted] = useState<HQTask>()
  // What this page just made stays until the view or the project changes.
  const [kept, keep] = useState<{ key: string; view: string; ids: string[] }>()
  const viewText = viewString(view)
  const keeping = kept && kept.key === project.key && kept.view === viewText ? kept.ids : []

  const list = store.list
  const sections = list?.sections ?? []
  const section = listForProject(project.key, project.paths, sections)
  const open = list && section ? openTasks(section.id, list.tasks) : []
  const pinnedOpen = open.some(needsYou)
  const isFolded = folded.includes(project.key) && !pinnedOpen

  useEffect(() => {
    if (section && !linked.includes(project.key)) setLinked([...linked, project.key])
  }, [section?.id, project.key])
  useEffect(() => {
    setAdding(false)
    setTitle('')
    ask(undefined)
    fail('')
  }, [project.key])
  // Back from All Tasks lands on the link that was used, where it was.
  const returned = useHQ((s) => s.projectTasks?.focus === project.key)
  useEffect(() => {
    if (!returned || !section) return
    const foot = document.querySelector<HTMLElement>('.project-tasks .project-tasks-foot button')
    foot?.focus({ preventScroll: true })
    foot?.scrollIntoView({ block: 'nearest' })
    set({ projectTasks: undefined })
  }, [returned, section?.id])
  useEffect(() => {
    if (!completed) return
    const timer = window.setTimeout(() => setCompleted(undefined), 6000)
    return () => window.clearTimeout(timer)
  }, [completed])

  if (!store.supported && !(store.error && !list && linked.includes(project.key))) return null
  if (viewHidden(view)) return null
  if (!list && !store.error) return null

  // The list never came and this project had one before: say so, never show it as empty.
  if (!list)
    return (
      <Section className="project-tasks" title="Tasks">
        <Row action={store.reload} detail="Try Again" right={<span aria-hidden />}>Tasks didn’t load</Row>
      </Section>
    )

  const canWrite = store.writable
  const rows = blockRows(open, view, dates, { keeping })
  const prompt = !section ? linkPrompt(project.key, project.paths, sections, entries, list.tasks, notNow) : undefined
  const tags = openTags(open)
  const change = (next: Partial<ProjectTaskView>) => saveProjectView({ ...view, ...next })

  const filterMenu: Action[] = [
    {
      label: 'Show',
      detail: showChoices.find(([id]) => id === view.show)![1],
      sub: showChoices.map(([id, label]) => ({
        label, choice: 'radio', checked: view.show === id,
        hint: id === 'hidden' ? undefined : String(filtered(open, { ...view, show: id }, dates).length),
        action: () => change({ show: id }),
      })),
    },
    {
      label: 'Sort',
      detail: sortChoices.find(([id]) => id === view.sort)![1],
      sub: sortChoices.map(([id, label]) => ({ label, choice: 'radio', checked: view.sort === id, action: () => change({ sort: id }) })),
    },
    {
      label: 'Who',
      detail: whoChoices.find(([id]) => id === view.who)?.[1] ?? 'Everyone',
      sub: [
        { label: 'Everyone', choice: 'radio', checked: !view.who, action: () => saveProjectView({ ...view, who: undefined }) },
        ...whoChoices.map(([id, label]): Action => ({ label, choice: 'radio', checked: view.who === id, action: () => change({ who: id }) })),
      ],
    },
    {
      label: 'Tag',
      detail: view.tag ? '#' + view.tag : 'Any tag',
      disabled: !tags.length && !view.tag,
      sub: [
        { label: 'Any tag', choice: 'radio', checked: !view.tag, action: () => saveProjectView({ ...view, tag: undefined }) },
        ...[...new Set([...tags, ...(view.tag ? [view.tag] : [])])].map((tag): Action => ({
          label: '#' + tag, choice: 'radio', checked: view.tag === tag, action: () => change({ tag }),
        })),
      ],
    },
    ...(viewStandard(view) ? [] : [{ label: 'Reset', divider: true, action: () => saveProjectView(standardView) }]),
  ]

  async function create(text: string, listId: string, base = list!) {
    const saved = await window.hq.call('taskCreate', { profile, timezone: dates.timezone, fields: { title: text, section: listId } })
    keep({ key: project.key, view: viewText, ids: [...keeping, saved.id] })
    store.reloadWith({ ...base, tasks: [...base.tasks, saved] })
  }
  async function submit(text: string, plan = addPlan(project.key, project.label, project.paths, sections)) {
    if (!text.trim() || busy) return
    wait(true)
    fail('')
    try {
      if (plan.kind === 'ask') {
        ask({ title: text, list: plan.list.id, name: plan.list.name })
        return
      }
      if (plan.kind === 'use') await create(text.trim(), plan.list.id)
      else {
        const made = await createProjectList(profile, store, project)
        await create(text.trim(), made.id, made.list)
      }
      setTitle('')
      ask(undefined)
      setAdding(false)
      toast('Task added')
    } catch (e) {
      // The typed words stay, so nothing has to be written twice.
      fail(errorText(e))
      store.reload()
    } finally {
      wait(false)
    }
  }
  async function toggle(task: HQTask, reopen = false) {
    if (busy) return
    wait(true)
    fail('')
    try {
      const saved = await window.hq.call('taskUpdate', {
        profile, timezone: dates.timezone, id: task.id, rev: task.rev, fields: { status: reopen ? 'open' : 'done' },
      })
      setCompleted(reopen ? undefined : saved)
      store.reloadWith({ ...list!, tasks: list!.tasks.map((t) => (t.id === saved.id ? saved : t)) })
    } catch (e) {
      fail(errorText(e))
      store.reload()
    } finally {
      wait(false)
    }
  }
  async function schedule(task: HQTask, day: string) {
    try {
      const due = dates.stamp(day, dates.time(task.due))
      const next = await window.hq.call('taskChange', {
        profile, timezone: dates.timezone,
        change: { kind: 'batch', items: [{ id: task.id, rev: task.rev, fields: { due } }] },
      })
      store.reloadWith(next)
      toast('Scheduled for ' + dates.label(due))
    } catch (e) {
      fail(errorText(e))
      store.reload()
    }
  }
  // Work on It: a chat with the task's Bot (else the list's, else the project's) that starts in the
  // project's folder. It opens a draft for review; nothing is sent.
  async function workOnIt(task: HQTask, chosen?: string) {
    if (busy || !mac || task.status === 'done') return
    const target = chosen ?? workBot(task, (id) => roster.has(id), undefined, projectBot)?.bot
    if (!target) {
      const row = document.querySelector<HTMLElement>('.project-tasks [data-task="' + task.id + '"]')
      const r = row?.getBoundingClientRect()
      setPick({ task, at: { trigger: row ?? undefined, x: r ? r.left + 24 : 24, y: r ? r.bottom : 24 } })
      return
    }
    const panel = document.querySelector('.project-tasks')
    const opening = get().key
    wait(true)
    fail('')
    try {
      const cwd = projectFolder(project.key) ? project.key : undefined
      const linked = await window.hq.call('taskChat', { profile, id: task.id, rev: task.rev, bot: target, ...(cwd ? { cwd } : {}) })
      if (!panel?.isConnected || get().key !== opening) return
      const chat = linked.chat
      if (!chat || chat.profile !== target) throw Error('Refresh Tasks and check the assigned Bot.')
      store.reload()
      const note = taskRequest(linked)
      if (window.hq.utility) {
        await window.hq.windowAction({ action: 'focusOwner', intent: { type: 'chat', profile: chat.profile, sid: chat.session_id, note } })
        return
      }
      await selectBot(chat.profile, chat.session_id)
      const { key, threads, host } = get()
      const thread = threads[key]
      if (!thread || thread.profile !== chat.profile || thread.sid !== chat.session_id || thread.loading ||
          thread.error || thread.readonly || thread.archived || host?.readOnly) return
      if (thread.draft || thread.quoted || thread.files.length || thread.links?.length || thread.submitting)
        return toast('Your draft is still here. Review it before replying.')
      setDraft(note, key)
    } catch (e) {
      if (panel?.isConnected) {
        fail(errorText(e))
        store.reload()
      }
    } finally {
      wait(false)
    }
  }
  const taskMenu = (task: HQTask): Action[] => [
    { label: 'Complete', icon: CircleCheck, disabled: busy || !canWrite, action: () => void toggle(task) },
    {
      label: 'Snooze', icon: CalendarClock, disabled: busy || !canWrite,
      sub: [
        { label: 'Tomorrow', action: () => void schedule(task, dates.tomorrow), checked: dates.day(task.due) === dates.tomorrow },
        { label: 'Next week', action: () => void schedule(task, offsetDate(dates.today, 7)), checked: dates.day(task.due) === offsetDate(dates.today, 7) },
      ],
    },
    ...(mac && canWrite ? [{ label: 'Work on It', icon: Sparkles, disabled: busy, action: () => void workOnIt(task) }] : []),
    { label: 'Open Task', icon: SquareArrowOutUpRight, action: () => navigate('tasks', profile, task.id) },
  ]
  // ↑ ↓ move between rows, Space ticks the focused one off (Undo stays on screen), Escape leaves the list.
  function rowKeys(task: HQTask) {
    return {
      onKeyDown(e: React.KeyboardEvent<HTMLDivElement>) {
        if (e.defaultPrevented || e.nativeEvent.isComposing || e.altKey || e.metaKey || e.ctrlKey) return
        const target = e.target as HTMLElement
        const main = target.closest('button[data-task]')
        if (e.key === 'ArrowDown' || e.key === 'ArrowUp') {
          if (!main) return
          const all = [...e.currentTarget.closest('.project-tasks')!.querySelectorAll<HTMLElement>('button[data-task]')]
          const next = all[all.indexOf(main as HTMLElement) + (e.key === 'ArrowDown' ? 1 : -1)]
          e.preventDefault()
          next?.focus()
        } else if (e.key === ' ' && main && canWrite && !busy) {
          e.preventDefault()
          void toggle(task)
        } else if (e.key === 'Escape' && target.closest('.task-row')) {
          e.stopPropagation()
          ;(target as HTMLElement).blur()
          e.currentTarget.closest<HTMLElement>('.project-tasks')?.querySelector<HTMLElement>('.project-tasks-fold, .project-tasks-actions button')?.focus()
        }
      },
    }
  }
  function openList() {
    if (!section) return
    guardWorkspace(() => {
      set({ projectTasks: { profile, key: project.key, label: project.label, list: section.id } })
      navigate('tasks', profile, undefined, `list:${section.id}`)
    })
  }

  // With nothing open there is nothing to filter: say so plainly.
  const words = rows.length ? undefined : open.length ? emptyWords(view) : 'No open tasks'
  const heading = headingWords(open.length)
  return (
    <Section
      className="project-tasks"
      title={
        <button
          type="button"
          className="project-tasks-fold"
          aria-expanded={!isFolded}
          disabled={pinnedOpen}
          title={isFolded ? 'Show the tasks' : 'Hide the tasks'}
          onClick={() => setFolded(isFolded ? folded.filter((k) => k !== project.key) : [...folded, project.key])}
        >
          {heading}
          {!pinnedOpen && <ChevronDown size={14} className={isFolded ? 'folded' : undefined} aria-hidden />}
        </button>
      }
      action={
        <span className="project-tasks-actions">
          <Button
            plain icon={ListFilter} size={16} label="Filter and sort tasks"
            aria-haspopup="menu" aria-expanded={!!menu} aria-pressed={!viewStandard(view)}
            onClick={(event) => showMenu(menu ? undefined : anchor(event, false, true))}
          />
          {canWrite && (
            <Button plain icon={Plus} size={16} label="New Task" aria-pressed={adding}
              onClick={() => { setAdding(!adding); fail('') }} />
          )}
          {menu && <Menu at={menu} items={filterMenu} close={() => showMenu(undefined)} />}
        </span>
      }
    >
      {adding && canWrite && (
        <form className="task-quick project-task-add" onSubmit={(e) => { e.preventDefault(); void submit(title) }}
          onKeyDown={(e) => { if (e.key === 'Escape' && !e.nativeEvent.isComposing) { e.stopPropagation(); setAdding(false); setTitle(''); ask(undefined); fail('') } }}>
          <input autoFocus className="field" aria-label="Task title" maxLength={200} placeholder={'Add to ' + project.label}
            disabled={busy} value={title} onChange={(e) => { setTitle(e.target.value); ask(undefined) }} />
          <button type="button" className="secondary" disabled={busy} onClick={() => { setAdding(false); setTitle(''); ask(undefined); fail('') }}>Cancel</button>
          <button className="primary" disabled={busy || !title.trim()}>{busy && <Spinner />}Add task</button>
        </form>
      )}
      {asking && (
        <div className="row project-task-prompt" role="group" aria-label="Use your HQ list?">
          <span className="row-body">
            <span>Use your HQ list?</span>
            <small>“{asking.name}” already exists</small>
          </span>
          <button className="primary" disabled={busy} onClick={() => void submit(asking.title, { kind: 'use', list: sections.find((s) => s.id === asking.list)! })}>Use</button>
          <button className="secondary" disabled={busy} onClick={() => void submit(asking.title, { kind: 'make' })}>New List</button>
        </div>
      )}
      {error && <p role="alert" className="feedback">{error}</p>}
      {!isFolded && (
        <>
          {rows.map((task) => (
            <TaskRow
              key={task.id}
              task={task}
              dates={dates}
              roster={roster}
              name={name}
              dueText={dates.day(task.due) === dates.today ? dates.timeLabel(task.due) : dates.label(task.due)}
              pending={busy || !canWrite}
              busy={false}
              justDone={task.id === completed?.id}
              toggle={() => void toggle(task)}
              open={() => navigate('tasks', profile, task.id)}
              reply={(responder) => {
                if (task.chat) void selectBot(task.chat.profile, task.chat.session_id)
                else
                  startDraft(
                    responder.id,
                    ['About “' + task.title + '” (task ' + task.id + ')', task.status_note, 'My reply'].filter(Boolean).join('\n\n') + '\n',
                  )
              }}
              schedule={(day) => void schedule(task, day)}
              rowProps={rowKeys(task)}
              work={mac && canWrite ? () => void workOnIt(task) : undefined}
              more={() => taskMenu(task)}
            />
          ))}
          {prompt && canWrite && (
            <div className="row project-task-prompt" role="group" aria-label="Show your HQ list here?">
              <span className="row-body">
                <span>Show your HQ list here?</span>
                <small>“{prompt.list.name}” · {prompt.openCount === 1 ? '1 open task' : prompt.openCount + ' open tasks'}</small>
              </span>
              <button className="primary" disabled={busy} onClick={() => {
                wait(true)
                void linkList(profile, store, prompt.list.id, { key: project.key, label: project.label }).finally(() => wait(false))
              }}>Link</button>
              <button className="secondary" onClick={() => setNotNow([...notNow, project.key])}>Not Now</button>
              {prompt.others.length > 0 && (
                <button className="project-task-others" onClick={() => showOthers(true)}>Link Other Projects…</button>
              )}
            </div>
          )}
          {words && !prompt && <p className="project-tasks-note" role="status">{words}</p>}
          {section && (
            <div className="project-tasks-foot">
              <Row action={openList} right={<ChevronRight className="muted" size={16} aria-hidden />}>{allTasksWords(open.length)}</Row>
            </div>
          )}
        </>
      )}
      {others && prompt && (
        <LinkOthersDialog
          profile={profile}
          store={store}
          matches={[{ list: prompt.list, project, openCount: prompt.openCount }, ...prompt.others]}
          close={() => showOthers(false)}
        />
      )}
      {pick && (
        <Menu
          at={pick.at}
          close={() => setPick(undefined)}
          items={[
            { label: 'Work on It with…', disabled: true },
            ...[...roster.values()].map((bot): Action => ({ label: bot.name, action: () => void workOnIt(pick.task, bot.id) })),
          ]}
        />
      )}
      {completed &&
        createPortal(
          <div className="toast task-undo" role="status">
            <CircleCheck size={17} /> Task completed
            <button disabled={busy} onClick={() => void toggle(completed, true)}>Undo</button>
          </div>,
          document.body,
        )}
    </Section>
  )
}
