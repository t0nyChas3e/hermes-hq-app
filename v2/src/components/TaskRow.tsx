import { useRef, useState, type HTMLAttributes, type MouseEvent, type ReactNode } from 'react'
import { Circle, CircleCheck, Flag, MoreHorizontal, Reply, Sparkles } from 'lucide-react'
import type { HQTask } from '../shared/tasks'
import type { Calendar } from '../shared/taskSchedule'
import type { Bot } from '../shared/types'
import { Face } from './Face'
import { anchor, Button, Menu, type Action, type MenuPoint } from './ui'
import { TaskScheduleMenu } from './TaskScheduleMenu'

export const priority = ['None', 'High', 'Medium', 'Low']
export const status = {
  open: 'Open',
  working: 'Working',
  ready: 'Ready for you',
  needs_you: 'Needs you',
  done: 'Completed',
}

// One task row. The Tasks page and a project's Tasks block draw it the same way:
// tick, title with its Bot and status line, flag, schedule, reply.
export function TaskRow({
  task: t,
  dates,
  roster,
  name,
  listName,
  dueText,
  pending,
  busy,
  justDone,
  selection,
  reply,
  reorder,
  rowProps,
  toggle,
  open,
  schedule,
  work,
  more,
}: {
  task: HQTask
  dates: Calendar
  roster: Map<string, Bot>
  name: (id: string) => string
  // The list's name, when the row should say which list it is in.
  listName?: string
  dueText: string
  pending: boolean
  busy: boolean
  justDone?: boolean
  // In selection mode the tick is a checkbox.
  selection?: { checked: boolean; change: (checked: boolean) => void }
  // Called for a waiting task; the page decides what a reply opens.
  reply?: (responder: Bot) => void
  reorder?: ReactNode
  rowProps?: HTMLAttributes<HTMLDivElement>
  toggle: () => void
  open: () => void
  schedule: (day: string) => void
  // Work on It: shown on hover and focus, and again in the menu.
  work?: () => void
  // Every action of the row, for the ⋯ button and the right-click menu.
  more?: () => Action[]
}) {
  const [menu, showMenu] = useState<MenuPoint>()
  const trigger = useRef<HTMLButtonElement | null>(null)
  const closeMenu = () => {
    showMenu(undefined)
    ;(trigger.current ?? document.querySelector<HTMLElement>('[data-task="' + t.id + '"]'))?.focus({ preventScroll: true })
  }
  const context = (e: MouseEvent<HTMLDivElement>) => {
    if (!more || selection || (e.target as HTMLElement).closest('input,textarea')) return
    e.preventDefault()
    showMenu({ x: e.clientX, y: e.clientY })
  }
  const done = t.status === 'done'
  const assigned = t.who !== 'me'
  const face = assigned ? roster.get(t.bot || 'default') : undefined
  const waiting = t.status === 'needs_you' || t.status === 'ready'
  const responder = waiting ? roster.get(t.chat?.profile || t.bot || '') : undefined
  const description = [
    assigned && (t.who === 'together' ? 'With ' : '') + name(t.bot || 'default'),
    listName,
    !!t.steps?.length && t.steps.filter((s) => s.done).length + '/' + t.steps.length + ' steps',
    t.repeat,
    ...(t.tags?.map((tag) => '#' + tag) || []),
  ]
    .filter(Boolean)
    .join(' · ')
  const due = dates.day(t.due)
  return (
    <div
      {...rowProps}
      onContextMenu={context}
      className={'task-row' + (done ? ' completed' : '') + (justDone ? ' just-done' : '')}
    >
      {selection ? (
        <input
          type="checkbox"
          aria-label={'Select ' + t.title}
          checked={selection.checked}
          onChange={(e) => selection.change(e.target.checked)}
        />
      ) : (
        <Button
          icon={done ? CircleCheck : Circle}
          size={20}
          plain
          disabled={pending}
          label={(done ? 'Reopen ' : 'Complete ') + t.title}
          onClick={toggle}
        />
      )}
      <button type="button" data-task={t.id} disabled={busy} onClick={open}>
        <span className="sr-only">Open </span>
        <span className="task-copy">
          <span className="task-name">{t.title}</span>
          {(description || (!done && (t.status_note || t.status !== 'open'))) && (
            <small className="task-update">
              {face && <Face size={15} still bot={face} />}
              {description && <span className="task-meta">{description}</span>}
              {!done && (t.status_note || t.status !== 'open') && (
                <span className={'task-status ' + t.status}>{t.status_note || status[t.status]}</span>
              )}
            </small>
          )}
        </span>
        {!done && !!t.priority && (
          <Flag className={'task-priority level-' + t.priority} size={14} aria-label={priority[t.priority] + ' priority'} />
        )}
        {due && <small className={done || selection ? 'task-due' : 'sr-only'}>{dates.label(t.due)}</small>}
      </button>
      {responder && reply && !selection && (
        <button
          className="task-reply"
          aria-label={'Reply to ' + responder.name + ' about ' + t.title}
          title={t.chat ? 'Continue task chat' : 'Open a reply draft for review'}
          disabled={pending}
          onClick={() => reply(responder)}
        >
          <Reply size={15} /> Reply
        </button>
      )}
      {work && !done && !selection && (
        <button type="button" className="task-work" aria-label={'Work on It: ' + t.title} title="Work on It" disabled={pending} onClick={work}>
          <Sparkles size={15} />
        </button>
      )}
      {!done && !selection && (
        <TaskScheduleMenu task={t} dates={dates} dueText={dueText} disabled={pending} schedule={schedule} />
      )}
      {more && !selection && (
        <button
          type="button" ref={trigger} className="task-more" aria-label={'More for ' + t.title} title="More" aria-haspopup="menu"
          aria-expanded={!!menu} disabled={pending && !menu}
          onClick={(e) => showMenu(menu ? undefined : anchor(e, false, true))}
        >
          <MoreHorizontal size={16} />
        </button>
      )}
      {menu && more && <Menu at={menu} trigger={trigger.current} items={more()} close={closeMenu} />}
      {reorder}
    </div>
  )
}
