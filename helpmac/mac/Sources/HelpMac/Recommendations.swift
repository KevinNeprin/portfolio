import Foundation

func buildRecommendations(_ snapshot: Snapshot) -> [Recommendation] {
    var recs: [Recommendation] = []
    let mem = snapshot.memory
    let freePct = mem.totalBytes > 0
        ? Int(Double(mem.freeBytes) / Double(mem.totalBytes) * 100)
        : 0

    if freePct < 8 || mem.swapUsedMB > 800 {
        let hog = snapshot.processes.max(by: { $0.mem < $1.mem })
        var text = "Свободно \(formatGB(mem.freeBytes)) (\(freePct)%), swap: \(Int(mem.swapUsedMB)) МБ."
        if let hog {
            text += " Больше всего памяти занимает «\(hog.name)» (\(String(format: "%.1f", hog.mem))%)."
        }
        text += " Закройте приложения, которые не используете прямо сейчас."
        recs.append(
            Recommendation(
                id: "memory",
                severity: freePct < 4 || mem.swapUsedMB > 1500 ? .high : .medium,
                title: "Память под давлением",
                text: text
            )
        )
    }

    if snapshot.disk.freeGB < 15 {
        recs.append(
            Recommendation(
                id: "disk",
                severity: snapshot.disk.freeGB < 8 ? .high : .medium,
                title: "Мало свободного места на диске",
                text: "Свободно \(String(format: "%.1f", snapshot.disk.freeGB)) ГБ. SSD работает быстрее, когда занят не более чем на 80–85%. Удалите крупные файлы или кэши."
            )
        )
    }

    if snapshot.battery.percent <= 20 && !snapshot.battery.onAC {
        recs.append(
            Recommendation(
                id: "battery",
                severity: snapshot.battery.percent <= 10 ? .high : .medium,
                title: "Низкий заряд батареи",
                text: "Заряд \(snapshot.battery.percent)%. При низком заряде процессор может ограничивать производительность — подключите питание."
            )
        )
    }

    if snapshot.battery.condition != "Normal" && snapshot.battery.condition != "неизвестно" {
        recs.append(
            Recommendation(
                id: "battery-health",
                severity: .medium,
                title: "Состояние батареи требует внимания",
                text: "Состояние: \(snapshot.battery.condition). Изношенная батарея может вызывать троттлинг — стоит проверить её в сервисе."
            )
        )
    }

    if snapshot.thermalSpeedLimit < 100 {
        recs.append(
            Recommendation(
                id: "thermal",
                severity: .high,
                title: "Троттлинг процессора",
                text: "CPU ограничен до \(snapshot.thermalSpeedLimit)% из-за нагрева или питания. Дайте маку остыть и закройте тяжёлые приложения."
            )
        )
    }

    if let hot = snapshot.processes.first(where: { $0.cpu >= 70 }) {
        recs.append(
            Recommendation(
                id: "cpu-\(hot.pid)",
                severity: hot.cpu >= 150 ? .high : .medium,
                title: "«\(hot.name)» нагружает процессор",
                text: "Процесс \(hot.name) (PID \(hot.pid)) использует около \(String(format: "%.0f", hot.cpu))% CPU. Если он не нужен — закройте его в таблице процессов."
            )
        )
    }

    if snapshot.load.one > Double(snapshot.load.cores) * 2 {
        recs.append(
            Recommendation(
                id: "load",
                severity: .medium,
                title: "Высокая средняя нагрузка",
                text: "Load average \(String(format: "%.1f", snapshot.load.one)) при \(snapshot.load.cores) логических ядрах: задач больше, чем ядра успевают обрабатывать."
            )
        )
    }

    if recs.isEmpty {
        recs.append(
            Recommendation(
                id: "ok",
                severity: .ok,
                title: "Всё под контролем",
                text: "Критических проблем не обнаружено. helpMac продолжает следить за системой в автоматическом режиме."
            )
        )
    }

    return recs
}
