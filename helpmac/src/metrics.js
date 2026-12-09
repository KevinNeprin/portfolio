'use strict';

const os = require('os');
const { execFile } = require('child_process');
const { promisify } = require('util');

const execFileAsync = promisify(execFile);

async function run(cmd, args = []) {
  try {
    const { stdout } = await execFileAsync(cmd, args, {
      timeout: 6000,
      maxBuffer: 2 * 1024 * 1024,
    });
    return stdout;
  } catch {
    return '';
  }
}

function parseMemory(vmStat, swapOut) {
  const totalBytes = os.totalmem();
  const pageSize = Number((vmStat.match(/page size of (\d+) bytes/) || [])[1] || 4096);
  const page = (label) => {
    const match = vmStat.match(new RegExp('^' + label + ':\\s+(\\d+)', 'm'));
    return match ? Number(match[1]) * pageSize : 0;
  };

  const free = page('Pages free');
  const active = page('Pages active');
  const inactive = page('Pages inactive');
  const speculative = page('Pages speculative');
  const wired = page('Pages wired down');
  const purgeable = page('Pages purgeable');
  const compressed =
    page('Pages occupied by compressor') || page('Pages stored in compressor');

  const usedBytes = Math.min(
    totalBytes,
    Math.max(0, totalBytes - free - inactive - speculative)
  );

  const swapMatch = swapOut.match(/used\s*=\s*([\d.]+)([MGK])/);
  const swapValue = swapMatch ? Number(swapMatch[1]) : 0;
  const swapUnit = swapMatch ? swapMatch[2] : 'M';
  const swapUsedMB =
    swapUnit === 'G' ? swapValue * 1024 : swapUnit === 'K' ? swapValue / 1024 : swapValue;

  return {
    totalBytes,
    usedBytes,
    freeBytes: Math.max(0, totalBytes - usedBytes),
    activeBytes: active,
    inactiveBytes: inactive,
    wiredBytes: wired,
    compressedBytes: compressed,
    purgeableBytes: purgeable,
    swapUsedMB: Math.round(swapUsedMB),
    usedPercent: Math.round((usedBytes / totalBytes) * 100),
  };
}

function parseDisk(dfOut) {
  const lines = dfOut.trim().split('\n').filter(Boolean);
  const row = lines[lines.length - 1] || '';
  const parts = row.trim().split(/\s+/);
  const totalKB = Number(parts[1] || 0);
  const usedKB = Number(parts[2] || 0);
  const freeKB = Number(parts[3] || 0);

  return {
    totalGB: Number((totalKB / 1024 / 1024).toFixed(1)),
    usedGB: Number((usedKB / 1024 / 1024).toFixed(1)),
    freeGB: Number((freeKB / 1024 / 1024).toFixed(1)),
    usedPercent: totalKB ? Math.round((usedKB / totalKB) * 100) : 0,
  };
}

function parseBattery(pmsetOut) {
  const match = pmsetOut.match(/(\d+)%;\s*([^;]+);\s*([^;]*)present/);
  const onAC = pmsetOut.includes("'AC Power'");
  return {
    percent: match ? Number(match[1]) : 0,
    status: match ? match[2].trim() : 'неизвестно',
    remaining: match && match[3].trim() ? match[3].trim() : '',
    onAC,
  };
}

let batteryHealthCache = { at: 0, data: {} };

async function getBatteryHealth() {
  if (Date.now() - batteryHealthCache.at < 5 * 60 * 1000) {
    return batteryHealthCache.data;
  }
  const out = await run('system_profiler', ['SPPowerDataType']);
  const data = {
    cycleCount: Number((out.match(/Cycle Count:\s*(\d+)/) || [])[1] || 0),
    condition: (out.match(/Condition:\s*(\w+)/) || [])[1] || 'неизвестно',
    fullChargeCapacity: Number(
      (out.match(/Full Charge Capacity \(mAh\):\s*(\d+)/) || [])[1] || 0
    ),
  };
  batteryHealthCache = { at: Date.now(), data };
  return data;
}

function parseThermal(thermOut) {
  const match = thermOut.match(/CPU_Speed_Limit\s*=\s*(\d+)/);
  const speedLimit = match ? Number(match[1]) : 100;
  return { speedLimit, throttled: speedLimit < 100 };
}

async function getProcesses(limit = 12) {
  const out = await run('ps', ['-Ao', 'pid,pcpu,pmem,comm', '-r']);
  const rows = out.split('\n').slice(1);
  const list = [];

  for (const row of rows) {
    const match = row.match(/^\s*(\d+)\s+([\d.]+)\s+([\d.]+)\s+(.+)$/);
    if (!match) continue;
    const command = match[4].trim();
    list.push({
      pid: Number(match[1]),
      cpu: Number(match[2]),
      mem: Number(match[3]),
      command,
      name: command.split('/').pop(),
    });
    if (list.length >= limit) break;
  }
  return list;
}

async function collectSnapshot() {
  const [vmStat, swapOut, dfOut, battOut, thermOut, processes, batteryHealth] =
    await Promise.all([
      run('vm_stat'),
      run('sysctl', ['-n', 'vm.swapusage']),
      run('df', ['-k', '/System/Volumes/Data']),
      run('pmset', ['-g', 'batt']),
      run('pmset', ['-g', 'therm']),
      getProcesses(12),
      getBatteryHealth(),
    ]);

  const loadavg = os.loadavg();

  return {
    timestamp: Date.now(),
    hostname: os.hostname(),
    platform: `macOS ${os.release()}`,
    arch: os.arch(),
    uptimeSec: Math.round(os.uptime()),
    load: {
      one: loadavg[0],
      five: loadavg[1],
      fifteen: loadavg[2],
      cores: os.cpus().length || 1,
    },
    memory: parseMemory(vmStat, swapOut),
    disk: parseDisk(dfOut),
    battery: { ...parseBattery(battOut), ...batteryHealth },
    thermal: parseThermal(thermOut),
    processes,
  };
}

module.exports = { collectSnapshot };
