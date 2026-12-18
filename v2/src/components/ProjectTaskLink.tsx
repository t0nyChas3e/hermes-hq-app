import { useEffect, useMemo, useState, type ReactNode } from 'react'
import { Folder, List } from 'lucide-react'
import { errorText, record, string } from '../shared/identity'
import { canOpenWork } from '../shared/availability'
import { projectKey } from '../shared/projectChats'
import {
  fold, listForProject, listLook, newListFields, picks, projectOfList, type ListMatch,
  type ProjectEntry, type ProjectLookValue,
} from '../shared/projectTasks'
import { stringList } from '../shared/sync'
import { taskColors, type ProjectLink, type TaskSection } from '../shared/taskActions'
import type { TaskList } from '../shared/tasks'
import { projectIcons } from '../icons/projects'
import { get, toast, useHQ } from '../store'
import { ProjectGlyph } from './ProjectGlyph'
import { Dialog, Row, Select, useResource } from './ui'
import { swatches } from '../shared/types'

// Everything that links a task list to a project, in one place: the data both
// sides need, the write, the "Task list" option, the Project field in the list
// editor, and the dialog behind "Link Other Projects…".

// MARK: The Tasks data a project page needs

// The shared list, read through the local gateway only (Tasks never runs on a
// remote one). `supported` is the add-on's `project_links` capability: without it
// there is no block and no link control anywhere.
export type TaskStore = ReturnType<typeof useTaskStore>
export function useTaskStore(profile: string) {
  const allowed = useHQ((s) => canOpenWork(s.host, 'tasks'))
  const writable = useHQ((s) => !s.host?.readOnly)
  const data = useResource(async () => (allowed ? window.hq.call('tasks', { profile }) : undefined), [profile, allowed], true)
  const list = data.value
  // The Tasks page, a chat or the add-on itself changed something: read it again.
  useEffect(() => {
    if (!allowed) return
    window.addEventListener('hq.tasks.changed', data.reload)
    return () => window.removeEventListener('hq.tasks.changed', data.reload)
  }, [allowed, profile])
  return {
    ...data,
    list,
    writable,
    supported: allowed && !!list && list.enabled !== false && list.projectLinks === true && Array.isArray(list.sections),
  }
}

// The projects a list can link to, from every Bot. Archived ones are left out of
// pickers by the caller (`archived`).
export function useProjectEntries(enabled = true) {
  const bots = useHQ((s) => s.bots).filter((b) => !b.members && !b.hidden)
  const gateway = useHQ((s) => s.host?.gatewayId)
  const archived = useHQ((s) => stringList(s.prefs.sessionPrefs.archivedProjects))
  const profiles = bots.map((b) => b.id)
  const data = useResource(
    async () => {
      const found = new Map<string, ProjectEntry>()
      if (!enabled) return found
      await Promise.all(
        profiles.map(async (profile) => {
          try {
            for (const item of (await window.hq.rpc(profile, 'projects.list', {})).projects) {
              if (item.archived) continue
              const key = projectKey(item, profile)
              const paths = [item.primary_path, ...(item.folders?.map((f) => f.path) ?? [])].filter((p): p is string => !!p)
              const old = found.get(key)
              found.set(key, { key, label: old?.label ?? item.name, paths: [...new Set([...(old?.paths ?? []), ...paths])] })
            }
          } catch {
            /* A Bot that cannot list its projects leaves the others usable. */
          }
        }),
      )
      return found
    },
    [gateway, profiles.join(), enabled],
    true,
  )
  const entries = useMemo(() => [...(data.value?.values() ?? [])], [data.value])
  return { entries, archived }
}

// MARK: The write

// Links `listId` to `project` (null unlinks) through the add-on's own write, so
// the 1:1 rule holds. Returns whether it was kept; the snapshot replaces the
// store's list at once.
export async function linkList(profile: string, store: TaskStore, listId: string, project: ProjectLink | null) {
  const list = store.list
  const section = list?.sections?.find((s) => s.id === listId)
  if (!list || !section) return false
  try {
    const next = await window.hq.call('taskChange', {
      profile,
      change: { kind: 'section', rev: list.rev, section: { ...section, project } },
    })
    store.reloadWith(next)
    return true
  } catch (e) {
    toast(errorText(e))
    store.reload()
    return false
  }
}

