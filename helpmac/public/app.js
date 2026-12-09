'use strict';

const REFRESH_MS = 2500;
const HISTORY = 40;

const state = {
  auto: true,
  timer: null,
  memHistory: [],
  loadHistory: [],
  last: null,
  busy: false,
};

const $ = (id) => document.getElementById(id);

function formatGB(bytes) {
  return (bytes / 1024 ** 3).toFixed(1) + ' ГБ';
}

function formatMB(mb) {
  return mb >= 1024 ? (mb / 1024).toFixed(1) + ' ГБ' : Math.round(mb) + ' МБ';
}

function formatUptime(sec) {
  const days = Math.floor(sec / 86400);
  const hours = Math.floor((sec % 86400) / 3600);
  const minutes = Math.floor((sec % 3600) / 60);
  return (days ? days + 'д ' : '') + hours + 'ч ' + minutes + 'м';
}

function setBadge(el, severity) {
  el.className = 'badge ' + severity;
  el.textContent = severity === 'high' ? 'критично' : severity === 'medium' ? 'внимание' : 'норма';
}

function setStatus(ok) {
  $('statusDot').className = 'dot ' + (ok ? 'ok' : 'err');
  $('statusText').textContent = ok ? 'система на связи' : 'нет связи';
}

/* ---------- графики ---------- */

function drawChart(canvas, values, max, color) {
  const dpr = window.devicePixelRatio || 1;
  const width = canvas.clientWidth || 300;
  const height = canvas.clientHeight || 64;

  canvas.width = Math.round(width * dpr);
  canvas.height = Math.round(height * dpr);

  const ctx = canvas.getContext('2d');
  ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
  ctx.clearRect(0, 0, width, height);

  ctx.strokeStyle = 'rgba(255,255,255,0.06)';
  ctx.lineWidth = 1;
  for (let i = 1; i <= 3; i++) {
    const y = (height / 4) * i;
    ctx.beginPath();
    ctx.moveTo(0, y);
    ctx.lineTo(width, y);
    ctx.stroke();
  }

  if (values.length < 2) return;

  const step = width / (HISTORY - 1);
  const offset = HISTORY - values.length;
  const safeMax = Math.max(1, max);
  const point = (value, index) => ({
    x: (offset + index) * step,
    y: height - 4 - (Math.min(value, safeMax) / safeMax) * (height - 10),
  });

  ctx.beginPath();
  values.forEach((value, index) => {
    const p = point(value, index);
    if (index === 0) ctx.moveTo(p.x, p.y);
    else ctx.lineTo(p.x, p.y);
  });
  ctx.strokeStyle = color;
  ctx.lineWidth = 2;
  ctx.lineJoin = 'round';
  ctx.stroke();

  const first = point(values[0], 0);
  const last = point(values[values.length - 1], values.length - 1);
  ctx.lineTo(last.x, height);
  ctx.lineTo(first.x, height);
  ctx.closePath();

  const gradient = ctx.createLinearGradient(0, 0, 0, height);
  gradient.addColorStop(0, color + '55');
  gradient.addColorStop(1, color + '00');
  ctx.fillStyle = gradient;
  ctx.fill();
}

function renderCharts() {
  drawChart($('memChart'), state.memHistory, 100, '#5aa9ff');
  const maxLoad = Math.max(
    state.last ? state.last.load.cores * 2 : 4,
    ...state.loadHistory,
    1
  );
  drawChart($('cpuChart'), state.loadHistory, maxLoad, '#3ddc97');
}

/* ---------- отрисовка снимка ---------- */

