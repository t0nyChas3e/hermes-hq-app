"""Fictional Tasks add-on for the project-tasks journeys (HQ_SIM_PROJECT_TASKS=1).

A small in-file stand-in for the hermes-hq-push tasks routes with `project_links` on, seeded for the studio projects of
gateway.py. With HQN_TASKS_UPSTREAM=http://127.0.0.1:PORT the same routes are forwarded to the real add-on instead
(scripts/ios-native-qa.sh starts it), so what a journey "kept" is read from the plugin's own store, not from the app.

  Studio renovation  /fixture/studio  list "Studio renovation", linked, seven tasks
  Brand refresh      /fixture/brand   list "Brand refresh", NOT linked, two tasks (the link prompt)
  Summer trip        /fixture/trip    no list (New List picker)
  Print run          /fixture/print   no list (New Task makes and links one)
POST /__fixture/project-tasks {"down": true|false} makes the add-on stop answering (the failed state).
"""
import datetime
import json
import os
import urllib.error
import urllib.request

ROUTE = '/api/plugins/hermes-hq-push/tasks'
UPSTREAM = os.environ.get('HQN_TASKS_UPSTREAM', '').rstrip('/')
STATE = {'rev': 1, 'sections': [], 'tasks': {}, 'down': False, 'serial': 0}


def rows():
    today = datetime.date.today()
    day = lambda n: (today + datetime.timedelta(days=n)).isoformat()
    # title, who, bot, status, due, priority, tags
    studio = [('Choose the brass finish', 'bot', 'default', 'needs_you', None, 1, []),
              ('Order the oak samples', 'bot', 'default', 'ready', day(0), 2, ['samples']),
              ('Update the floor plan notes', 'me', None, 'open', day(0), 0, []),
              ('Compress the photo set', 'me', None, 'open', day(0), 0, []),
              ('Book the Friday site visit', 'bot', 'herald', 'working', day(2), 0, []),
              ('Write the opening day note', 'me', None, 'open', day(5), 0, ['samples']),
              ('Check the fire exit signs', 'me', None, 'open', None, 0, [])]
    brand = [('Shorten the launch headline', 'me', None, 'open', day(0), 0, []),
             ('Pick the two type samples', 'bot', 'default', 'ready', day(1), 0, [])]
    return {'sec_studio': studio, 'sec_brand': brand}


def sections(linked):
    return [{'id': 'sec_studio', 'name': 'Studio renovation', 'color': 'blue', 'icon': 'hammer', 'bot': 'default',
             'project': {'key': '/fixture/studio', 'label': 'Studio renovation'}},
            {'id': 'sec_brand', 'name': 'Brand refresh', 'color': 'teal', 'icon': 'paintbrush', 'bot': 'default'}]


def seed():
    stamp = datetime.datetime.now().astimezone().isoformat(timespec='seconds')
    STATE.update(rev=1, down=False, serial=0, sections=sections(True), tasks={})
    for section, items in rows().items():
        for i, (title, who, bot, status, due, prio, tags) in enumerate(items):
            tid = f'{section}_{i}'
            STATE['tasks'][tid] = {
                'id': tid, 'rev': 1, 'title': title, 'notes': '', 'who': who, 'bot': bot, 'status': status,
                'status_note': '', 'due': due, 'repeat': None, 'prep': False, 'steps': [], 'made': [],
                'source': {'kind': 'app'}, 'created_at': stamp, 'updated_at': stamp, 'done_at': None,
                'created_by': 'you', 'log': [], 'section': section, 'position': 1_800_000_000 + i, 'watch': '',
                'chat': {}, 'priority': prio, 'tags': tags, 'alert': None, 'starts': None}


def call(method, path, body=None, query=''):
    data = None if body is None else json.dumps(body).encode()
    req = urllib.request.Request(UPSTREAM + path + (('?' + query) if query else ''), data=data, method=method,
                                 headers={'Content-Type': 'application/json'})
    try:
        with urllib.request.urlopen(req, timeout=10) as r:
            return r.status, json.loads(r.read() or b'{}')
    except urllib.error.HTTPError as e:
        try:
            return e.code, json.loads(e.read() or b'{}')
        except Exception:
            return e.code, {'detail': 'error'}
    except OSError:
        return 503, {'detail': 'the add-on is down'}