// What a project looks like: its saved icon and colour.
export function useProjectLook(key: string): ProjectLookValue {
  const look = useHQ((s) => record(record(s.prefs.sessionPrefs.projectLooks)[key]))
  return { symbol: string(look.symbol) || undefined, emoji: string(look.emoji) || undefined, color: typeof look.color === 'number' ? look.color : undefined }
}

export function lookOf(key: string): ProjectLookValue {
  const look = record(record(get().prefs.sessionPrefs.projectLooks)[key])
  return { symbol: string(look.symbol) || undefined, emoji: string(look.emoji) || undefined, color: typeof look.color === 'number' ? look.color : undefined }
}

// A new list for a project: its name, colour and symbol, linked in the same write.
export async function createProjectList(profile: string, store: TaskStore, project: ProjectEntry) {
  const list = store.list
  if (!list) throw new Error('Refresh Tasks before adding a list.')
  const fields = newListFields(project.label, lookOf(project.key), list.sections ?? [])
  const created = await window.hq.call('taskListCreate', {
    profile,
    rev: list.rev,
    ...fields,
    project: { key: project.key, label: project.label },
  })
  const next = { ...list, sections: [...(list.sections ?? []), { ...created, today: true }] }
  store.reloadWith(next)
  return { id: created.id, list: next }
}

// MARK: The tile

const tint = new Map(Object.entries(swatches).map(([name, color]) => [name.toLowerCase(), color]))

// A linked list's tile wears its project's symbol and colour; any other list keeps its own.
export function ListTile({ section, entries, size = 17 }: { section: TaskSection; entries: ProjectEntry[]; size?: number }) {
  const looks = useHQ((s) => record(s.prefs.sessionPrefs.projectLooks))
  const own = tint.get(section.color || '')
  const project = section.project ? projectOfList(section, entries) : undefined
  if (!project) {
    const icon = section.icon && projectIcons.get(section.icon)
    if (icon && icon.style !== 'Emoji')
      return <span className="project-mark project-symbol" style={{ color: own }}><ProjectGlyph name={icon.name} /></span>
    return <List size={size} style={{ color: own }} />
  }
  const look = record(looks[project.key])
  const { icon, color } = listLook({ symbol: string(look.symbol) || undefined, color: typeof look.color === 'number' ? look.color : undefined })
  const ink = tint.get(color || '') ?? own
  const glyph = projectIcons.get(icon)
  return glyph && glyph.style !== 'Emoji'
    ? <span className="project-mark project-symbol" style={{ color: ink }}><ProjectGlyph name={glyph.name} /></span>
    : <Folder size={size} style={{ color: ink }} />
}

// MARK: Move prompt

// "Studio is on Notes. Move it here?" [Move] [Cancel]
function MovePrompt({ text, move, cancel }: { text: string; move: () => void; cancel: () => void }) {
  return (
    <Dialog label="Move the project?" onClose={cancel} footer={<>
      <button className="secondary" onClick={cancel}>Cancel</button>
      <button className="primary" data-focus onClick={move}>Move</button>
    </>}>
      <p>{text}</p>
    </Dialog>
  )
}

// MARK: Project options: Task list

