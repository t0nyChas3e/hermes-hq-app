import type { Page } from '@playwright/test'
import { AxeBuilder } from '@axe-core/playwright'
import type { ElectronApplication } from '@playwright/test'
import { expect, jasper, test, type Fixture } from './support/fixture'
import { hasTasks } from './support/tasks'

test.use({ withAgent: true, withTasks: true })
test.skip(!hasTasks, 'Requires the local Hermes Tasks add-on')

// Fictional projects. "Design" has a task list of the same name (the fixture's);
// "Studio" has none; "Garden" has a list that is not its name.
function seed(server: Fixture) {
  server.projectLists.set('jasper', [
    { id: 'design', slug: 'design', name: 'Design', primary_path: '/work/Design/', created_at: 100 },
    { id: 'studio', slug: 'studio', name: 'Studio', primary_path: '/work/Studio/', created_at: 101 },
  ])
}

async function openProjects(page: Page, resize: (w: number, h: number) => Promise<void>) {
  await jasper(page)
  await resize(520, 500)
  await page.emulateMedia({ colorScheme: 'light', reducedMotion: 'reduce' })
  await page.getByRole('button', { name: 'More', exact: true }).click()
  await page.getByRole('group', { name: 'More destinations' }).getByRole('button', { name: 'Sessions', exact: true }).click()
  const sessions = page.getByRole('main', { name: 'Sessions' })
  await sessions.getByRole('button', { name: 'Projects', exact: true }).click()
  return sessions
}

const stored = (page: Page) =>
  page.evaluate(() => JSON.parse(localStorage.getItem('hq.settings')!).sessionPrefs?.projectTaskViews ?? {})

async function openProject(page: Page, resize: (w: number, h: number) => Promise<void>, name: string) {
  const sessions = await openProjects(page, resize)
  await sessions.getByRole('button', { name: new RegExp('^' + name) }).click()
  return sessions
}
async function linkDesign(sessions: Page | ReturnType<Page['locator']>) {
  const prompt = sessions.getByRole('group', { name: 'Show your HQ list here?' })
  await prompt.getByRole('button', { name: 'Link', exact: true }).click()
  await expect(sessions.getByRole('button', { name: 'All Tasks, 2' })).toBeVisible()
}

test('a project with a same-name list asks once, links on Link and keeps it', async ({ hq: { page, server, resize } }) => {
  seed(server)
  const sessions = await openProject(page, resize, 'Design')
  const prompt = sessions.getByRole('group', { name: 'Show your HQ list here?' })
  await expect(prompt).toContainText('“Design” · 2 open tasks')
  await page.screenshot({ path: 'test-results/project-tasks-prompt.png', scale: 'css' })
  await linkDesign(sessions)
  // The default view is Today & Needs You: nothing here is dated, so the block says so and keeps the way to the list.
  await expect(sessions.getByRole('status').filter({ hasText: 'Nothing for today' })).toBeVisible()
  await expect(sessions.getByRole('combobox', { name: 'Task list' })).toHaveValue(/./)
  await page.reload()
  await page.getByRole('button', { name: 'More', exact: true }).click()
  await page.getByRole('group', { name: 'More destinations' }).getByRole('button', { name: 'Sessions', exact: true }).click()
  const again = page.getByRole('main', { name: 'Sessions' })
  await again.getByRole('button', { name: 'Projects', exact: true }).click()
  await again.getByRole('button', { name: /^Design/ }).click()
  await expect(again.getByRole('button', { name: 'All Tasks, 2' })).toBeVisible()
  await expect(again.getByRole('group', { name: 'Show your HQ list here?' })).toHaveCount(0)
})

test('Not Now is remembered for that project only', async ({ hq: { page, server, resize } }) => {
  seed(server)
  const sessions = await openProject(page, resize, 'Design')
  await sessions.getByRole('button', { name: 'Not Now', exact: true }).click()
  await expect(sessions.getByRole('group', { name: 'Show your HQ list here?' })).toHaveCount(0)
  await expect(sessions.getByRole('status').filter({ hasText: 'No open tasks' })).toBeVisible()
  await sessions.getByRole('button', { name: 'Back to projects' }).click()
  await sessions.getByRole('button', { name: /^Design/ }).click()
  await expect(sessions.getByRole('group', { name: 'Show your HQ list here?' })).toHaveCount(0)
})