def seed_upstream():
    _, cur = call('GET', ROUTE)
    for t in cur.get('tasks', []):
        call('DELETE', f"{ROUTE}/{t['id']}")
    call('PUT', ROUTE + '/sections', {'sections': sections(True)})
    for section, items in rows().items():
        for i, (title, who, bot, status, due, prio, tags) in enumerate(items):
            code, made = call('POST', ROUTE, {'title': title, 'who': who, 'bot': bot, 'due': due, 'section': section,
                                              'priority': prio, 'tags': tags, 'position': 1_800_000_000 + i})
            if code == 200 and status != 'open':
                call('PATCH', f"{ROUTE}/{made['id']}", {'rev': made['rev'], 'status': status})


def route(method, path, body, query=''):
    """(status, body) for a tasks request, or None when the path is not a tasks route."""
    if path != ROUTE and not path.startswith(ROUTE + '/'):
        return None
    if STATE['down']:
        return 503, {'detail': 'the add-on is down'}
    if UPSTREAM:
        return call(method, path, body if method in ('PUT', 'POST', 'PATCH') else None, query)
    rest = path[len(ROUTE):].strip('/')
    if rest == '' and method == 'GET':
        return 200, {'rev': STATE['rev'], 'tasks': list(STATE['tasks'].values()), 'sections': STATE['sections'],
                     'settings': {'enabled': True, 'capture': 'ask', 'group': 'smart', 'sort': 'smart', 'ideas': False,
                                  'prep_per_day': 6, 'quiet_start': '22:00', 'quiet_end': '08:00',
                                  'prep_every_hours': 3},
                     'fields': True, 'files': True, 'lists': True, 'pages': True, 'ideas': 0, 'offers': [],
                     'project_links': True}
    if rest == '' and method == 'POST':
        STATE['serial'] += 1
        stamp = datetime.datetime.now().astimezone().isoformat(timespec='seconds')
        tid = f"t_new_{STATE['serial']}"
        task = {'id': tid, 'rev': 1, 'title': body.get('title', ''), 'notes': body.get('notes', ''),
                'who': body.get('who', 'me'), 'bot': body.get('bot'), 'status': 'open', 'status_note': '',
                'due': body.get('due'), 'repeat': None, 'prep': False, 'steps': [], 'made': [],
                'source': {'kind': 'app'}, 'created_at': stamp, 'updated_at': stamp, 'done_at': None,
                'created_by': 'you', 'log': [], 'section': body.get('section'),
                'position': body.get('position', 1_800_000_100 + STATE['serial']), 'watch': '', 'chat': {},
                'priority': body.get('priority', 0), 'tags': body.get('tags', []), 'alert': None, 'starts': None}
        STATE['tasks'][tid] = task
        STATE['rev'] += 1
        return 200, dict(task)
    if rest == 'sections' and method == 'PUT':
        STATE['sections'] = [dict(x, id=x.get('id') or f"sec_{i}_{STATE['rev']}")
                             for i, x in enumerate(body.get('sections') or []) if x.get('name')]
        STATE['rev'] += 1
        return 200, {'rev': STATE['rev'], 'sections': STATE['sections']}
    task = STATE['tasks'].get(rest)
    if task and method == 'PATCH':
        for key in ('status', 'due', 'who', 'bot', 'title', 'section', 'priority', 'tags', 'notes'):
            if key in body:
                task[key] = body[key]
        task['rev'] += 1
        STATE['rev'] += 1
        if body.get('status') == 'done':
            task['done_at'] = task['updated_at']
        return 200, dict(task)
    if task and method == 'DELETE':
        STATE['tasks'].pop(rest)
        STATE['rev'] += 1
        return 200, {'ok': True}
    return 404, {'detail': 'Not Found'}


def snapshot():
    """What the add-on holds now: lists with their project, tasks with their list (for the script's final check)."""
    if UPSTREAM:
        code, data = call('GET', ROUTE)
    else:
        code, data = route('GET', ROUTE, None)
    return {'code': code, 'sections': [(s['name'], (s.get('project') or {}).get('key')) for s in data.get('sections', [])],
            'tasks': [(t['title'], t['status'], t.get('section')) for t in data.get('tasks', [])]}


seed_upstream() if UPSTREAM else seed()
