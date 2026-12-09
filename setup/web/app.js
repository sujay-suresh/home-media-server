/**
 * Setup page logic. The page asks server.ps1 for the current state every two seconds and redraws:
 * the pipeline lights up as install.ps1 reaches each app, and the steps open one at a time.
 * install.ps1's own record (setup-state.json) decides how far setup has got, so this page and the
 * command-line route always agree. Ticks in "Get ready" are kept in the browser.
 */

const KEY = (() => {
  const fromLink = new URLSearchParams(location.hash.slice(1)).get('key');
  if (fromLink) {
    sessionStorage.setItem('key', fromLink);
    history.replaceState(null, '', location.pathname);
  }
  return sessionStorage.getItem('key');
})();

const OFFICIAL = {
  jellyfin: 'https://jellyfin.org/', seerr: 'https://github.com/seerr-team/seerr', sonarr: 'https://sonarr.tv/',
  radarr: 'https://radarr.video/', prowlarr: 'https://prowlarr.com/', qbittorrent: 'https://www.qbittorrent.org/',
  bazarr: 'https://www.bazarr.media/', flaresolverr: 'https://github.com/FlareSolverr/FlareSolverr',
  docker: 'https://www.docker.com/products/docker-desktop/',
};
const LOCAL = {
  jellyfin: 'http://localhost:8096', seerr: 'http://localhost:5055', sonarr: 'http://localhost:8989', radarr: 'http://localhost:7878',
  prowlarr: 'http://localhost:9696', qbittorrent: 'http://localhost:8080', bazarr: 'http://localhost:6767',
};

// Left to right: how one request travels to the TV. A column with two apps is a fork: series go
// one way, films the other, and both carry on to the same next step.
const FLOW = [
  { id: 'phone', name: 'You', what: 'Ask for a film or series', img: 'phone.png' },
  { id: 'seerr', name: 'Seerr', what: 'Takes your request' },
  [{ id: 'sonarr', name: 'Sonarr', what: 'Series' }, { id: 'radarr', name: 'Radarr', what: 'Films' }],
  { id: 'prowlarr', name: 'Prowlarr', what: 'Searches the sites' },
  { id: 'qbittorrent', name: 'qBittorrent', what: 'Downloads the video file to this PC' },
  { id: 'bazarr', name: 'Bazarr', what: 'Adds subtitles' },
  { id: 'jellyfin', name: 'Jellyfin', what: 'Puts it in your library' },
  { id: 'tv', name: 'Your TV', what: 'Plays it', img: 'tv.png' },
];

// Apps that support the ones above rather than handle the film or series themselves.
const HELPERS = [
  { id: 'flaresolverr', name: 'FlareSolverr', what: 'Gets Prowlarr past sites that check for a browser' },
  { id: 'docker', name: 'Docker Desktop', what: 'Runs Seerr, Bazarr and FlareSolverr' },
];

// Each install step, matched by the start of the name install.ps1 prints, and the apps it works on.
const TASKS = [
  { match: 'Installing apps', label: 'Installing the apps', apps: ['jellyfin', 'sonarr', 'radarr', 'prowlarr', 'qbittorrent'] },
  { match: 'Creating folders', label: 'Making your Movies, TV Shows and Downloads folders', apps: [] },
  { match: 'Setting up qBittorrent', label: 'Setting up downloads', apps: ['qbittorrent'] },
  { match: 'Starting Sonarr', label: 'Starting the film and series finders', apps: ['sonarr', 'radarr', 'prowlarr'] },
  { match: 'Setting up Sonarr', label: 'Connecting them to search sites and downloads', apps: ['sonarr', 'radarr', 'prowlarr'] },
  { match: 'Setting up Jellyfin', label: 'Setting up Jellyfin and your libraries', apps: ['jellyfin'] },
  { match: 'Starting Seerr', label: 'Starting the Docker apps', apps: ['docker', 'seerr', 'bazarr', 'flaresolverr'] },
  { match: 'Setting up Bazarr', label: 'Setting up subtitles', apps: ['bazarr'] },
  { match: 'Setting up Seerr', label: 'Setting up requests', apps: ['seerr'] },
];