test('Show, Sort, Who and Tag are kept per project in the string the iPhone writes, and Hidden has a way back', async ({
  hq: { page, server, resize },
}) => {
  seed(server)
  const sessions = await openProject(page, resize, 'Design')
  await linkDesign(sessions)
  const filter = sessions.getByRole('button', { name: 'Filter and sort tasks' })
  const choose = async (group: string, item: string) => {
    await filter.click()
    await page.getByRole('menuitem', { name: new RegExp('^' + group) }).click()
    await page.getByRole('menuitemradio', { name: new RegExp('^' + item) }).click()
  }
  await choose('Show', 'All Open')
  await expect(sessions.getByRole('button', { name: 'Open Print the review drawings' })).toBeVisible()
  await expect(sessions.getByRole('button', { name: 'Open Pick up the samples' })).toBeVisible()
  await choose('Sort', 'Priority')
  await expect(sessions.locator('.task-row button[data-task]').first()).toContainText('Print the review drawings')
  await choose('Tag', '#studio')
  await expect(sessions.getByRole('button', { name: 'Open Pick up the samples' })).toHaveCount(0)
  await choose('Who', 'Bots')
  await expect(sessions.getByRole('status').filter({ hasText: 'No tasks match' })).toBeVisible()
  await expect(sessions.getByRole('button', { name: 'All Tasks, 2' })).toBeVisible()
  const values = Object.values(await stored(page))
  expect(values).toEqual(['show=all;sort=priority;who=bot;tag=studio'])
  await page.screenshot({ path: 'test-results/project-tasks-filtered.png', scale: 'css' })
  await filter.click()
  await page.getByRole('menuitem', { name: 'Reset' }).click()
  expect(Object.values(await stored(page))).toEqual([''])
  await choose('Show', 'Hidden')
  await expect(sessions.getByRole('button', { name: 'Filter and sort tasks' })).toHaveCount(0)
  await expect(sessions.getByRole('button', { name: 'All Tasks, 2' })).toHaveCount(0)
  await sessions.getByRole('button', { name: /^Show Tasks/ }).click()
  await expect(sessions.getByRole('button', { name: 'All Tasks, 2' })).toBeVisible()
  // Another project is not touched.
  expect(Object.keys(await stored(page))).toHaveLength(1)
})

test('＋ New Task on a project without a list makes the list, links it and keeps the new task on screen', async ({
  hq: { page, server, resize },
}) => {
  seed(server)
  const sessions = await openProject(page, resize, 'Studio')
  await sessions.getByRole('button', { name: 'New Task', exact: true }).click()
  await sessions.getByRole('textbox', { name: 'Task title' }).fill('Order the brass samples')
  await sessions.getByRole('button', { name: 'Add task', exact: true }).click()
  const row = sessions.getByRole('button', { name: 'Open Order the brass samples' })
  await expect(row).toBeVisible()
  await expect(sessions.getByRole('button', { name: 'All Tasks, 1' })).toBeVisible()
  await expect(sessions.getByRole('combobox', { name: 'Task list' })).toHaveValue(/./)
  await expect(sessions.getByRole('combobox', { name: 'Task list' }).locator('option:checked')).toHaveText('Studio')
  // It does not vanish a moment later (the refresh brings the same task back).
  await page.waitForTimeout(1500)
  await expect(row).toBeVisible()
  await page.screenshot({ path: 'test-results/project-tasks-new-task.png', scale: 'css' })
})