// "Task list": which list is this project's. Choosing a list that is on another
// project asks first (1:1). "New List" makes one named after the project.
export function TaskListOption({
  profile, store, project, entries, children,
}: { profile: string; store: TaskStore; project: ProjectEntry; entries: ProjectEntry[]; children?: ReactNode }) {
  const [move, ask] = useState<{ list: TaskSection; on: string }>()
  const [busy, wait] = useState(false)
  const sections = store.list?.sections ?? []
  if (!store.supported) return null
  if (!store.writable) return <>{children}</>
  const current = listForProject(project.key, project.paths, sections)
  const target: ProjectLink = { key: project.key, label: project.label }
  async function run(work: () => Promise<unknown>) {
    wait(true)
    try {
      await work()
    } catch (e) {
      toast(errorText(e))
      store.reload()
    } finally {
      wait(false)
    }
  }
  const apply = (list: TaskSection) => run(async () => {
    // The project's previous list lets go in the same write, so one call is enough.
    await linkList(profile, store, list.id, target)
  })
  function choose(value: string) {
    if (value === '__none') return void (current && run(() => linkList(profile, store, current.id, null)))
    if (value === '__new') return void run(() => createProjectList(profile, store, project))
    const list = sections.find((s) => s.id === value)
    if (!list || list.id === current?.id) return
    const other = list.project && fold(list.project.key) !== fold(project.key) ? list.project : undefined
    if (other) ask({ list, on: projectOfList(list, entries)?.label || other.label })
    else void apply(list)
  }
  return (
    <>
      <Row
        detail="The list’s open tasks show on this project’s page, above its chats."
        right={
          <Select
            label="Task list"
            disabled={busy}
            value={current?.id ?? '__none'}
            change={choose}
            options={[
              ['__none', 'None'],
              ...sections.map((s): [string, string] => [s.id, s.name]),
              ['__new', 'New List'],
            ]}
          />
        }
      >
        Task list
      </Row>
      {children}
      {move && (
        <MovePrompt
          text={move.list.name + ' is on ' + move.on + '. Move it here?'}
          cancel={() => ask(undefined)}
          move={() => {
            const { list } = move
            ask(undefined)
            void apply(list)
          }}
        />
      )}
    </>
  )
}

// MARK: List editor: Project

// The Project field of the list editor. `value` is the list being edited; the
// choice is part of the draft and saved with the list.
export function ListProjectField({
  list, value, change, entries, archived,
}: {
  list: TaskList
  value: TaskSection
  change: (project: ProjectLink | null) => void
  entries: ProjectEntry[]
  archived: string[]
}) {
  const [move, ask] = useState<{ entry: ProjectEntry; on: string }>()
  const sections = list.sections ?? []
  if (!list.projectLinks) return null
  const resolved = value.project ? projectOfList(value, entries) : undefined
  const lost = !!value.project && !resolved
  const options = picks(entries, sections, archived, value.id)
  const known = options.some((p) => p.entry.key === resolved?.key)
  function choose(key: string) {
    if (!key) return change(null)
    if (key === '__lost') return
    const pick = options.find((p) => p.entry.key === key)
    if (!pick) return
    if (pick.holder) ask({ entry: pick.entry, on: pick.holder.name })
    else change({ key: pick.entry.key, label: pick.entry.label })
  }
  return (
    <>
      <label>
        Project
        <select className="field" value={lost ? '__lost' : resolved?.key ?? ''} onChange={(e) => choose(e.target.value)}>
          <option value="">None</option>
          {lost && <option value="__lost">{value.project!.label} · Folder not found</option>}
          {resolved && !known && <option value={resolved.key}>{resolved.label}</option>}
          {options.map((p) => (
            <option key={p.entry.key} value={p.entry.key}>{p.entry.label}</option>
          ))}
        </select>
        <small>
          {resolved
            ? 'Its open tasks show on the project’s page, and its tile in Tasks wears the project’s icon and colour.'
            : 'A list on a project shows its open tasks on the project’s page.'}
        </small>
      </label>
      {move && (
        <MovePrompt
          text={move.entry.label + ' is on ' + move.on + '. Move it here?'}
          cancel={() => ask(undefined)}
          move={() => {
            change({ key: move.entry.key, label: move.entry.label })
            ask(undefined)
          }}
        />
      )}
    </>
  )
}

// MARK: New List: Project and colour

