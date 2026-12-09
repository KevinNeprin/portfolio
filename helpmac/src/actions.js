'use strict';

const { execFile } = require('child_process');
const { promisify } = require('util');

const execFileAsync = promisify(execFile);

// Процессы, которые нельзя завершать: система и сам помощник.
const PROTECTED_NAMES = new Set([
  'kernel_task',
  'launchd',
  'WindowServer',
  'loginwindow',
  'opendirectoryd',
  'configd',
  'notifyd',
  'powerd',
  'Dock',
  'Finder',
  'SystemUIServer',
]);

const PROTECTED_PIDS = new Set([0, 1, process.pid, process.ppid]);

function httpError(message, status) {
  const err = new Error(message);
  err.status = status;
  return err;
}

async function getCommand(pid) {
  try {
    const { stdout } = await execFileAsync('ps', ['-p', String(pid), '-o', 'comm='], {
      timeout: 3000,
    });
    return stdout.trim();
  } catch {
    return '';
  }
}

async function terminateProcess(pid) {
  if (!Number.isInteger(pid) || pid <= 1) {
    throw httpError('Некорректный PID', 400);
  }
  if (PROTECTED_PIDS.has(pid)) {
    throw httpError('Этот процесс защищён: завершать его нельзя', 403);
  }

  const command = await getCommand(pid);
  if (!command) {
    throw httpError('Процесс не найден — возможно, он уже завершён', 404);
  }

  const name = command.split('/').pop();
  if (PROTECTED_NAMES.has(name)) {
    throw httpError(`«${name}» — системный процесс, его завершение заблокировано`, 403);
  }
  if (/opencode/i.test(command)) {
    throw httpError('«' + name + '» относится к OpenCode, в котором работает помощник', 403);
  }

  try {
    process.kill(pid, 'SIGTERM');
  } catch (err) {
    if (err.code === 'EPERM') {
      throw httpError('Нет прав на завершение этого процесса', 403);
    }
    throw httpError('Не удалось завершить процесс: ' + err.message, 500);
  }

  return { pid, name, signal: 'SIGTERM' };
}

module.exports = { terminateProcess };
