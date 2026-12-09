'use strict';

function formatGB(bytes) {
  return (bytes / 1024 ** 3).toFixed(1) + ' ГБ';
}

function buildRecommendations(snapshot) {
  const recs = [];
  const mem = snapshot.memory;
  const freePct = Math.round((mem.freeBytes / mem.totalBytes) * 100);

  if (freePct < 8 || mem.swapUsedMB > 800) {
    const hog = [...snapshot.processes].sort((a, b) => b.mem - a.mem)[0];
    recs.push({
      id: 'memory',
      severity: freePct < 4 || mem.swapUsedMB > 1500 ? 'high' : 'medium',
      title: 'Память под давлением',
      text:
        `Свободно ${formatGB(mem.freeBytes)} (${freePct}%), swap: ${mem.swapUsedMB} МБ.` +
        (hog ? ` Больше всего памяти занимает «${hog.name}» (${hog.mem}%).` : '') +
        ' Закройте приложения, которые не используете прямо сейчас.',
    });
  }

  if (snapshot.disk.freeGB < 15) {
    recs.push({
      id: 'disk',
      severity: snapshot.disk.freeGB < 8 ? 'high' : 'medium',
      title: 'Мало свободного места на диске',
      text: `Свободно ${snapshot.disk.freeGB} ГБ. SSD работает быстрее, когда занят не более чем на 80–85%. Удалите крупные файлы или кэши.`,
    });
  }

  if (snapshot.battery.percent <= 20 && !snapshot.battery.onAC) {
    recs.push({
      id: 'battery',
      severity: snapshot.battery.percent <= 10 ? 'high' : 'medium',
      title: 'Низкий заряд батареи',
      text: `Заряд ${snapshot.battery.percent}%. При низком заряде процессор может ограничивать производительность — подключите питание.`,
    });
  }

  if (snapshot.battery.condition && snapshot.battery.condition !== 'Normal') {
    recs.push({
      id: 'battery-health',
      severity: 'medium',
      title: 'Состояние батареи требует внимания',
      text: `Состояние: ${snapshot.battery.condition}. Изношенная батарея может вызывать троттлинг — стоит проверить её в сервисе.`,
    });
  }

  if (snapshot.thermal.throttled) {
    recs.push({
      id: 'thermal',
      severity: 'high',
      title: 'Троттлинг процессора',
      text: `CPU ограничен до ${snapshot.thermal.speedLimit}% из-за нагрева или питания. Дайте маку остыть и закройте тяжёлые приложения.`,
    });
  }

  const hot = snapshot.processes.find((proc) => proc.cpu >= 70);
  if (hot) {
    recs.push({
      id: 'cpu-' + hot.pid,
      severity: hot.cpu >= 150 ? 'high' : 'medium',
      title: `«${hot.name}» нагружает процессор`,
      text: `Процесс ${hot.name} (PID ${hot.pid}) использует около ${hot.cpu.toFixed(0)}% CPU. Если он не нужен — закройте его в таблице процессов.`,
    });
  }

  if (snapshot.load.one > snapshot.load.cores * 2) {
    recs.push({
      id: 'load',
      severity: 'medium',
      title: 'Высокая средняя нагрузка',
      text: `Load average ${snapshot.load.one.toFixed(1)} при ${snapshot.load.cores} логических ядрах: задач больше, чем ядра успевают обрабатывать.`,
    });
  }

  if (recs.length === 0) {
    recs.push({
      id: 'ok',
      severity: 'ok',
      title: 'Всё под контролем',
      text: 'Критических проблем не обнаружено. helpmac продолжает следить за системой в автоматическом режиме.',
    });
  }

  return recs;
}

module.exports = { buildRecommendations };