export type NewListChoice = { project?: ProjectEntry; color: string }
// The extra fields of the New List form: a Project picker (projects without a
// list first, archived ones never) and a colour. Choosing a project fills the
// name and colour from it, unless they were already typed or chosen.
export function NewListFields({
  list, entries, archived, name, setName, value, change,
}: {
  list: TaskList
  entries: ProjectEntry[]
  archived: string[]
  name: string
  setName: (name: string) => void
  value: NewListChoice
  change: (choice: NewListChoice) => void
}) {
  const [move, ask] = useState<{ entry: ProjectEntry; on: string }>()
  const sections = list.sections ?? []
  const options = picks(entries, sections, archived)
  function choose(entry: ProjectEntry) {
    const look = listLook(lookOf(entry.key))
    if (!name.trim() || (value.project && name === value.project.label)) setName(entry.label.slice(0, 60))
    change({ project: entry, color: look.color ?? value.color })
  }
  return (
    <fieldset className="task-fields">
      {list.projectLinks && (
        <label>
          Project
          <select
            className="field"
            value={value.project?.key ?? ''}
            onChange={(e) => {
              const pick = options.find((p) => p.entry.key === e.target.value)
              if (!pick) return change({ ...value, project: undefined })
              if (pick.holder) ask({ entry: pick.entry, on: pick.holder.name })
              else choose(pick.entry)
            }}
          >
            <option value="">None</option>
            {options.map((p) => (
              <option key={p.entry.key} value={p.entry.key}>{p.entry.label}</option>
            ))}
          </select>
        </label>
      )}
      <label>
        List color
        <select className="field" value={value.color} onChange={(e) => change({ ...value, color: e.target.value })}>
          <option value="">Default</option>
          {taskColors.map((c) => (
            <option key={c} value={c}>{c[0].toUpperCase() + c.slice(1)}</option>
          ))}
        </select>
      </label>
      {move && (
        <MovePrompt
          text={move.entry.label + ' is on ' + move.on + '. Move it here?'}
          cancel={() => ask(undefined)}
          move={() => {
            choose(move.entry)
            ask(undefined)
          }}
        />
      )}
    </fieldset>
  )
}

// MARK: Link Other Projects…

// "Show these lists on their projects?": each unlinked list that carries a
// project's exact name, ticked. Linking runs one write at a time so each sees the
// revision the last one made.
export function LinkOthersDialog({
  profile, store, matches, close,
}: { profile: string; store: TaskStore; matches: ListMatch[]; close: () => void }) {
  const [picked, pick] = useState(() => new Set(matches.map((m) => m.list.id)))
  const [busy, wait] = useState(false)
  async function link() {
    wait(true)
    try {
      let list = store.list!
      for (const match of matches.filter((m) => picked.has(m.list.id))) {
        const section = list.sections?.find((s) => s.id === match.list.id)
        if (!section) continue
        list = await window.hq.call('taskChange', {
          profile,
          change: { kind: 'section', rev: list.rev, section: { ...section, project: { key: match.project.key, label: match.project.label } } },
        })
        store.reloadWith(list)
      }
      close()
    } catch (e) {
      toast(errorText(e))
      store.reload()
      wait(false)
    }
  }
  return (
    <Dialog
      header
      label="Show these lists on their projects?"
      onClose={close}
      footer={<>
        <button className="secondary" disabled={busy} onClick={close}>Cancel</button>
        <button className="primary" data-focus disabled={busy || !picked.size} onClick={() => void link()}>Show on Projects</button>
      </>}
    >
      <div className="project-link-list">
        {matches.map((m) => (
          <label key={m.list.id} className="row">
            <input
              type="checkbox"
              checked={picked.has(m.list.id)}
              onChange={(e) => pick((old) => new Set(e.target.checked ? [...old, m.list.id] : [...old].filter((id) => id !== m.list.id)))}
            />
            <span className="row-body">
              <span>{m.list.name} → {m.project.label}</span>
              <small>{m.openCount === 1 ? '1 open task' : m.openCount + ' open tasks'}</small>
            </span>
          </label>
        ))}
      </div>
      <p className="muted">Each list’s open tasks show on its project’s page. You can change this in Project options or Edit list.</p>
    </Dialog>
  )
}