test('All Tasks opens the project’s list and Back returns to the project', async ({ hq: { page, server, resize } }) => {
  seed(server)
  const sessions = await openProject(page, resize, 'Design')
  await linkDesign(sessions)
  await sessions.getByRole('button', { name: 'All Tasks, 2' }).click()
  const tasks = page.getByRole('main', { name: 'Tasks', exact: true })
  await expect(tasks.getByRole('button', { name: 'Open Print the review drawings' })).toBeVisible()
  await expect(tasks.getByRole('button', { name: 'Open Pick up the samples' })).toBeVisible()
  await page.screenshot({ path: 'test-results/project-tasks-list.png', scale: 'css' })
  await tasks.getByRole('button', { name: 'Back to Design' }).click()
  const back = page.getByRole('main', { name: 'Sessions' })
  await expect(back.getByRole('button', { name: 'All Tasks, 2' })).toBeFocused()
  // Escape does the same.
  await back.getByRole('button', { name: 'All Tasks, 2' }).press('Enter')
  await expect(tasks.getByRole('button', { name: 'Back to Design' })).toBeVisible()
  await page.keyboard.press('Escape')
  await expect(page.getByRole('main', { name: 'Sessions' }).getByRole('button', { name: 'All Tasks, 2' })).toBeFocused()
})

test('Task list in Project options moves a list from one project to another after asking', async ({ hq: { page, server, resize } }) => {
  seed(server)
  const sessions = await openProject(page, resize, 'Design')
  await linkDesign(sessions)
  await sessions.getByRole('button', { name: 'Back to projects' }).click()
  await sessions.getByRole('button', { name: /^Studio/ }).click()
  const option = sessions.getByRole('combobox', { name: 'Task list' })
  await expect(option.locator('option:checked')).toHaveText('None')
  await option.selectOption({ label: 'Design' })
  const ask = page.getByRole('dialog', { name: 'Move the project?' })
  await expect(ask).toContainText('Design is on Design. Move it here?')
  await ask.getByRole('button', { name: 'Cancel' }).click()
  await expect(option.locator('option:checked')).toHaveText('None')
  await option.selectOption({ label: 'Design' })
  await ask.getByRole('button', { name: 'Move' }).click()
  await expect(sessions.getByRole('button', { name: 'All Tasks, 2' })).toBeVisible()
  await expect(option.locator('option:checked')).toHaveText('Design')
  // The first project lost it: no list, and its same-name list is offered again.
  await sessions.getByRole('button', { name: 'Back to projects' }).click()
  await sessions.getByRole('button', { name: /^Design/ }).click()
  await expect(sessions.getByRole('button', { name: /^All Tasks/ })).toHaveCount(0)
  await sessions.getByRole('combobox', { name: 'Task list' }).selectOption('__none')
  await expect(sessions.getByRole('combobox', { name: 'Task list' }).locator('option:checked')).toHaveText('None')
})

test('the list editor has a Project field and New List can pick a project, a colour and its name from it', async ({
  hq: { page, server, resize },
}) => {
  seed(server)
  await jasper(page)
  await resize(700, 800)
  await page.emulateMedia({ colorScheme: 'light', reducedMotion: 'reduce' })
  const rail = page.getByRole('navigation', { name: 'Workspace' })
  await rail.getByRole('button', { name: 'More', exact: true }).press('Enter')
  await page.getByRole('group', { name: 'More destinations' }).getByRole('button', { name: 'Tasks', exact: true }).press('Enter')
  const panel = page.getByRole('main', { name: 'Tasks', exact: true })
  const view = async (name: string) => {
    await page.getByRole('button', { name: /^Task views, / }).press('Enter')
    await page.getByRole('menuitem', { name: new RegExp('^' + name + '(?: |$)') }).click()
  }
  await view('Design')
  await panel.getByRole('button', { name: 'Task actions', exact: true }).press('Enter')
  await page.getByRole('menuitem', { name: 'Edit list', exact: true }).click()
  const project = panel.getByRole('combobox', { name: 'Project', exact: true })
  await expect(project.locator('option:checked')).toHaveText('None')
  await project.selectOption({ label: 'Design' })
  await page.screenshot({ path: 'test-results/project-tasks-list-editor.png', scale: 'css' })
  await panel.getByRole('button', { name: 'Save' }).click()
  await panel.getByRole('button', { name: 'Task actions', exact: true }).press('Enter')
  await expect(page.getByRole('menuitem', { name: 'Open Project', exact: true })).toBeVisible()
  await page.keyboard.press('Escape')
  // New List: choosing a project fills the name, and the list is made linked.
  await page.getByRole('button', { name: /^Task views, / }).press('Enter')
  await page.getByRole('menuitem', { name: 'New list', exact: true }).click()
  const picker = panel.getByRole('combobox', { name: 'Project', exact: true })
  await expect(picker.locator('option')).toHaveText(['None', 'Studio', 'Design'])
  await picker.selectOption({ label: 'Studio' })
  await expect(panel.getByRole('textbox', { name: 'List name' })).toHaveValue('Studio')
  await panel.getByRole('combobox', { name: 'List color' }).selectOption('teal')
  await page.screenshot({ path: 'test-results/project-tasks-new-list.png', scale: 'css' })
  await panel.getByRole('button', { name: 'Create list' }).click()
  await expect(page.getByRole('button', { name: 'Task views, Studio' })).toBeVisible()
  await panel.getByRole('button', { name: 'Task actions', exact: true }).press('Enter')
  await page.getByRole('menuitem', { name: 'Open Project', exact: true }).click()
  const sessions = page.getByRole('main', { name: 'Sessions' })
  await expect(sessions.getByRole('combobox', { name: 'Task list' }).locator('option:checked')).toHaveText('Studio')
  await expect(sessions.getByRole('status').filter({ hasText: 'No open tasks' })).toBeVisible()
})