const STEPS = ['ready', 'details', 'install', 'restart', 'watch'];

const $ = (selector) => document.querySelector(selector);
const $$ = (selector) => [...document.querySelectorAll(selector)];

let info = null;
let openStep = null;
let lastMessage = null;

/** Calls server.ps1. */
async function api(path, method = 'GET', body) {
  const response = await fetch(`/api/${path}`, {
    method,
    headers: { 'X-Setup-Key': KEY || '', 'Content-Type': 'application/json' },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  if (!response.ok) throw new Error(`Setup helper said ${response.status}`);
  return response.json();
}

/* ------------------------------------------------------------ Pipeline */

function buildFlow() {
  const list = $('#flow');
  for (const column of FLOW) {
    const li = document.createElement('li');
    const items = Array.isArray(column) ? column : [column];
    const holder = items.length > 1 ? Object.assign(document.createElement('div'), { className: 'stack' }) : li;
    items.forEach((item, n) => {
      if (n > 0) holder.append(Object.assign(document.createElement('span'), { className: 'or', textContent: 'or' }));
      const node = document.createElement(OFFICIAL[item.id] ? 'a' : 'div');
      node.className = `node waiting${item.small ? ' small' : ''}${item.img ? ' end' : ''}`;
      node.dataset.app = item.id;
      if (node.tagName === 'A') { node.target = '_blank'; node.rel = 'noopener'; }
      const tile = document.createElement('span');
      tile.className = 'tile';
      const img = Object.assign(document.createElement('img'), { src: item.img || `logos/${item.id}.png`, alt: '' });
      tile.append(img);
      const name = Object.assign(document.createElement('span'), { className: 'name', textContent: item.name });
      const what = Object.assign(document.createElement('span'), { className: 'what', textContent: item.what });
      node.append(tile, name, what);
      holder.append(node);
    });
    if (holder !== li) li.append(holder);
    list.append(li);
  }

  for (const item of HELPERS) {
    const li = document.createElement('li');
    const node = Object.assign(document.createElement('a'), { className: 'node helper waiting', target: '_blank', rel: 'noopener' });
    node.dataset.app = item.id;
    const tile = Object.assign(document.createElement('span'), { className: 'tile' });
    tile.append(Object.assign(document.createElement('img'), { src: `logos/${item.id}.png`, alt: '' }));
    const text = Object.assign(document.createElement('span'), { className: 'helper-text' });
    text.append(
      Object.assign(document.createElement('span'), { className: 'name', textContent: item.name }),
      Object.assign(document.createElement('span'), { className: 'what', textContent: item.what }),
    );
    node.append(tile, text);
    li.append(node);
    $('#helpers').append(li);
  }
}

/** Where install.ps1 has got to: the index of the step running now, and whether it failed. */
function readProgress(lines) {
  let current = -1;
  let failed = false;
  let detail = '';
  for (const { kind, text } of lines) {
    if (kind === 'STEP') {
      const i = TASKS.findIndex((t) => text.startsWith(t.match));
      if (i >= 0) { current = i; detail = ''; }
    } else if (kind === 'OK' || kind === 'NOTE') {
      detail = text;
    } else if (kind === 'FAIL') {
      failed = true;
      detail = text;
    }
  }
  return { current, failed, detail };
}

function drawFlow() {
  const running = info.installing;
  const done = info.state.stage === 'done' && !running;
  const { current, failed } = readProgress(info.progress);
  // Once a run has stopped without failing (such as at the restart), its last step is finished too.
  const finishedBefore = running || failed || info.state.stage === 'failed' ? current : current + 1;
  for (const node of $$('.node')) {
    const id = node.dataset.app;
    let state = 'waiting';
    if (done) state = 'done';
    else if (current >= 0) {
      const mine = TASKS.map((t, i) => (t.apps.includes(id) ? i : -1)).filter((i) => i >= 0);
      if (mine.length && mine.every((i) => i < finishedBefore)) state = 'done';
      else if (running && mine.includes(current)) state = 'working';
    }
    node.classList.remove('waiting', 'working', 'done');
    node.classList.add(state);
    if (node.tagName === 'A') {
      const local = done && LOCAL[id];
      node.href = local || OFFICIAL[id];
      node.title = local ? `Open ${node.querySelector('.name').textContent}` : `${node.querySelector('.name').textContent}: official site`;
    }
  }
  $('#pipeline-hint').textContent = done
    ? 'Everything is connected. Click an app to open it.'
    : 'Click any app to visit its official site. Each lights up as setup connects it.';
}

/* ------------------------------------------------------------ Steps */

/** The furthest step setup has reached. */
function reachedStep() {
  const { stage } = info.state;
  if (info.installing) return 'install';
  if (stage === 'done') return 'watch';
  if (stage === 'restart' || stage === 'docker') return 'restart';
  if (stage === 'installing' || stage === 'failed') return 'install';
  if (info.answers.ADMIN_PASSWORD && info.answers.MEDIA_DIR) return 'install';
  if (localStorage.getItem('ready') === 'yes') return 'details';
  return 'ready';
}

let shownStep = null;
let lastReached = null;

function drawSteps() {
  const reached = reachedStep();
  const at = STEPS.indexOf(reached);
  if (['restart', 'docker'].includes(info.state.stage)) localStorage.setItem('restart', 'yes');
  const busy = info.installing;
  // Open the furthest step whenever setup moves on, such as when an install run finishes.
  if (!openStep || STEPS.indexOf(openStep) > at || busy || reached !== lastReached) openStep = reached;
  lastReached = reached;

  for (const li of $$('.step')) {
    const step = li.dataset.step;
    const i = STEPS.indexOf(step);
    li.classList.toggle('done', i < at);
    li.classList.toggle('current', i === at);
    li.classList.toggle('later', i > at);
    li.classList.toggle('open', step === openStep);
    li.classList.toggle('skipped', step === 'restart' && localStorage.getItem('restart') !== 'yes' && reached !== 'restart');
    if (step === 'watch') li.querySelector('.num').textContent = $('[data-step="restart"]').classList.contains('skipped') ? '4' : '5';
    // Before installing, finished steps can be reopened to change them.
    li.querySelector('.step-head').disabled = i > at || busy || (i < at && at > STEPS.indexOf('install'));
  }

  // A finished "Get ready" shows every item ticked.
  if (at > 0) for (const box of $$('[data-prep]')) box.checked = true;

  const a = info.answers;
  $('[data-step="ready"] .summary').textContent = at > 0 ? 'Ready' : '';
  $('[data-step="details"] .summary').textContent = a.ADMIN_USER ? `${a.ADMIN_USER}, saving to ${a.MEDIA_DIR}` : '';
  $('[data-step="install"] .summary').textContent = busy ? 'Installing now' : at > 2 ? 'Installed' : '';
  $('[data-step="restart"] .summary').textContent = at > 3 ? 'Done' : '';

  // Bring a newly opened step into view, as the diagram above can push it off a small screen.
  if (shownStep !== null && shownStep !== openStep) {
    const open = $('.step.open');
    if (open) open.scrollIntoView({ block: 'start', behavior: 'smooth' });
  }
  shownStep = openStep;
}

/* ------------------------------------------------------------ 1. Get ready */

function setupPrep() {
  const ticked = JSON.parse(localStorage.getItem('prep') || '{}');
  for (const box of $$('[data-prep]')) {
    box.checked = Boolean(ticked[box.dataset.prep]);
    box.addEventListener('change', () => {
      ticked[box.dataset.prep] = box.checked;
      localStorage.setItem('prep', JSON.stringify(ticked));
    });
  }
  $('#ready-done').addEventListener('click', () => {
    for (const box of $$('[data-prep]')) { box.checked = true; ticked[box.dataset.prep] = true; }
    localStorage.setItem('prep', JSON.stringify(ticked));
    localStorage.setItem('ready', 'yes');
    openStep = 'details';
    redraw();
  });
}

/* ------------------------------------------------------------ 2. Your details */

async function showFreeSpace() {
  const folder = $('#MEDIA_DIR').value.trim();
  const note = $('#space');
  note.classList.remove('warn');
  if (!folder) { note.textContent = ''; return; }
  let gb = null;
  try { ({ gb } = await api(`free?path=${encodeURIComponent(folder)}`)); } catch { gb = null; }
  if (gb === null) { note.textContent = ''; return; }
  // The apps always go on the Windows drive (usually C:); films go wherever the folder is.
  const system = info.systemFreeGb;
  const sameDrive = /^c:/i.test(folder);
  const spare = sameDrive ? gb - 30 : gb;
  if (system !== null && system !== undefined && system < 30) {
    note.classList.add('warn');
    note.textContent = `Only ${system} GB free on drive C:. The apps need about 30 GB there. Free up space first: Settings > System > Storage.`;
  } else if (spare < 20) {
    note.classList.add('warn');
    note.textContent = `Only ${gb} GB free on that drive${sameDrive ? ', and the apps need about 30 GB of it' : ''}. That leaves room for very few films. Free up space (Settings > System > Storage) or choose a folder on an external drive.`;
  } else {
    note.textContent = `${gb} GB free on that drive: room for about ${Math.floor(spare / 3)} films.`;
  }
}

function fillDetails() {
  const a = info.answers;
  $('#MEDIA_DIR').value = a.MEDIA_DIR || info.defaultMediaDir;
  $('#ADMIN_USER').value = a.ADMIN_USER || '';
  $('#SUBTITLE_LANGUAGE').value = a.SUBTITLE_LANGUAGE || 'en';
  $('#OPENSUBTITLES_USER').value = a.OPENSUBTITLES_USER || '';
  $('#KEEP_AWAKE').checked = a.KEEP_AWAKE !== 'no';
  $('#SET_PRIVATE').checked = !/^n/i.test(a.SET_PRIVATE || 'yes');
  const keep = 'Saved. Leave blank to keep it';
  $('#ADMIN_PASSWORD').placeholder = a.ADMIN_PASSWORD ? keep : '';
  $('#ADMIN_PASSWORD2').placeholder = a.ADMIN_PASSWORD ? keep : '';
  $('#OPENSUBTITLES_PASSWORD').placeholder = a.OPENSUBTITLES_PASSWORD ? keep : '';
  showFreeSpace();
}

function showProblems(problems) {
  const box = $('#problems');
  box.replaceChildren(...problems.map((text) => Object.assign(document.createElement('p'), { textContent: text })));
  box.hidden = problems.length === 0;
}

const HELPER_STOPPED = 'The setup helper has stopped. Close this window and double-click Install.cmd to open setup again.';

async function saveDetails(event) {
  event.preventDefault();
  try { await saveDetailsNow(); } catch { showProblems([HELPER_STOPPED]); }
}

async function saveDetailsNow() {
  const value = (id) => $(`#${id}`).value.trim();
  if ($('#ADMIN_PASSWORD').value !== $('#ADMIN_PASSWORD2').value) return showProblems(['The two passwords do not match.']);
  const { problems } = await api('answers', 'POST', {
    MEDIA_DIR: value('MEDIA_DIR'),
    ADMIN_USER: value('ADMIN_USER'),
    ADMIN_PASSWORD: $('#ADMIN_PASSWORD').value,
    SUBTITLE_LANGUAGE: value('SUBTITLE_LANGUAGE'),
    OPENSUBTITLES_USER: value('OPENSUBTITLES_USER'),
    OPENSUBTITLES_PASSWORD: $('#OPENSUBTITLES_PASSWORD').value,
    KEEP_AWAKE: $('#KEEP_AWAKE').checked ? 'yes' : 'no',
    SET_PRIVATE: $('#SET_PRIVATE').checked ? 'yes' : 'no',
  });
  showProblems(problems || []);
  if (problems && problems.length) return;
  for (const id of ['ADMIN_PASSWORD', 'ADMIN_PASSWORD2', 'OPENSUBTITLES_PASSWORD']) $(`#${id}`).value = '';
  info = await api('state');
  fillDetails();
  openStep = 'install';
  redraw();
}

/* ------------------------------------------------------------ 3. Install */

function setMessage(kind, text) {
  const box = $('#install-message');
  box.className = `message ${kind}`;
  box.textContent = text || '';
  box.hidden = !text;
}

function drawInstall() {
  const { stage, message } = info.state;
  const { current, failed, detail } = readProgress(info.progress);
  const running = info.installing;

  $('#log').textContent = info.progress.map((l) => `${l.kind.padEnd(5)} ${l.text}`).join('\n');
  $('#now').hidden = !running;
  $('#install').hidden = running;
  if (running) {
    const task = TASKS[current];
    $('#now-text').textContent = task ? `${task.label}${detail ? `: ${detail}` : ''}` : 'Waiting for permission. Click Yes if Windows asks.';
    setMessage('', '');
    return;
  }
  if (lastMessage) { setMessage('', lastMessage); return; }
  const finished = ['restart', 'docker', 'done'].includes(stage);
  $('#install').hidden = finished;
  if (finished) {
    setMessage('', stage === 'done' ? 'Installed and connected.' : 'Installed. Carry on with the Restart step below.');
  } else if (stage === 'failed' || failed) {
    $('#install').textContent = 'Try again';
    setMessage('bad', `${message || detail} Anything already done is kept when you try again.`);
  } else if (stage === 'installing') {
    $('#install').textContent = 'Carry on';
    setMessage('', 'Setup was closed before it finished. Carry on from where it stopped: anything already done is kept.');
  } else {
    $('#install').textContent = 'Download and install everything';
    setMessage('', '');
  }
}

async function install() {
  lastMessage = null;
  $('#install').disabled = true;
  $('#finish').disabled = true;
  try {
    const result = await api('install', 'POST');
    if (result.cancelled) lastMessage = 'Setup needs your permission to install the apps. Click the button again, then Yes.';
    info = await api('state');
    openStep = 'install';
    redraw();
  } catch {
    lastMessage = HELPER_STOPPED;
    redraw();
  } finally {
    $('#install').disabled = false;
    $('#finish').disabled = false;
  }
}

/* ------------------------------------------------------------ 4. Restart and 5. Watch */

function drawRestartAndWatch() {
  // After the restart, tick it off so nobody restarts again.
  const restarted = Boolean(info.restarted);
  $('#restart-item').classList.toggle('ticked', restarted);
  $('#restart-todo').textContent = restarted
    ? 'Welcome back. The restart is done.'
    : 'Restart this PC: use Restart, not Shut down. This page comes back by itself after you sign in. If Windows asks whether to run Install.cmd, click Run (or More info, then Run anyway).';
  $('#restart').hidden = restarted;
  const waiting = info.state.stage === 'docker';
  const box = $('#restart-message');
  box.hidden = !waiting;
  box.textContent = waiting ? "Docker Desktop isn't running yet. Open it, wait until it says Engine running, then click Finish setup again. You don't need to restart again." : '';
  const address = /^http:\/\/[\d.]+:8096$/.test(info.state.message || '')
    ? info.state.message
    : `http://${info.lanAddress || 'this-pc'}:8096`;
  $('#tv-address').textContent = address;
  $('#request-address').textContent = address.replace(':8096', ':5055');
  $('#done-user').textContent = info.answers.ADMIN_USER || 'the username you chose';
}

async function runCheck() {
  const out = $('#check-output');
  const stopped = 'The setup helper has stopped. Double-click Install.cmd and try again.';
  let timer = null;
  const stop = (text) => {
    clearInterval(timer);
    if (text) out.textContent = text;
    $('#check').disabled = false;
  };
  out.hidden = false;
  out.textContent = 'Starting...';
  $('#check').disabled = true;
  try { await api('check', 'POST'); } catch { stop(stopped); return; }
  timer = setInterval(async () => {
    try {
      const { running, lines } = await api('check');
      out.textContent = lines.join('\n');
      out.scrollTop = out.scrollHeight;
      if (!running) stop();
    } catch { stop(stopped); }
  }, 1500);
}

/* ------------------------------------------------------------ Wiring */

/** Before installing, the steps come first so the next thing to do is on screen; after that, the live diagram does. */
function placePipeline() {
  const started = info.installing || info.state.stage !== 'new' || info.progress.length > 0;
  const pipeline = $('#pipeline');
  const anchor = started ? $('.top') : $('#steps');
  if (anchor.nextElementSibling !== pipeline) anchor.after(pipeline);
}

function redraw() {
  placePipeline();
  drawFlow();
  drawSteps();
  drawInstall();
  drawRestartAndWatch();
}

function wire() {
  for (const head of $$('.step-head')) {
    head.addEventListener('click', () => {
      openStep = head.closest('.step').dataset.step;
      redraw();
    });
  }
  $('#details').addEventListener('submit', saveDetails);
  $('#browse').addEventListener('click', async () => {
    try {
      const { folder } = await api('folder', 'POST', { current: $('#MEDIA_DIR').value });
      if (folder) { $('#MEDIA_DIR').value = folder; showFreeSpace(); }
    } catch { showProblems([HELPER_STOPPED]); }
  });
  $('#MEDIA_DIR').addEventListener('change', showFreeSpace);
  $('#install').addEventListener('click', install);
  $('#finish').addEventListener('click', install);
  $('#repair').addEventListener('click', (event) => {
    const button = event.currentTarget;
    if (!button.dataset.armed) {
      button.dataset.armed = 'yes';
      button.textContent = 'Click again to repair. Windows will ask for permission';
      setTimeout(() => {
        delete button.dataset.armed;
        button.textContent = 'Repair: run setup again';
      }, 6000);
      return;
    }
    delete button.dataset.armed;
    button.textContent = 'Repair: run setup again';
    lastMessage = null;
    info.state = { stage: 'repair', message: '' };
    openStep = 'install';
    install();
  });
  $('#check').addEventListener('click', runCheck);
  $('#open-docker').addEventListener('click', async () => {
    try {
      const { opened } = await api('docker', 'POST');
      if (!opened) $('#open-docker').textContent = 'Docker Desktop is not installed yet. Click Finish setup.';
    } catch { $('#open-docker').textContent = 'Setup has stopped. Double-click Install.cmd, then try again.'; }
  });
  $('#restart').addEventListener('click', async (event) => {
    const button = event.currentTarget;
    if (!button.dataset.armed) {
      button.dataset.armed = 'yes';
      button.textContent = 'Click again to restart now';
      setTimeout(() => {
        if (button.disabled) return;
        delete button.dataset.armed;
        button.textContent = 'Restart now';
      }, 6000);
      return;
    }
    button.disabled = true;
    try {
      const { restarting } = await api('restart', 'POST');
      button.textContent = restarting ? 'Restarting in 10 seconds' : 'Could not restart. Use Restart from the Start menu instead.';
    } catch {
      button.textContent = 'Setup has stopped. Use Restart from the Start menu instead.';
    }
  });
}

async function poll() {
  try {
    info = await api('state');
    redraw();
  } catch {
    $('#pipeline-hint').textContent = 'The setup helper has stopped. Double-click Install.cmd to open setup again.';
  }
}

(async function start() {
  buildFlow();
  setupPrep();
  wire();
  info = await api('state');
  fillDetails();
  redraw();
  setInterval(poll, 2000);
})();
