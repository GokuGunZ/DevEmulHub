const $ = (id) => document.getElementById(id);

let projects = [];
let selected = Number(localStorage.selected) || null;
let showLog = false;
let pickerProject = null;
/** Opened apps stay loaded: port -> { frame, builtAt }. */
const frames = new Map();

function el(tag, props = {}, ...children) {
  const node = Object.assign(document.createElement(tag), props);
  node.append(...children.filter((c) => c != null && c !== false));
  return node;
}

/**
 * Replaces children only when they differ, to keep focus and scroll. Keys must
 * name what a button acts on, or it would keep its previous handler.
 */
function render(parent, ...children) {
  const next = el('div', {}, ...children);
  if (parent.dataset.html === next.innerHTML) return;
  const focused = document.activeElement?.dataset?.key;
  parent.dataset.html = next.innerHTML;
  parent.replaceChildren(...next.childNodes);
  if (focused) parent.querySelector(`[data-key="${CSS.escape(focused)}"]`)?.focus();
}

function button(label, key, onclick, className = '') {
  const node = el('button', { type: 'button', textContent: label, className, onclick });
  node.dataset.key = key;
  return node;
}

function ago(iso) {
  const minutes = Math.round((Date.now() - new Date(iso)) / 60000);
  if (minutes < 1) return 'adesso';
  if (minutes < 60) return `${minutes} min fa`;
  if (minutes < 60 * 24) return `${Math.round(minutes / 60)} h fa`;
  return new Date(iso).toLocaleDateString('it-IT');
}

function toast(message) {
  $('toast').textContent = message;
  $('toast').hidden = false;
  clearTimeout(toast.timer);
  toast.timer = setTimeout(() => { $('toast').hidden = true; }, 6000);
}

async function post(action, body = {}) {
  try {
    const response = await fetch(`/api/${action}`, { method: 'POST', body: JSON.stringify(body) });
    const result = await response.json();
    if (!response.ok) throw new Error(result.error);
    await update();
    return result;
  } catch (error) {
    toast(error.message);
    return null;
  }
}

/** What to tell about a version: [text, css class]. */
function status(project, version) {
  if (version.job === 'building') return ['Build in corso…', 'warn'];
  if (version.job === 'queued') return ['In coda', 'warn'];
  if (version.job === 'failed') return ['Build fallita', 'error'];
  if (version.error) return [version.error, 'error'];
  if (!version.commit) return ['Non compilata', 'warn'];
  if (!project.branches) return null;
  const head = project.branches.find((b) => b.name === version.branch);
  if (!head) return ['Branch eliminato', 'warn'];
  if (head.commit === version.commit) return null;
  if (!version.behind) return ['Branch riscritto', 'warn'];
  return [version.behind === 1 ? '1 commit nuovo' : `${version.behind} commit nuovi`, 'warn'];
}

function find(port) {
  for (const project of projects) {
    const version = project.versions.find((v) => v.port === port);
    if (version) return { project, version };
  }
  return null;
}

function select(port) {
  selected = port;
  localStorage.selected = port;
  showLog = false;
  draw();
}

function drawSidebar() {
  render($('projects'), ...projects.map((project) => el('section', { className: 'project' },
    el('div', { className: 'project-head' },
      project.name,
      button('+ Branch', `add-${project.id}`, () => openPicker(project.id), 'quiet')),
    project.error && el('p', { className: 'note error', textContent: project.error }),
    ...project.versions.map((version) => {
      const note = status(project, version);
      const row = button('', `v-${version.port}`, () => select(version.port),
        `version${version.port === selected ? ' selected' : ''}`);
      row.title = version.branch;
      row.append(
        el('span', { className: 'name', textContent: version.branch }),
        version.commit && el('span', {
          className: 'detail',
          textContent: `${version.appVersion ?? ''} · ${version.commit.slice(0, 7)} · ${ago(version.builtAt)}`,
        }) || '',
        note && el('span', { className: `detail ${note[1]}`, textContent: note[0] }) || '');
      return row;
    }))));
}

function reload(version) {
  frames.get(version.port)?.frame.remove();
  frames.delete(version.port);
  draw();
}