async function showAll(page: Page, sessions: ReturnType<Page['locator']>) {
  await sessions.getByRole('button', { name: 'Filter and sort tasks' }).click()
  await page.getByRole('menuitem', { name: /^Show/ }).click()
  await page.getByRole('menuitemradio', { name: /^All Open/ }).click()
}

test('a row has Work on It and a menu on hover, ↑ ↓ move, Space ticks with Undo, Snooze reschedules', async ({
  hq: { page, server, resize },
}) => {
  seed(server)
  const sessions = await openProject(page, resize, 'Design')
  await linkDesign(sessions)
  await showAll(page, sessions)
  const rows = sessions.locator('.task-row')
  await expect(rows).toHaveCount(2)
  const first = sessions.getByRole('button', { name: 'Open Print the review drawings' })
  const second = sessions.getByRole('button', { name: 'Open Pick up the samples' })
  // Hidden until hover or focus, then both are there (and in the ⋯ menu).
  const work = sessions.getByRole('button', { name: 'Work on It: Print the review drawings' })
  await expect(work).toHaveCSS('opacity', '0')
  await rows.first().hover()
  await expect(work).toHaveCSS('opacity', '1')
  await page.screenshot({ path: 'test-results/project-tasks-hover.png', scale: 'css' })
  await first.focus()
  await page.keyboard.press('ArrowDown')
  await expect(second).toBeFocused()
  await page.keyboard.press('ArrowUp')
  await expect(first).toBeFocused()
  // Escape leaves the list for the block's own controls.
  await page.keyboard.press('Escape')
  await expect(first).not.toBeFocused()
  // Right-click gives the same actions as ⋯.
  await first.click({ button: 'right' })
  const menu = page.getByRole('menu')
  await expect(menu.getByRole('menuitem')).toHaveText([/Complete/, /Snooze/, /Work on It/, /Open Task/])
  await page.screenshot({ path: 'test-results/project-tasks-menu.png', scale: 'css' })
  await menu.getByRole('menuitem', { name: /^Snooze/ }).click()
  await page.getByRole('menuitem', { name: /^Tomorrow/ }).click()
  await expect(page.getByRole('status').filter({ hasText: 'Scheduled for' })).toBeVisible()
  // Space ticks the focused task off; Undo brings it back.
  await second.focus()
  await page.keyboard.press('Space')
  const toast = page.getByRole('status').filter({ hasText: 'Task completed' })
  await expect(toast).toBeVisible()
  await expect(sessions.getByRole('button', { name: 'Open Pick up the samples' })).toHaveCount(0)
  await toast.getByRole('button', { name: 'Undo' }).click()
  await expect(sessions.getByRole('button', { name: 'Open Pick up the samples' })).toBeVisible()
  // ⋯ on the row opens the same menu.
  await sessions.getByRole('button', { name: 'More for Pick up the samples' }).click()
  await expect(page.getByRole('menuitem', { name: /^Work on It/ })).toBeVisible()
})