function render(snapshot) {
  state.last = snapshot;

  $('subtitle').textContent = `${snapshot.hostname} · ${snapshot.platform} · ${snapshot.arch}`;

  const mem = snapshot.memory;
  const memPct = Math.round((mem.usedBytes / mem.totalBytes) * 100);
  $('memUsed').textContent = `${formatGB(mem.usedBytes)} (${memPct}%)`;
  $('memSub').textContent = `из ${formatGB(mem.totalBytes)} · свободно ${formatGB(mem.freeBytes)}`;
  $('swapVal').textContent = formatMB(mem.swapUsedMB);
  $('wiredVal').textContent = formatGB(mem.wiredBytes);
  setBadge(
    $('memBadge'),
    memPct > 90 || mem.swapUsedMB > 1500 ? 'high' : memPct > 75 || mem.swapUsedMB > 500 ? 'medium' : 'ok'
  );

  state.memHistory.push(memPct);
  if (state.memHistory.length > HISTORY) state.memHistory.shift();

  const load = snapshot.load;
  $('loadVal').textContent = load.one.toFixed(2);
  $('loadSub').textContent = `load average · логических ядер: ${load.cores}`;
  $('l1').textContent = load.one.toFixed(2);
  $('l5').textContent = load.five.toFixed(2);
  $('l15').textContent = load.fifteen.toFixed(2);
  setBadge($('cpuBadge'), load.one > load.cores * 2 ? 'high' : load.one > load.cores ? 'medium' : 'ok');

  state.loadHistory.push(load.one);
  if (state.loadHistory.length > HISTORY) state.loadHistory.shift();
  renderCharts();

  const disk = snapshot.disk;
  $('diskFree').textContent = disk.freeGB + ' ГБ';
  $('diskSub').textContent = `свободно из ${disk.totalGB} ГБ (${disk.usedPercent}% занято)`;
  $('diskUsed').textContent = disk.usedGB + ' ГБ';
  $('diskTotal').textContent = disk.totalGB + ' ГБ';
  const diskBar = $('diskBar');
  diskBar.style.width = disk.usedPercent + '%';
  diskBar.className =
    'bar-fill ' + (disk.freeGB < 8 ? 'red' : disk.freeGB < 15 ? 'amber' : 'green');
  setBadge($('diskBadge'), disk.freeGB < 8 ? 'high' : disk.freeGB < 15 ? 'medium' : 'ok');

  const batt = snapshot.battery;
  $('battVal').textContent = batt.percent + '%';
  $('battSub').textContent =
    (batt.onAC ? 'от сети' : 'от батареи') +
    (batt.remaining ? ` · ${batt.remaining}` : '') +
    (batt.status ? ` · ${batt.status}` : '');
  const battBar = $('battBar');
  battBar.style.width = batt.percent + '%';
  battBar.className =
    'bar-fill ' + (batt.percent <= 15 ? 'red' : batt.percent <= 35 ? 'amber' : 'green');
  $('battCycles').textContent = batt.cycleCount || '—';
  $('battCondition').textContent = batt.condition || '—';
  setBadge(
    $('battBadge'),
    batt.percent <= 15 && !batt.onAC ? 'high' : batt.percent <= 30 && !batt.onAC ? 'medium' : 'ok'
  );

  renderRecommendations(snapshot.recommendations || []);
  renderProcesses(snapshot.processes || []);

  $('sysInfo').textContent = `${snapshot.platform} · ${snapshot.arch}`;
  $('uptime').textContent = formatUptime(snapshot.uptimeSec);
  $('thermal').textContent =
    snapshot.thermal.speedLimit + '%' + (snapshot.thermal.throttled ? ' (троттлинг)' : '');
}

function renderRecommendations(recs) {
  const list = $('recList');
  list.textContent = '';
  for (const rec of recs) {
    const item = document.createElement('li');
    item.className = 'rec ' + rec.severity;
    const title = document.createElement('strong');
    title.textContent = rec.title;
    const text = document.createElement('p');
    text.textContent = rec.text;
    item.append(title, text);
    list.appendChild(item);
  }
}

function renderProcesses(procs) {
  const tbody = $('procBody');
  tbody.textContent = '';

  for (const proc of procs.slice(0, 10)) {
    const tr = document.createElement('tr');

    const nameCell = document.createElement('td');
    nameCell.className = 'proc-name';
    nameCell.textContent = proc.name;
    nameCell.title = proc.command;

    const pidCell = document.createElement('td');
    pidCell.className = 'pid';
    pidCell.textContent = proc.pid;

    const cpuCell = document.createElement('td');
    cpuCell.className =
      'cpu-cell ' + (proc.cpu >= 100 ? 'very-hot' : proc.cpu >= 40 ? 'hot' : '');
    cpuCell.textContent = proc.cpu.toFixed(1) + '%';

    const memCell = document.createElement('td');
    memCell.textContent = proc.mem.toFixed(1) + '%';

    const actionCell = document.createElement('td');
    const button = document.createElement('button');
    button.className = 'btn tiny';
    button.textContent = 'Закрыть';
    button.addEventListener('click', () => terminate(proc.pid, proc.name));
    actionCell.appendChild(button);

    tr.append(nameCell, pidCell, cpuCell, memCell, actionCell);
    tbody.appendChild(tr);
  }
}

/* ---------- уведомления и действия ---------- */

let toastTimer = null;

function toast(message, kind = 'ok') {
  const el = $('toast');
  el.textContent = message;
  el.className = `toast show ${kind}`;
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => {
    el.className = 'toast';
  }, 3200);
}

async function terminate(pid, name) {
  if (!window.confirm(`Завершить «${name}» (PID ${pid})?`)) return;
  try {
    const res = await fetch(`/api/process/${pid}/terminate`, { method: 'POST' });
    const data = await res.json().catch(() => ({}));
    if (!res.ok) {
      toast(data.error || 'Не удалось завершить процесс', 'error');
      return;
    }
    toast(`«${data.name}» завершён`, 'ok');
    setTimeout(refresh, 600);
  } catch {
    toast('Сервер недоступен', 'error');
  }
}

/* ---------- автообновление ---------- */

async function fetchSnapshot() {
  const res = await fetch('/api/snapshot', { cache: 'no-store' });
  if (!res.ok) throw new Error('HTTP ' + res.status);
  return res.json();
}

async function refresh() {
  if (state.busy) return;
  state.busy = true;
  try {
    const snapshot = await fetchSnapshot();
    setStatus(true);
    render(snapshot);
  } catch {
    setStatus(false);
  } finally {
    state.busy = false;
  }
}

function schedule() {
  clearInterval(state.timer);
  if (state.auto) state.timer = setInterval(refresh, REFRESH_MS);
}

$('autoToggle').addEventListener('change', (event) => {
  state.auto = event.target.checked;
  schedule();
});

$('refreshBtn').addEventListener('click', refresh);

window.addEventListener('resize', renderCharts);

refresh();
schedule();