function drawMain() {
  const current = find(selected);
  for (const [port, { frame }] of frames) {
    if (!find(port)) {
      frame.remove();
      frames.delete(port);
    }
  }
  if (!current) {
    render($('heading'));
    render($('actions'));
    for (const { frame } of frames.values()) frame.classList.add('away');
    $('log').hidden = true;
    $('message').hidden = false;
    $('message').textContent = projects.length
      ? 'Scegli una versione dall\'elenco o aggiungi un branch.'
      : 'Nessun progetto. Elencane uno in projects.json, nella cartella dati di DevEmulHub, poi chiudi e riapri: trovi un modello in projects.example.json.';
    return;
  }

  const { project, version } = current;
  const url = `http://localhost:${version.port}/`;
  const busy = version.job === 'building' || version.job === 'queued';
  const outdated = status(project, version) != null;

  if (version.commit && !showLog && !frames.has(version.port)) {
    const frame = el('iframe', { src: url, title: `${project.name} ${version.branch}` });
    frame.allow = 'clipboard-read; clipboard-write; fullscreen; microphone; camera; geolocation';
    $('stage').append(frame);
    frames.set(version.port, { frame, builtAt: version.builtAt });
  }
  const opened = frames.get(version.port);
  const newBuild = opened && opened.builtAt !== version.builtAt;

  render($('heading'),
    el('strong', { textContent: version.branch }),
    el('span', { className: 'detail', textContent: project.name }));

  render($('actions'),
    newBuild ? button('Carica la nuova build', `reload-${version.port}`, () => reload(version), 'primary')
      : opened && button('Ricarica', `reload-${version.port}`, () => reload(version)),
    busy ? button('Annulla build', `cancel-${version.port}`, () => post('cancel', { port: version.port }))
      : button(version.commit ? 'Aggiorna' : 'Compila', `build-${version.port}`,
        () => post('build', { project: project.id, branch: version.branch }),
        outdated ? 'primary' : ''),
    version.job && version.commit && button(showLog ? 'Mostra app' : 'Mostra log', `log-${version.port}`, () => {
      showLog = !showLog;
      draw();
    }),
    version.commit && button('Apri in finestra', `window-${version.port}`, () => {
      window.open(url, `devemulhub-${version.port}`, 'popup,width=1200,height=850');
    }),
    !busy && button('Rimuovi', `remove-${version.port}`, () => {
      if (confirm(`Rimuovere la build di "${version.branch}"?\n\nSessione e dati locali restano: li ritrovi se aggiungi di nuovo il branch.`)) {
        post('remove', { port: version.port });
      }
    }));

  const logVisible = Boolean(version.job) && (showLog || !version.commit);
  $('log').hidden = !logVisible;
  for (const [port, { frame }] of frames) {
    frame.classList.toggle('away', port !== selected || logVisible);
  }
  $('message').hidden = logVisible || Boolean(opened);
  $('message').textContent = 'Questa versione non è ancora stata compilata.';
}

function draw() {
  drawSidebar();
  drawMain();
}

async function drawLog() {
  const log = $('log');
  if (log.hidden) return;
  const port = selected;
  const text = await (await fetch(`/api/log?port=${port}`)).json();
  if (port !== selected || text === log.textContent) return;
  const atEnd = log.scrollHeight - log.scrollTop - log.clientHeight < 40;
  log.textContent = text;
  if (atEnd) log.scrollTop = log.scrollHeight;
}

function openPicker(projectId) {
  pickerProject = projectId;
  $('filter').value = '';
  drawPicker();
  $('picker').showModal();
}

function drawPicker() {
  const project = projects.find((p) => p.id === pickerProject);
  const filter = $('filter').value.trim().toLowerCase();
  const installed = new Set(project.versions.map((v) => v.branch));
  const branches = (project.branches ?? [])
    .filter((b) => !installed.has(b.name) && b.name.toLowerCase().includes(filter));
  $('picker-title').textContent = `Aggiungi un branch di ${project.name}`;
  $('branches').replaceChildren(...branches.map((branch) => {
    const row = button('', branch.name, async () => {
      $('picker').close();
      const result = await post('build', { project: project.id, branch: branch.name });
      if (result) select(result.port);
    });
    row.append(
      el('span', { textContent: branch.name }),
      el('span', { className: 'detail', textContent: `${ago(branch.date)} · ${branch.subject}` }));
    return row;
  }));
  if (!branches.length) {
    $('branches').append(el('p', {
      className: 'note',
      textContent: project.branches ? 'Nessun branch da aggiungere.' : 'Elenco dei branch non ancora disponibile.',
    }));
  }
}

async function update() {
  projects = (await (await fetch('/api/state')).json()).projects;
  draw();
  await drawLog();
}

$('filter').oninput = drawPicker;
$('filter').onkeydown = (event) => { if (event.key === 'Enter') event.preventDefault(); };
$('toggle').onclick = () => $('sidebar').classList.toggle('collapsed');
$('refresh').onclick = async () => {
  $('refresh').disabled = true;
  await post('refresh');
  $('refresh').disabled = false;
};

async function poll() {
  try {
    await update();
  } catch {
    toast('DevEmulHub non risponde: chiudi la finestra e riaprilo.');
  }
  setTimeout(poll, 1500);
}
poll();