test('Work on It asks for a Bot when nothing names one, then opens a draft in the project folder', async ({
  hq: { page, server, resize },
}) => {
  seed(server)
  const sessions = await openProject(page, resize, 'Design')
  await linkDesign(sessions)
  await showAll(page, sessions)
  await sessions.getByRole('button', { name: 'More for Print the review drawings' }).click()
  await page.getByRole('menuitem', { name: /^Work on It/ }).click()
  const ask = page.getByRole('menu')
  await expect(ask).toContainText('Work on It with…')
  await page.screenshot({ path: 'test-results/project-tasks-ask-bot.png', scale: 'css' })
  await ask.getByRole('menuitem', { name: /Jasper/ }).click()
  await expect(page.locator('#composer')).toHaveValue(/About my task “Print the review drawings”/)
  const made = server.calls.filter((c) => c.method === 'session.create')
  expect(made).toHaveLength(1)
  expect(made[0].params).toMatchObject({ cwd: '/work/Design', hidden: true })
  // A draft for review: nothing was sent.
  expect(server.calls.filter((c) => c.method === 'prompt.submit')).toHaveLength(0)
})

// Make the main process answer `tasks` badly, as a stopped gateway or an old add-on would.
async function tasksAre(app: ElectronApplication, mode: 'fine' | 'fail' | 'old') {
  await app.evaluate(({ ipcMain }, mode) => {
    const handlers = (ipcMain as unknown as { _invokeHandlers: Map<string, (...a: unknown[]) => unknown> })._invokeHandlers
    const g = globalThis as unknown as { __hqCall?: (...a: unknown[]) => unknown; __hqMode?: string }
    if (!g.__hqCall) {
      g.__hqCall = handlers.get('hq:call')!
      handlers.set('hq:call', async (event: unknown, key: unknown, payload: unknown) => {
        if (key === 'tasks' && g.__hqMode === 'fail') throw new Error('The gateway did not answer.')
        const result = await g.__hqCall!(event, key, payload)
        if (key === 'tasks' && g.__hqMode === 'old') {
          const { project_links, ...rest } = result as Record<string, unknown>
          void project_links
          return rest
        }
        return result
      })
    }
    g.__hqMode = mode
  }, mode)
}
async function reopen(page: Page, name: string) {
  await page.reload()
  await page.getByRole('button', { name: 'More', exact: true }).click()
  await page.getByRole('group', { name: 'More destinations' }).getByRole('button', { name: 'Sessions', exact: true }).click()
  const sessions = page.getByRole('main', { name: 'Sessions' })
  await sessions.getByRole('button', { name: 'Projects', exact: true }).click()
  await sessions.getByRole('button', { name: new RegExp('^' + name) }).click()
  return sessions
}

test('a list that fails to load says so with Try Again, never an empty block', async ({ hq: { page, app, server, resize } }) => {
  seed(server)
  const sessions = await openProject(page, resize, 'Design')
  await linkDesign(sessions)
  await tasksAre(app, 'fail')
  const again = await reopen(page, 'Design')
  const failed = again.locator('.project-tasks')
  await expect(failed).toContainText('Tasks didn’t load')
  await expect(failed.getByText('No open tasks')).toHaveCount(0)
  await page.screenshot({ path: 'test-results/project-tasks-failed.png', scale: 'css' })
  await tasksAre(app, 'fine')
  await failed.getByRole('button', { name: /Tasks didn’t load/ }).click()
  await expect(again.getByRole('button', { name: 'All Tasks, 2' })).toBeVisible()
})

test('an add-on without project links shows no block and no link controls', async ({ hq: { page, app, server, resize } }) => {
  seed(server)
  await openProject(page, resize, 'Design')
  await tasksAre(app, 'old')
  const sessions = await reopen(page, 'Design')
  await expect(sessions.getByRole('button', { name: 'Back to projects' })).toBeVisible()
  await expect(sessions.locator('.project-tasks')).toHaveCount(0)
  await expect(sessions.getByRole('combobox', { name: 'Task list' })).toHaveCount(0)
  await expect(sessions.getByText('Show your HQ list here?')).toHaveCount(0)
})

for (const [width, height] of [[1440, 900], [520, 500]] as const) {
  test('the Tasks block looks right at ' + width + ' × ' + height + ', light and dark, with reduced motion and no axe violations', async ({
    hq: { page, server, resize },
  }) => {
    seed(server)
    const sessions = await openProject(page, resize, 'Design')
    await linkDesign(sessions)
    await showAll(page, sessions)
    await resize(width, height)
    for (const theme of ['light', 'dark'] as const) {
      await page.emulateMedia({ colorScheme: theme, reducedMotion: 'reduce' })
      await expect(page.locator('html')).toHaveAttribute('data-theme', theme)
      await page.mouse.move(4, 4)
      const block = sessions.locator('.project-tasks')
      await expect(block).toBeVisible()
      expect(await sessions.evaluate((el) => el.scrollWidth - el.clientWidth)).toBeLessThanOrEqual(0)
      await page.screenshot({ path: 'test-results/hq2-mac-' + width + '-' + theme + '.png', scale: 'css' })
      await sessions.locator('.task-row').first().hover()
      await page.screenshot({ path: 'test-results/hq2-mac-' + width + '-' + theme + '-hover.png', scale: 'css' })
      const issues = await new AxeBuilder({ page })
        .include('.project-tasks')
        .withTags(['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa'])
        .setLegacyMode()
        .analyze()
      expect(issues.violations.filter((issue) => ['serious', 'critical'].includes(issue.impact || ''))).toEqual([])
    }
    // Every control of a row can be reached by keyboard and has a name.
    const row = sessions.locator('.task-row').first()
    for (const name of [/^Complete /, /^Open /, /^Work on It: /, /^Schedule /, /^More for /]) await expect(row.getByRole('button', { name })).toHaveCount(1)
  })
}

test('direct search to a project, Tasks and All Tasks and back keep the same Bot, gateway and draft', async ({
  hq: { page, server, resize },
}) => {
  seed(server)
  await jasper(page)
  await resize(520, 500)
  const title = (await page.locator('.chat-title').textContent())!
  const composer = page.locator('#composer')
  await composer.fill('Keep the blue samples')
  const search = page.getByRole('button', { name: 'Search', exact: true })
  await search.click()
  const dialog = page.getByRole('dialog', { name: 'Search' })
  await dialog.getByRole('combobox').fill('Sessions')
  await dialog.getByRole('combobox').press('Enter')
  const sessions = page.getByRole('main', { name: 'Sessions' })
  await sessions.getByRole('button', { name: 'Projects', exact: true }).click()
  await sessions.getByRole('button', { name: /^Design/ }).click()
  await linkDesign(sessions)
  await sessions.getByRole('button', { name: 'All Tasks, 2' }).click()
  const tasks = page.getByRole('main', { name: 'Tasks', exact: true })
  await tasks.getByRole('button', { name: 'Back to Design' }).click()
  await expect(sessions.getByRole('button', { name: 'All Tasks, 2' })).toBeFocused()
  // Back to the chat the person left: same Bot, same gateway, same unsent draft.
  await page.getByRole('button', { name: 'Chat', exact: true }).first().click()
  await expect(page.locator('.chat-title')).toHaveText(title)
  await expect(composer).toHaveValue('Keep the blue samples')
  expect(server.calls.filter((c) => c.method === 'prompt.submit')).toHaveLength(0)
  expect(server.calls.filter((c) => c.method === 'session.create')).toHaveLength(0)
})

test('the Tasks block holds up with increased contrast and forced colors', async ({ hq: { page, server, resize } }) => {
  seed(server)
  const sessions = await openProject(page, resize, 'Design')
  await linkDesign(sessions)
  for (const media of [{ contrast: 'more' }, { forcedColors: 'active' }] as const) {
    await page.emulateMedia({ ...media, colorScheme: 'light' })
    await expect(sessions.getByRole('button', { name: 'All Tasks, 2' })).toBeVisible()
    const { violations } = await new AxeBuilder({ page })
      .withTags(['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa'])
      .setLegacyMode()
      .analyze()
    expect(violations.filter((v) => v.impact === 'critical' || v.impact === 'serious')
      .map((v) => [v.id, v.nodes[0].target])).toEqual([])
  }
})
