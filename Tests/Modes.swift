import Foundation

private final class Recorder {
    let lock = NSLock()
    var calls: [(Engine,String)] = []
    var active = 0
    var peak = 0
    var failAt = 0
    var agreeAt = 0
    var badAt = 0
    func run(_ job: Job, _ engine: Engine, _ folder: String, _ prompt: String, _ writing: Bool, _ progress: @escaping (String)->Void) throws -> String {
        lock.lock()
        calls.append((engine,prompt))
        let index = calls.count
        active += 1
        peak = max(active,peak)
        lock.unlock()
        defer { lock.lock(); active -= 1; lock.unlock() }
        progress("Тест")
        Thread.sleep(forTimeInterval:0.08)
        if job.isCancelled { throw CancellationError() }
        if index == failAt { throw BuroError("Тестовая ошибка") }
        let answer = "ANSWER-\(index)-\(engine.rawValue)"
        if index == badAt { return "Некорректный внутренний обмен" }
        if job.responseSchema != nil {
            let agree = index == agreeAt
            let json = try JSONSerialization.data(withJSONObject:["agreement":agree,"answer":answer,"difference":agree ? "" : "Проверить источник-\(index)"])
            return String(decoding:json,as:UTF8.self)
        }
        return answer
    }
}
@MainActor func checkModes() async throws {
    try await checkAutomaticMode()
    try await checkAutomaticWorkerRefresh()
    try await checkQuotaContinuation()
    try await checkManualAccess()
    try await checkOperationPlan()
    try await checkWriteQueue()
    try await checkProjectAnalysisQueues()
    try await checkStagedEdits()
    try await checkPlannedWriteQueue(order:[0,1,2])
    try await checkPlannedWriteQueue(order:[0,2,1],acrossProjects:true)
    try await checkPlanningDoesNotReserveFolder()
    try await checkResourcesAndDependencies()
    try await checkFolderVerification()
    try await checkFolderVerification(blocked: true)
    try await checkLegacyDependencies()
    try await checkExpansionAndFullAccess()
    try await checkAutomaticWriteQueue()
    try await checkRunClock()
    try await checkClockPauses()
    let temp = ScratchDirectory.root.appendingPathComponent("Buro-modes-"+UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:temp) }
    let store = Workspace(directory:temp,seed:false)
    var project = Project(name:"Тест",folder:temp.path)
    let areaID = project.areas[0].id
    project.areas[0].set(.template,"Своя постановка. {{detail}}\n{{command}}")
    project.areas[0].set(.handoff,"Раунд {{round}}/{{limit}} от {{author}}: {{previous}}")
    project.areas[0].team = .sequence
    var original = Card(project:project.id,area:areaID,title:"{{command}}",detail:"Данные {{command}}")
    original.engine = .claude
    store.change { $0.projects = [project]; $0.cards = [original] }
    for (mode,stop,fail,count) in [(TeamMode.parallel,false,0,2),(.sequence,false,0,2),(.sequence,false,2,2),(.single,true,0,1)] {
        let rec = Recorder(); rec.failAt = fail
        var chimes = 0
        let agents = Agents(completionSound:{
            let card = store.board.cards[0]
            precondition(card.stage == .review && card.running == false)
            precondition(card.activity.filter { $0.runID != nil }.count == count)
            chimes += 1
        },execute:rec.run)
        store.edit(original.id) { $0.activity = []; $0.team = mode; $0.rounds = 3 }
        agents.launch(store.board.cards[0],command:"TEST-COMMAND",writing:false,store:store)
        precondition(agents.busy)
        if stop { agents.stop(original.id) }
        for _ in 0..<500 where agents.busy { try await Task.sleep(nanoseconds:10_000_000) }
        precondition(!agents.busy && rec.calls.count == count)
        precondition(chimes == (stop || fail > 0 ? 0 : 1))
        let card = store.board.cards[0]
        precondition(card.running == false)
        precondition(card.activity.filter { $0.sentPrompt != nil }.count == count)
        precondition(rec.calls[0].1.contains("Данные {{command}}"))
        precondition(rec.calls.allSatisfy { $0.1.hasSuffix(OwnerReplyStyle.instructions) })
        if mode == .parallel {
            precondition(rec.peak == 2 && rec.calls[0].1 == rec.calls[1].1)
        } else {
            precondition(rec.peak == 1 && rec.calls[0].0 == .claude)
            for i in 1..<count {
                let prev = rec.calls[i-1]
                precondition(rec.calls[i].0 != prev.0 && rec.calls[i].1.contains("ANSWER-\(i)-\(prev.0.rawValue)"))
            }
        }
        if stop { precondition(card.stage == .inbox && card.activity.last?.label == "Остановлено") }
        if fail > 0 { precondition(card.stage == .review && card.activity.last?.label == "Ошибка запуска") }
    }
    for (cap,agree,bad,fail,stop,calls) in [(4,2,0,0,false,2),(4,3,0,0,false,3),(4,4,0,0,false,4),(3,0,0,0,false,6),(1,0,0,0,false,2),(3,0,2,0,false,2),(3,0,0,2,false,2),(3,0,0,0,true,1)] {
        let recorder = Recorder()
        recorder.agreeAt = agree; recorder.badAt = bad; recorder.failAt = fail
        var chimes = 0
        let agents = Agents(completionSound:{ chimes += 1 },execute:recorder.run)
        store.edit(original.id) { $0.activity = []; $0.team = .rounds; $0.rounds = cap; $0.draft = "" }
        agents.launch(store.board.cards[0],command:"Число",writing:false,store:store)
        if stop { agents.stop(original.id) }
        for _ in 0..<400 where agents.busy {
            let snapshot = store.board.cards[0]
            precondition(snapshot.activity.allSatisfy { $0.sentPrompt == nil && Engine(rawValue:$0.label) == nil })
            try await Task.sleep(for:.milliseconds(10))
        }
        let card = Workspace(directory:temp,seed:false).board.cards[0]
        let outputs = card.visibleActivity.filter { Engine(rawValue:$0.label) != nil }
        precondition(recorder.calls.count == calls && calls <= 2*cap && recorder.peak == 1)
        precondition(recorder.calls.allSatisfy { $0.1.hasSuffix(OwnerReplyStyle.instructions) })
        precondition(card.activity.allSatisfy { $0.sentPrompt == nil && !$0.text.contains("Некорректный внутренний обмен") })
        if stop || bad != 0 || fail != 0 {
            precondition(chimes == 0)
            precondition(outputs.isEmpty && card.stage == .inbox && card.draft == "Число")
        } else {
            precondition(chimes == 1)
            let engine = recorder.calls[calls-1].0
            precondition(outputs.count == 1 && outputs[0].role == "Итог" && outputs[0].label == engine.rawValue)
            precondition(outputs[0].text.hasPrefix("ANSWER-\(calls)-") && !outputs[0].text.contains("ANSWER-1-"))
            precondition(outputs[0].text.contains("Проверить источник-\(calls)") == (agree == 0))
            precondition(card.stage == .review && outputs[0].isConversationEntry)
        }
    }
    var stream = AgentOutput()
    _ = stream.consume(Data(#"{"type":"result","result":"","structured_output":{"agreement":true,"answer":"4","difference":""}}"#.utf8),engine:.claude)
    let verdict = try RoundDecision(response:stream.answer)
    precondition(verdict.agreement && verdict.conclusion == "4")
    var oldCard = original
    oldCard.activity = [Activity(label:"Запуск",text:"Старые раунды"),
                        Activity(label:"Передано в CLI",text:"Раунд 1/1 · Claude Code",sentPrompt:"частный запрос"),
                        Activity(label:"Claude Code",text:"первичная гипотеза"),
                        Activity(label:"Передано в CLI",text:"Раунд 1/1 · Codex",sentPrompt:"частный запрос"),
                        Activity(label:"Codex",text:"ответ владельцу")]
    precondition(oldCard.visibleActivity.map(\.text) == ["Старые раунды","ответ владельцу"])
    oldCard.activity.removeLast()
    oldCard.activity.append(Activity(label:"Ошибка запуска",text:"Сеанс недоступен"))
    precondition(oldCard.visibleActivity.map(\.text) == ["Старые раунды","Сеанс недоступен"])
    print("PASS · досрочное согласие обоих исполнителей, предел 1 и 3, один итог, скрытый обмен, отказ и отмена")
    precondition(TeamMode.rounds.plan(first:.codex,limit:999).count == 40)
    precondition(TeamMode.rounds.plan(first:.codex,limit:0).count == 2)
    // Imported cards use their agent's mode and import prompt.
    let recorder = Recorder()
    let agents = Agents(execute:recorder.run)
    store.edit(original.id){ $0.team = nil; $0.activity = [] }
    agents.enqueue([original.id],store:store)
    for _ in 0..<500 where agents.busy { try await Task.sleep(nanoseconds:10_000_000) }
    precondition(recorder.calls.count == 2 && recorder.calls[0].1.contains(project.areas[0].prompt(.queue)))
    let entries = store.board.cards[0].activity.count
    do { try store.removeAgent(areaID,projectID:project.id,transferTo:nil); preconditionFailure() } catch is BuroError {}
    store.edit(original.id) { $0.running = true }
    do { try store.removeAgent(areaID,projectID:project.id,transferTo:project.areas[1].id); preconditionFailure() } catch is BuroError {}
    store.edit(original.id) { $0.running = false }
    try store.removeAgent(areaID,projectID:project.id,transferTo:project.areas[1].id)
    let reload = Workspace(directory:temp,seed:false)
    precondition(reload.board.cards[0].area == project.areas[1].id && reload.board.cards[0].activity.count == entries+1)
    precondition(reload.board.projects[0].areas.count == 2)
    print("PASS · parallel overlap, sequential handoff, capped rounds, bounds, cancellation, failure, import, exact prompts, transfer and reload")
}

@MainActor
private func checkRunClock() async throws {
    precondition(RunDuration.text(0) == "0:00" && RunDuration.text(7.4) == "0:07" && RunDuration.text(70) == "1:10")
    precondition(RunDuration.text(3725) == "1:02:05" && RunDuration.text(-5) == "0:00")
    precondition(RunDuration.pair(current:65,total:3600) == "1:05 / 1:00:00")
    precondition(RunDuration.spoken(current:65,total:3600).contains("1:05") && RunDuration.spoken(current:65,total:3600).contains("1:00:00"))
    precondition(RunDuration.spoken(current:65,total:3600,paused:true).contains("остановлен"))
    // Пауза вычитает ожидание: в учёт идёт только время работы.
    let base = Date()
    func moment(_ seconds: TimeInterval) -> Date { base.addingTimeInterval(seconds) }
    var timer = RunTimer(started:base)
    precondition(!timer.paused && timer.elapsed(at:moment(4)) == 4)
    timer.pause(at:moment(4))
    precondition(timer.paused && timer.elapsed(at:moment(40)) == 4)
    timer.pause(at:moment(50))
    precondition(timer.elapsed(at:moment(60)) == 4,"Повторная пауза не добавляет времени")
    timer.resume(at:moment(60))
    precondition(!timer.paused && timer.elapsed(at:moment(61)) == 5)
    timer.resume(at:moment(80))
    precondition(timer.elapsed(at:moment(61)) == 5,"Повторный запуск не сбрасывает отрезок")
    timer.pause(at:moment(70))
    precondition(timer.elapsed(at:moment(600)) == 14)
    let temp = ScratchDirectory.root.appendingPathComponent("Buro-clock-"+UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:temp) }
    let store = Workspace(directory:temp,seed:false)
    let project = Project(name:"Часы",folder:temp.path)
    let card = Card(project:project.id,area:project.areas[0].id,title:"Учёт времени")
    store.change { $0.projects = [project]; $0.cards = [card] }
    precondition(store.board.cards[0].workedTime == 0)
    let recorder = Recorder()
    let agents = Agents(execute:recorder.run)
    var elapsed: [TimeInterval] = []
    for _ in 0..<2 {
        let before = Date()
        agents.launch(store.board.cards[0],command:"Считай время",writing:false,store:store)
        guard let started = agents.started[card.id] else { preconditionFailure("Начало запуска не сохранено") }
        precondition(!started.paused && started.elapsed() <= Date().timeIntervalSince(before))
        for _ in 0..<500 where agents.busy { try await Task.sleep(for:.milliseconds(10)) }
        precondition(agents.started[card.id] == nil)
        elapsed.append(store.board.cards[0].workedTime)
    }
    precondition(elapsed[0] >= 0.08 && elapsed[1] >= elapsed[0] + 0.08)
    precondition(Workspace(directory:temp,seed:false).board.cards[0].workedTime == elapsed[1])
    // После запуска счётчик исчезает, а замер остаётся: по нему время видно в открытой карточке и на плитке.
    precondition(RunDuration.spent(session:65,total:3600).contains("1:05") && RunDuration.spent(session:65,total:3600).contains("1:00:00"))
    let finished = store.board.cards[0]
    let spent = finished.timeReadout()
    precondition(agents.started[card.id] == nil && spent.total == finished.workedTime)
    guard let lastRun = finished.lastTimedRun else { preconditionFailure("Запуск последнего замера времени не найден") }
    precondition(abs(spent.session - finished.workedTime(in:lastRun)) < 0.001)
    precondition(spent.session > 0 && spent.session < spent.total,"Сеанс показывает последний запуск, итог — оба: \(spent)")
    precondition(finished.timeReadout(run:lastRun).session == spent.session)
    precondition(Card(project:project.id,area:project.areas[0].id,title:"Без запусков").timeReadout().total == 0)
    print("PASS · время текущего запуска, общее время задачи и замер после завершения")
}

/// Очередь на запись и ожидание ответа владельца останавливают таймер задачи.
@MainActor
private func checkClockPauses() async throws {
    let folder = ScratchDirectory.root.appendingPathComponent("Buro-clock-pause-"+UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:folder) }
    let store = Workspace(directory:folder,seed:false)
    let project = Project(name:"Пауза таймера",folder:folder.path)
    let writers = [Card(project:project.id,area:project.areas[1].id,title:"Пишет"),
                   Card(project:project.id,area:project.areas[1].id,title:"Ждёт очередь")]
    let asking = Card(project:project.id,area:project.areas[1].id,title:"Ждёт ответа")
    store.change { $0.projects = [project]; $0.cards = writers + [asking] }

    let release = DispatchSemaphore(value:0)
    let queue = Agents { _,_,_,prompt,_,progress in
        guard prompt.contains("ПЕРВЫЙ") else { return "Готово" }
        progress("Пишет")
        guard release.wait(timeout:.now()+8) == .success else { throw BuroError("Таймер первой записи") }
        return "Готово"
    }
    let launched = Date()
    queue.launch(writers[0],command:"ПЕРВЫЙ",writing:true,store:store)
    queue.launch(writers[1],command:"ВТОРОЙ",writing:true,store:store)
    for _ in 0..<150 where queue.started[writers[1].id]?.paused != true { try await Task.sleep(for:.milliseconds(20)) }
    guard let waiting = queue.started[writers[1].id], waiting.paused else { preconditionFailure("Таймер очереди не остановлен") }
    precondition(queue.stage(for:store.board.cards[1]) == .queued)
    precondition(queue.started[writers[0].id]?.paused == false,"У пишущей задачи таймер идёт")
    let frozen = waiting.elapsed()
    try await Task.sleep(for:.milliseconds(200))
    precondition(queue.started[writers[1].id]?.elapsed() == frozen,"Показания в очереди не меняются")
    release.signal()
    for _ in 0..<300 where queue.busy { try await Task.sleep(for:.milliseconds(20)) }
    let waited = Date().timeIntervalSince(launched)
    let queued = store.board.cards[1].workedTime
    precondition(store.board.cards[0].workedTime >= 0.2,"Время записи учтено целиком")
    precondition(queued + 0.2 <= waited,"Ожидание очереди не попало в учёт: \(queued) из \(waited)")

    let decided = DispatchSemaphore(value:0)
    let answers = Agents { job,engine,_,_,_,_ in
        job.onApproval(.requested(AgentApproval(id:.number(1),engine:engine,title:"Действие",
                                                reason:nil,details:"Без изменений на диске") { _ in decided.signal() }))
        guard decided.wait(timeout:.now()+8) == .success else { throw BuroError("Агент не получил решение") }
        return "Готово"
    }
    let asked = Date()
    answers.launch(asking,command:"СПРОСИ",writing:false,store:store)
    for _ in 0..<150 where answers.started[asking.id]?.paused != true { try await Task.sleep(for:.milliseconds(20)) }
    guard let pending = answers.started[asking.id], pending.paused else { preconditionFailure("Таймер ожидания не остановлен") }
    precondition(answers.stage(for:store.board.cards[2]) == .awaitingAnswer)
    let held = pending.elapsed()
    try await Task.sleep(for:.milliseconds(200))
    precondition(answers.started[asking.id]?.elapsed() == held,"Показания при ожидании ответа не меняются")
    guard let request = answers.approvals[asking.id]?.first else { preconditionFailure("Запрос подтверждения не виден") }
    answers.answerApproval(request,for:asking.id,allow:false)
    precondition(answers.started[asking.id]?.paused == false,"После решения таймер продолжает счёт")
    for _ in 0..<300 where answers.busy { try await Task.sleep(for:.milliseconds(20)) }
    let answered = store.board.cards[2].workedTime
    precondition(answered + 0.2 <= Date().timeIntervalSince(asked),"Ожидание ответа не попало в учёт: \(answered)")
    print("PASS · таймер стоит в очереди и при ожидании ответа, учитывается только отработанное время")
}

@MainActor
private func checkAutomaticMode() async throws {
    let now = Date()
    func window(_ remaining: Double, _ hours: Double?, period: ClaudeUsagePeriod? = nil) -> UsageLimitWindow {
        UsageLimitWindow(usedPercent:100-remaining,label:nil,resetsAt:hours.map { now.addingTimeInterval($0*3600) },claudePeriod:period)
    }
    let codex = window(60,6)
    let claude = window(20,1,period:.session)
    let preferClaude = UsageLimitSnapshot(codex:[codex],claude:[claude,window(0,1)])
    let preferCodex = UsageLimitSnapshot(codex:[codex],claude:[claude,window(80,80,period:.week)])
    let exhausted = UsageLimitSnapshot(codex:[window(0,1)],claude:[window(0,3,period:.session),window(78,140,period:.week)])
    precondition(preferClaude.preferredEngine(at:now,fallback:.codex) == .claude)
    precondition(preferCodex.preferredEngine(at:now,fallback:.claude) == .codex)
    precondition(UsageLimitSnapshot(codex:[codex,window(0,48)],claude:[claude]).preferredEngine(at:now,fallback:.codex) == .claude)
    precondition(UsageLimitSnapshot(codex:[codex,window(0,-1)],claude:[]).preferredEngine(at:now,fallback:.claude) == .codex)
    precondition(UsageLimitSnapshot(codex:[window(80,nil)],claude:[claude]).preferredEngine(at:now,fallback:.codex) == .claude)
    precondition(UsageLimitSnapshot(codex:[window(0,nil)],claude:[]).preferredEngine(at:now,fallback:.codex) == .claude)
    precondition(UsageLimitSnapshot(codex:[],claude:[]).preferredEngine(at:now,fallback:.claude) == .claude)
    precondition(UsageLimitSnapshot(codex:[codex],claude:[window(60,6,period:.session)]).preferredEngine(at:now,fallback:.codex) == .codex)
    precondition(UsageLimitSnapshot(codex:[codex],claude:exhausted.claude).preferredEngine(at:now,fallback:.claude) == .codex)
    precondition(UsageLimitSnapshot(codex:[codex],claude:[claude,window(0,140,period:.week)]).preferredEngine(at:now,fallback:.claude) == .codex)
    let nearReset = UsageLimitSnapshot(codex:[codex],claude:[window(2,0.01,period:.session),window(78,2,period:.week)])
    precondition(nearReset.preferredEngine(at:now,fallback:.claude) == .codex)
    precondition(exhausted.preferredEngine(at:now,fallback:.claude) == nil)

    let folder = ScratchDirectory.root.appendingPathComponent("buro-auto-" + UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:folder) }
    let store = Workspace(directory:folder,seed:false)
    var project = Project(name:"Тест автовыбора",folder:folder.path)
    project.areas[1].team = .automatic
    project.areas[1].setDefaultModel("sonnet",for:.claude)
    var card = Card(project:project.id,area:project.areas[1].id,title:"Проверить лимиты")
    card.setFileAccess(.readOnly,for:.claude)
    card.setApprovalPolicy(.never,for:.claude)
    card.setEffort(.high,for:.claude)
    store.change { $0.projects = [project]; $0.cards = [card] }

    var reads = 0
    let agents = Agents(loadUsageLimits:{
        await MainActor.run {
            let snapshots = [preferClaude,preferCodex,preferClaude,preferCodex,exhausted]
            let snapshot = snapshots[min(reads,snapshots.count - 1)]
            reads += 1
            return snapshot
        }
    },execute:{ job,engine,_,prompt,writing,_ in
        if writing {
            precondition(engine == .codex && job.access?.sandbox == .workspace && job.access?.approvals == .onRequest)
            precondition(job.responseSchema == nil && prompt.contains("можно менять файлы"))
            return "Запись"
        }
        precondition(job.access?.sandbox == .readOnly && job.access?.approvals == .never && prompt.contains("файлы доступны только для чтения"))
        if engine == .claude { precondition(job.requestedModel == "sonnet" && job.requestedEffort == .high) }
        return "Чтение"
    })
    agents.launch(card,command:"Первое поручение",store:store)
    precondition(agents.busy && agents.progress[card.id]?.contains("Сравнивает лимиты") == true)
    precondition(agents.enqueueMessage(card.id,text:"Следующее поручение",store:store))
    for _ in 0..<300 where agents.busy { try await Task.sleep(for:.milliseconds(10)) }
    precondition(!agents.busy && reads == 2)
    let saved = Workspace(directory:folder,seed:false)
    precondition(saved.area(for:card)?.team == .automatic && saved.board.cards[0].team == nil && saved.board.cards[0].engine == .codex)
    let starts = saved.board.cards[0].activity.filter { $0.label == "Запуск" }
    precondition(starts.count == 2 && starts.allSatisfy { $0.text.contains(TeamMode.automatic.title) })
    precondition(starts[0].text.hasSuffix("Claude Code") && starts[1].text.hasSuffix("Codex"))
    precondition(saved.board.cards[0].activity.filter { Engine(rawValue:$0.label) != nil }.map(\.text) == ["Чтение","Запись"])

    agents.launch(store.board.cards[0],command:"Поручение после ответа",store:store)
    for _ in 0..<300 where agents.busy { try await Task.sleep(for:.milliseconds(10)) }
    precondition(reads == 3 && store.board.cards[0].activity.last?.label == "Claude Code")
    agents.enqueue([card.id],store:store)
    for _ in 0..<300 where agents.busy { try await Task.sleep(for:.milliseconds(10)) }
    precondition(reads == 4 && store.board.cards[0].activity.last?.label == "Codex" && store.board.cards[0].activity.last?.text == "Чтение")
    store.edit(card.id) { $0.team = .single; $0.setApprovalPolicy(.never,for:.codex) }
    agents.launch(card,command:"Ручной режим",writing:false,store:store)
    for _ in 0..<300 where agents.busy { try await Task.sleep(for:.milliseconds(10)) }
    precondition(reads == 4 && store.board.cards[0].activity.last?.label == "Codex")

    store.edit(card.id) { $0.team = .automatic }
    let launches = store.board.cards[0].activity.filter { $0.label == "Передано в CLI" }.count
    agents.launch(card,command:"Нет доступного лимита",store:store)
    for _ in 0..<300 where agents.busy { try await Task.sleep(for:.milliseconds(10)) }
    let blocked = store.board.cards[0]
    precondition(reads == 5 && blocked.activity.filter { $0.label == "Передано в CLI" }.count == launches)
    precondition(blocked.activity.last?.label == "Ошибка запуска" && blocked.draft == "Нет доступного лимита")

    store.edit(card.id) { $0.draft = "" }
    agents.launch(card,command:"Отменяемое поручение",store:store)
    agents.stop(card.id)
    try await Task.sleep(for:.milliseconds(100))
    precondition(!agents.busy && store.board.cards[0].draft == "Отменяемое поручение")
    precondition(store.board.cards[0].activity.last?.label == "Остановлено")
    print("PASS · автовыбор по времени сброса, окна лимитов, наследование, очередь, права и отмена")
}

@MainActor
private func checkAutomaticWorkerRefresh() async throws {
    let folder = ScratchDirectory.root.appendingPathComponent("buro-auto-refresh-" + UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:folder) }
    let store = Workspace(directory:folder,seed:false)
    let project = Project(name:"Проверка обновления лимитов",folder:folder.path)
    let area = project.areas[1].id
    let writer = plannedCard(in:project,title:"Текущая запись")
    var waiting = Card(project:project.id,area:area,title:"Автовыбор в очереди",team:.automatic)
    waiting.setFileAccess(.readOnly,for:.claude)
    store.change { $0.projects = [project]; $0.cards = [writer,waiting] }

    let reset = Date().addingTimeInterval(3600)
    let available = UsageLimitWindow(usedPercent:15,label:nil,resetsAt:reset)
    let drained = UsageLimitWindow(usedPercent:100,label:nil,resetsAt:reset)
    let claude = UsageLimitWindow(usedPercent:25,label:nil,resetsAt:reset,claudePeriod:.session)
    let release = DispatchSemaphore(value:0)
    var reads = 0
    let agents = Agents(loadUsageLimits:{
        await MainActor.run {
            reads += 1
            return UsageLimitSnapshot(codex:[reads == 1 ? available : drained],claude:[claude])
        }
    },isolation:{ _ in nil },execute:{ job,engine,_,prompt,writing,progress in
        if job.responseSchema == WritePlan.schema {
            precondition(engine == .codex && !writing && job.access?.sandbox == .readOnly)
            return try testWritePlan(["shared.swift"])
        }
        if prompt.contains("HOLD_WRITER") {
            precondition(engine == .codex && writing && job.stageFiles?.paths.count == 1)
            progress("Удерживает запись")
            guard release.wait(timeout:.now()+10) == .success else { throw BuroError("Таймер записи") }
            return try stageResult("Запись закончена")
        }
        precondition(engine == .claude && !writing && job.stageFiles == nil && job.access?.sandbox == .readOnly)
        return "Ответ после обновления лимитов"
    })
    agents.launch(writer,command:"HOLD_WRITER",writing:true,store:store)
    for _ in 0..<150 where agents.progress[writer.id]?.contains("Удерживает запись") != true {
        try await Task.sleep(for:.milliseconds(10))
    }
    precondition(agents.progress[writer.id]?.contains("Удерживает запись") == true)
    agents.launch(waiting,command:"WAIT_FOR_WORKER",store:store)
    for _ in 0..<150 where store.board.cards[1].stage != .queued {
        try await Task.sleep(for:.milliseconds(10))
    }
    precondition(reads == 1 && store.board.cards[1].stage == .queued)
    release.signal()
    for _ in 0..<300 where agents.busy { try await Task.sleep(for:.milliseconds(10)) }
    let activity = store.board.cards[1].activity
    precondition(!agents.busy && reads == 2)
    precondition(activity.filter { $0.label == "Запуск" }.map(\.text) == ["Разработчик · Автовыбор по лимитам · Claude Code"])
    precondition(activity.last?.label == "Claude Code" && activity.last?.text == "Ответ после обновления лимитов")
    print("PASS · автовыбор обновляет лимиты после ожидания записи и запускает нового исполнителя с его доступом")
}

@MainActor private func checkQuotaContinuation() async throws {
    let folder = ScratchDirectory.root.appendingPathComponent("Buro-quota-" + UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:folder) }
    let store = Workspace(directory:folder,seed:false)
    let project = Project(name:"Проверка передачи",folder:folder.path)
    var card = plannedCard(in:project,title:"Продолжить правку")
    card.team = .single
    store.change { $0.projects = [project]; $0.cards = [card] }
    let source = folder.appendingPathComponent("source.swift")
    try Data("before".utf8).write(to:source)
    let check = "swift test --filter First"
    let followUp = "swift test --filter Second"
    let plan = #"{"kind":"files","changes":[{"operation":"edit","path":"source.swift","destination":null}],"dependencies":[],"checkResources":[],"checkFiles":[],"checks":"swift test --filter First\nswift test --filter Second","reason":""}"#
    let agents = Agents(loadUsageLimits:{ UsageLimitSnapshot(codex:[],claude:[]) },
                        isolation:{ _ in nil },stagesEdits:true) { job,engine,_,prompt,_,_ in
        if job.responseSchema == WritePlan.schema { return plan }
        if prompt.contains("Этап общих проверок") {
            guard let scratch = job.executionScratch else { throw BuroError("Проверки потеряли временную папку.") }
            let output = scratch.appendingPathComponent("first-check")
            precondition(try! String(contentsOf:source,encoding:.utf8) == "готовая правка")
            if engine == .claude {
                precondition(!prompt.contains("Уже завершённые команды проверки"))
                try Data("PASS".utf8).write(to:output,options:.withoutOverwriting)
                job.commands.begin(id:"first",command:check)
                job.commands.finish(id:"first",succeeded:true)
                throw AgentQuotaExceeded(detail:"Лимит Claude",resetsAt:.now.addingTimeInterval(60))
            }
            precondition(prompt.contains("прошла · " + check) && prompt.contains(followUp))
            precondition(try! String(contentsOf:output,encoding:.utf8) == "PASS")
            return try stageResult("Оставшаяся проверка выполнена")
        }
        guard let draft = job.stageFiles?.paths.first else { throw BuroError("Потеряна копия правки.") }
        let file = URL(fileURLWithPath:draft)
        if engine == .codex {
            try Data("промежуточная правка".utf8).write(to:file)
            throw AgentQuotaExceeded(detail:"Лимит Codex",resetsAt:.now.addingTimeInterval(0.9))
        }
        precondition(prompt.contains("Продолжение текущего этапа после лимита Codex"))
        precondition(try! String(contentsOf:file,encoding:.utf8) == "промежуточная правка")
        try Data("готовая правка".utf8).write(to:file)
        return try stageResult("Правки закончены")
    }
    agents.launch(card,command:"Исправь и проверь",store:store)
    try await until { agents.progress[card.id]?.contains("доступные исполнители исчерпали лимит") == true }
    precondition(agents.stage(for:store.board.cards[0]) == .queued && agents.scheduled(card.id))
    try await until { !agents.busy }
    let finished = store.board.cards[0]
    precondition(finished.lastRunSucceeded == true)
    precondition(finished.activity.filter { $0.label == "Продолжение после лимита" }.map(\.text) == ["Codex → Claude Code","Claude Code → Codex"])
    precondition(finished.activity.filter { $0.label == "Правки применены" }.count == 1)
    precondition(finished.activity.last?.text == "Правки закончены\n\nОставшаяся проверка выполнена")

    var output = AgentOutput()
    _ = output.consume(Data(#"{"type":"result","is_error":true,"result":"You've hit your session limit · resets 8:20pm (Europe/Sofia)"}"#.utf8),engine:.claude)
    precondition(output.quota != nil)
    let codex = AgentQuotaExceeded.codexError(["codexErrorInfo":"usageLimitExceeded"],fallback:"Лимит")
    precondition(codex is AgentQuotaExceeded)
    precondition(AgentQuotaExceeded.detect("Disk quota exceeded",engine:.claude) == nil)
    print("PASS · Лимит в обычном запуске передаёт сохранённые правки и завершённые проверки. После сброса работа продолжается.")
}

@MainActor
private func checkManualAccess() async throws {
    let folder = ScratchDirectory.root.appendingPathComponent("buro-deploy-" + UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:folder) }
    let store = Workspace(directory:folder,seed:false)
    var project = Project(name:"Тест деплоя",folder:folder.path)
    project.areas[1].team = .automatic
    project.areas[1].setApprovalPolicy(.automatic,for:.claude)
    let area = project.areas[1].id
    var test = Card(project:project.id,area:area,title:"Тестовый релиз",engine:.claude)
    test.setFileAccess(.workspace,for:.claude)
    var production = Card(project:project.id,area:area,title:"Боевой релиз",engine:.codex)
    production.team = .single
    production.setFileAccess(.workspace,for:.codex)
    production.setApprovalPolicy(.automatic,for:.codex)
    var inspection = Card(project:project.id,area:area,title:"Проверка проекта")
    inspection.team = .single
    inspection.setFileAccess(.workspace,for:.codex)
    let support = Card(project:project.id,area:project.areas[0].id,title:"Доступ к отчёту")
    var readOnly = Card(project:project.id,area:area,title:"Релиз с доступом на чтение",engine:.claude)
    readOnly.setFileAccess(.readOnly,for:.claude)
    store.change { $0.projects = [project]; $0.cards = [test,production,inspection,readOnly,support] }

    let agents = Agents(loadUsageLimits:{ UsageLimitSnapshot(codex:[],claude:[]) },
                        isolation:{ _ in preconditionFailure("Запуск с рабочей папкой не требует плана по файлам") },
                        execute:{ job,engine,_,prompt,writing,_ in
        if prompt.contains(support.title) || prompt.contains(readOnly.title) {
            precondition(!writing && job.access?.sandbox == .readOnly)
            precondition(job.access?.approvals == (engine == .claude ? .automatic : .onRequest))
            return "Чтение"
        }
        precondition(writing && job.access?.sandbox == .workspace && job.responseSchema == nil)
        precondition(job.access?.approvals == (engine == .claude || prompt.contains(production.title) ? .automatic : .onRequest))
        precondition(prompt.contains("можно менять файлы") && prompt.contains("AGENTS.md"))
        precondition(prompt.contains("На этапе правок выполняй только точечные проверки"))
        precondition(prompt.contains("Когда все правки завершены, выполни каждую необходимую общую проверку один раз"))
        if prompt.contains("Продолжи выпуск") {
            precondition(prompt.contains("Делай деплой на прод") && prompt.contains("уже данное владельцем разрешение"))
        }
        return engine.rawValue
    })
    for (card,command,result) in [(test,"Делай деплой","Claude Code"), (production,"Делай деплой на прод","Codex"),
                                  (production,"Продолжи выпуск","Codex"),
                                  (inspection,"Проверь статус, при необходимости исправь и проверь снова","Codex"),
                                  (readOnly,"Делай деплой","Чтение"), (support,"Открой ссылку на отчёт","Чтение")] {
        agents.launch(card,command:command,store:store)
        for _ in 0..<300 where agents.busy { try await Task.sleep(for:.milliseconds(10)) }
        precondition(!agents.busy && store.board.cards.first(where:{ $0.id == card.id })?.activity.last?.text == result)
    }
    let deployment = store.board.cards.first { $0.id == production.id }
    precondition(deployment?.activity.contains { $0.label == "План этапа" } == false)
    let launches = deployment?.activity.filter { $0.label == "Передано в CLI" }.map(\.text)
    precondition(launches == Array(repeating:"Codex · Рабочая папка · Подтверждать за меня",count:2))
    print("PASS · ручные поручения сохраняют выбранный доступ и подтверждения для Codex и Claude Code")
}

@MainActor private func checkOperationPlan() async throws {
    let folder = ScratchDirectory.root.appendingPathComponent("Buro-operation-" + UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:folder) }
    let store = Workspace(directory:folder,seed:false)
    let project = Project(name:"Проект с релизами",folder:folder.path)
    let card = plannedCard(in:project,title:"Выпуск")
    let verification = folder.appendingPathComponent("verified")
    store.change { $0.projects = [project]; $0.cards = [card] }
    let agents = Agents(isolation:{ _ in preconditionFailure("Для операции зарезервирована рабочая папка") }) {
        job,_,_,prompt,writing,_ in
        if job.responseSchema == WritePlan.schema {
            precondition(!writing && prompt.contains("operation для выкладки"))
            return try testWritePlan([],check:verification.path,kind:"operation")
        }
        precondition(writing && job.access?.sandbox == .workspace && job.stageFiles == nil)
        precondition(job.responseSchema == WriteStageResult.schema)
        precondition(prompt.contains("Выполни порученную операцию целиком"))
        precondition(prompt.contains("Проверки из плана\nОбщая тестовая БД") && !prompt.contains("Этап общих проверок"))
        try Data().write(to:verification,options:.withoutOverwriting)
        return try stageResult("Выпуск проверен")
    }
    agents.launch(card,command:"Продолжи выпуск",store:store)
    try await until { !agents.busy }
    let finished = store.board.cards[0]
    precondition(finished.lastRunSucceeded == true && FileManager.default.fileExists(atPath:verification.path))
    precondition(finished.activity.filter { $0.label == "Передано в CLI" }.count == 1)
    precondition(finished.activity.last?.text == "Выпуск проверен")
    print("PASS · Проверки запланированного выпуска выполняются в одной сессии с выкладкой.")
}

@MainActor
private func checkWriteQueue() async throws {
    let folder = ScratchDirectory.root.appendingPathComponent("buro-write-queue-" + UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:folder) }
    let store = Workspace(directory:folder,seed:false)
    let project = Project(name:"Тест параллельной записи",folder:folder.path)
    let area = project.areas[1].id
    let otherFolder = folder.deletingLastPathComponent().appendingPathComponent("buro-independent-" + UUID().uuidString)
    let other = Project(name:"Независимый проект",folder:otherFolder.path)
    let cards = [Card(project:project.id,area:area,title:"Первый"),
                 Card(project:other.id,area:other.areas[1].id,title:"Независимый"),
                 Card(project:project.id,area:area,title:"Пересечение"),
                 Card(project:project.id,area:area,title:"Вопрос")].map { original in
        var card = original
        card.setFileAccess(.workspace,for:.codex)
        return card
    }
    store.change { $0.projects = [project,other]; $0.cards = cards }
    let first = DispatchSemaphore(value:0)
    let independent = DispatchSemaphore(value:0)
    let agents = Agents(isolation:{ _ in preconditionFailure("Запуск с рабочей папкой не требует плана по файлам") }) { job,_,_,prompt,writing,progress in
        if prompt.contains("ВОПРОС ПО КОДУ") {
            precondition(!writing && job.access?.sandbox == .readOnly && job.responseSchema == nil)
            precondition(prompt.contains("файлы доступны только для чтения"))
            return "Ответ на вопрос"
        }
        precondition(writing && job.access?.sandbox == .workspace && job.responseSchema == nil)
        if prompt.contains("ПЕРВОЕ ПОРУЧЕНИЕ") && !prompt.contains("УТОЧНЕНИЕ") {
            progress("Первая запись")
            guard first.wait(timeout:.now()+8) == .success else { throw BuroError("Таймер первой записи") }
        } else if prompt.contains("НЕЗАВИСИМОЕ ПОРУЧЕНИЕ") {
            progress("Независимая запись")
            guard independent.wait(timeout:.now()+8) == .success else { throw BuroError("Таймер независимой записи") }
        }
        return "Сделано"
    }
    agents.launch(cards[0],command:"ПЕРВОЕ ПОРУЧЕНИЕ",writing:true,store:store)
    agents.launch(cards[1],command:"НЕЗАВИСИМОЕ ПОРУЧЕНИЕ",writing:true,store:store)
    agents.launch(cards[2],command:"СОВПАДАЮЩЕЕ ПОРУЧЕНИЕ",writing:true,store:store)
    for _ in 0..<100 where agents.progress[cards[2].id]?.contains("В очереди") != true || agents.progress[cards[1].id]?.contains("Независимая запись") != true {
        try await Task.sleep(for:.milliseconds(20))
    }
    precondition(agents.progress[cards[0].id]?.contains("Первая запись") == true)
    precondition(agents.progress[cards[1].id]?.contains("Независимая запись") == true)
    precondition(agents.progress[cards[2].id]?.contains("В очереди") == true)
    precondition(agents.stage(for:store.board.cards[0]) == .active)
    precondition(agents.stage(for:store.board.cards[1]) == .active)
    precondition(agents.stage(for:store.board.cards[2]) == .queued)
    agents.launch(cards[3],command:"ВОПРОС ПО КОДУ",writing:false,store:store)
    for _ in 0..<150 where store.board.cards[3].activity.last?.label != "Codex" {
        try await Task.sleep(for:.milliseconds(20))
    }
    precondition(store.board.cards[3].activity.last?.text == "Ответ на вопрос")
    precondition(store.board.cards[3].stage == .review && agents.stage(for:store.board.cards[3]) == .review)
    precondition(!store.board.cards[3].activity.contains { $0.label == "Ошибка запуска" })
    precondition(agents.progress[cards[0].id]?.contains("Первая запись") == true)
    precondition(agents.progress[cards[2].id]?.contains("В очереди") == true)
    precondition(agents.enqueueMessage(cards[0].id,text:"УТОЧНЕНИЕ",store:store))
    precondition(store.board.cards[0].queuedMessages?.count == 1)
    precondition(store.board.cards[0].activity.last?.text == "УТОЧНЕНИЕ")
    first.signal()
    for _ in 0..<150 where store.board.cards[0].activity.filter({ $0.label == "Codex" }).count < 2 {
        try await Task.sleep(for:.milliseconds(20))
    }
    precondition(store.board.cards[2].stage == .review)
    precondition(agents.progress[cards[1].id]?.contains("Независимая запись") == true)
    let firstResult = store.board.cards[0]
    precondition(firstResult.activity.filter { $0.label == "Поручение" }.map(\.text) == ["ПЕРВОЕ ПОРУЧЕНИЕ","УТОЧНЕНИЕ"])
    precondition(firstResult.activity.filter { $0.label == "Codex" }.count == 2)
    let prompts = firstResult.activity.compactMap(\.sentPrompt)
    precondition(prompts.count == 2 && !prompts[0].contains("УТОЧНЕНИЕ") && prompts[1].contains("УТОЧНЕНИЕ"))
    precondition(firstResult.queuedMessages?.isEmpty == true)
    independent.signal()
    for _ in 0..<100 where agents.busy { try await Task.sleep(for:.milliseconds(20)) }
    precondition(!agents.busy)
    print("PASS · запись в разные проекты идёт параллельно, чтение не ждёт, уточнение передаётся следующим ходом")
}

func testWritePlan(_ paths: [String], dependencies: [UUID] = [], check: String? = nil, kind: String = "files") throws -> String {
    let data = try JSONSerialization.data(withJSONObject:[
        "kind":kind,"changes":paths.map { ["operation":"edit","path":$0,"destination":NSNull()] as [String:Any] },
        "dependencies":dependencies.map(\.uuidString),"checkResources":check.map { [$0] } ?? [],
        "checkFiles":check.map { [$0] } ?? [],"checks":check == nil ? "" : "Общая тестовая БД","reason":""
    ])
    return String(decoding:data,as:UTF8.self)
}

private func stageResult(_ answer: String, state: String = "done") throws -> String {
    String(decoding:try JSONSerialization.data(withJSONObject:["state":state,"answer":answer]),as:UTF8.self)
}

private func plannedCard(in project: Project, title: String, detail: String = "") -> Card {
    var card = Card(project:project.id,area:project.areas[1].id,title:title,detail:detail)
    card.setFileAccess(.planned,for:.codex)
    return card
}

@MainActor private func checkExpansionAndFullAccess() async throws {
    let folder = ScratchDirectory.root.appendingPathComponent("Buro-expansion-" + UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:folder) }
    let store = Workspace(directory:folder,seed:false)
    let project = Project(name:"Перепланирование",folder:folder.path)
    var cards = ["A","B","Полный доступ","Чтение","Расширение на папку"].map { plannedCard(in:project,title:$0) }
    cards[2].setFileAccess(.full,for:.codex)
    store.change { $0.projects = [project]; $0.cards = cards }
    let release = DispatchSemaphore(value:0)
    let lock = NSLock()
    var expanded = 0
    let agents = Agents(isolation:{ _ in nil }) { job,_,path,prompt,writing,progress in
        if prompt.contains("EXPAND_LIMIT") {
            if job.responseSchema == WritePlan.schema { return try testWritePlan(["a.swift"]) }
            if job.stageFiles != nil { return try stageResult("Требуется ещё один файл",state:"replan") }
            precondition(writing && job.access?.sandbox == .workspace && job.access?.approvals == .onRequest)
            precondition(prompt.contains("Требуется ещё один файл"))
            return "Запись в папке завершена"
        }
        let a = prompt.contains("EXPAND_A")
        let goal = a ? "a.swift" : "b.swift"
        if job.responseSchema == WritePlan.schema {
            let revised = prompt.contains("Новая область после остановки этапа")
            return try testWritePlan(revised ? ["a.swift","b.swift"] : [goal])
        }
        if prompt.contains("FULL_TURN") {
            precondition(job.stageFiles == nil && job.access?.sandbox == .full && writing)
            return "Полный доступ завершён"
        }
        if prompt.contains("ONLY_READ") {
            precondition(!writing && job.stageFiles == nil)
            return "Прочитано"
        }
        let files = job.stageFiles?.paths ?? []
        if files.count == 1 {
            try Data(goal.utf8).write(to:URL(fileURLWithPath:path).appendingPathComponent(goal))
            progress("Занимает свой файл")
            guard release.wait(timeout:.now()+8) == .success else { throw BuroError("Таймер перепланирования") }
            precondition(files[0].hasSuffix(goal))
            return try stageResult("Нужны оба файла",state:"replan")
        }
        precondition(files.count == 2)
        lock.lock(); expanded += 1; precondition(expanded == 1); lock.unlock()
        for file in files { try Data(goal.utf8).write(to:URL(fileURLWithPath:file)) }
        Thread.sleep(forTimeInterval:0.03)
        lock.lock(); expanded -= 1; lock.unlock()
        return try stageResult("Расширение завершено")
    }
    agents.launch(cards[0],command:"EXPAND_A",store:store)
    agents.launch(cards[1],command:"EXPAND_B",store:store)
    try await until { cards.prefix(2).allSatisfy { agents.progress[$0.id]?.contains("Занимает свой файл") == true } }
    agents.launch(cards[2],command:"FULL_TURN",store:store)
    agents.launch(cards[3],command:"ONLY_READ",writing:false,store:store)
    try await until {
        agents.progress[cards[2].id]?.contains("полный доступ") == true && store.board.cards[3].lastRunSucceeded == true
    }
    release.signal()
    release.signal()
    try await until { !agents.busy }
    agents.launch(cards[4],command:"EXPAND_LIMIT",store:store)
    try await until { !agents.busy }
    precondition(store.board.cards.allSatisfy { $0.lastRunSucceeded == true })
    precondition(store.board.cards.prefix(2).allSatisfy { $0.activity.filter { $0.label == "Уточнение плана" }.count == 1 })
    precondition(store.board.cards[4].activity.filter { $0.label == "План этапа" }.count == 4)
    precondition(store.board.cards[4].activity.last?.text == "Запись в папке завершена")
    print("PASS · Одновременное расширение освобождает прежние файлы, выдаёт оба пути заново и не блокирует чтение.")
}

@MainActor private func until(_ condition: () -> Bool) async throws {
    for _ in 0..<300 {
        if condition() { return }
        try await Task.sleep(for:.milliseconds(15))
    }
    throw BuroError("Истекло время проверки планировщика.")
}

@MainActor private func checkProjectAnalysisQueues() async throws {
    let folder = ScratchDirectory.root.appendingPathComponent("Buro-analysis-" + UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:folder) }
    let store = Workspace(directory:folder,seed:false)
    var firstProject = Project(name:"Demo",folder:folder.appendingPathComponent("firstProject").path)
    firstProject.areas[0].projectFileEdits = true
    let firstProjectFolder = firstProject.folder
    let other = Project(name:"Другой проект",folder:folder.appendingPathComponent("other").path)
    let projects = [firstProject,other]
    let cards = projects.flatMap { project in
        (1...2).map { Card(project:project.id,area:project.areas[0].id,title:"\(project.name) \($0)") }
    }
    let releaseFirst = DispatchSemaphore(value:0)
    let releaseOther = DispatchSemaphore(value:0)
    store.change { $0.projects = projects; $0.cards = cards }
    let agents = Agents { _,_,path,prompt,writing,progress in
        precondition(!writing)
        if prompt.contains(cards[0].title) || prompt.contains(cards[2].title) {
            let release = path == firstProjectFolder ? releaseFirst : releaseOther
            progress("Разбор начат")
            guard release.wait(timeout:.now()+8) == .success else { throw BuroError("Истекло время разбора.") }
        }
        return "Итог разбора"
    }
    agents.enqueue(cards.map(\.id),store:store)
    try await until {
        agents.progress[cards[0].id]?.contains("Разбор начат") == true &&
        agents.progress[cards[2].id]?.contains("Разбор начат") == true
    }
    precondition(agents.pending(in:firstProject.id) == 1 && agents.pending(in:other.id) == 1)
    let api = MobileAPI(store:store,agents:agents,token:"test")
    let request = MobileRequest(method:"GET",path:"/api/board")
    let payload = try JSONSerialization.jsonObject(with:api.respondAuthenticated(to:request).body) as? [String:Any]
    precondition(payload?["pending"] as? Int == 2)
    precondition((payload?["projects"] as? [[String:Any]])?.compactMap { $0["pending"] as? Int } == [1,1])
    agents.clearQueue(in:other.id)
    precondition(agents.pending(in:firstProject.id) == 1 && agents.pending(in:other.id) == 0)
    releaseFirst.signal()
    try await until { store.board.cards[1].lastRunSucceeded == true }
    precondition(agents.pending(in:firstProject.id) == 0 && agents.scheduled(cards[2].id))
    releaseOther.signal()
    try await until { !agents.busy }
    precondition(store.board.cards[3].activity.isEmpty)
    print("PASS · Разбор, счётчик и снятие ожидающих независимы для разных проектов.")
}

@MainActor private func checkPlannedWriteQueue(order: [Int], acrossProjects: Bool = false) async throws {
    let folder = ScratchDirectory.root.appendingPathComponent("Buro-planned-" + UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:folder) }
    let store = Workspace(directory:folder,seed:false)
    let root = WriteScope(folder:folder.path).root
    let a = folder.appendingPathComponent("a.swift"), b = folder.appendingPathComponent("b.swift")
    try Data("base-a".utf8).write(to:a)
    try Data("base-b".utf8).write(to:b)
    try FileManager.default.createSymbolicLink(at:folder.appendingPathComponent("alias.swift"),withDestinationURL:a)
    let project = Project(name:"Одна папка",folder:root)
    let another = Project(name:"Второй проект с той же папкой",folder:folder.path)
    let cards = ["A","B","C"].map { name in
        let owner = name == "C" && acrossProjects ? another : project
        return Card(project:owner.id,area:owner.areas[1].id,title:"Карточка \(name)")
    }
    store.change { $0.projects = acrossProjects ? [project,another] : [project]; $0.cards = cards }
    let holdA = DispatchSemaphore(value:0), holdB = DispatchSemaphore(value:0)
    let lock = NSLock()
    var intervals: [String:DateInterval] = [:]
    var plansC = 0
    let agents = Agents(isolation:{ _ in nil }) { job,engine,_,prompt,writing,progress in
        precondition(engine == .codex)
        let aTurn = prompt.contains("WORK_A"), bTurn = prompt.contains("WORK_B")
        if job.responseSchema == WritePlan.schema {
            precondition(!writing && job.access?.sandbox == .readOnly && job.access?.approvals == .never)
            if !aTurn && !bTurn {
                lock.lock(); plansC += 1; let current = plansC; lock.unlock()
                if current > 1 { precondition(try! String(contentsOf:a,encoding:.utf8) == "A-final") }
            }
            return try testWritePlan([aTurn ? "a.swift" : bTurn ? "b.swift" : "alias.swift"])
        }
        let label = aTurn ? "A" : bTurn ? "B" : "C"
        let target = bTurn ? b : a
        precondition(writing && job.stageFiles?.paths == [root + "/" + target.lastPathComponent])
        if label == "C" {
            precondition(try! String(contentsOf:a,encoding:.utf8) == "A-final")
            precondition(try! String(contentsOf:b,encoding:.utf8) == "B-start")
            try Data("C-final".utf8).write(to:a)
        } else {
            let start = Date()
            try Data((label + "-start").utf8).write(to:target)
            progress(label + " writes")
            let hold = aTurn ? holdA : holdB
            guard hold.wait(timeout:.now()+8) == .success else { throw BuroError("Ожидание \(label)") }
            try Data((label + "-final").utf8).write(to:target)
            let interval = DateInterval(start:start,end:.now)
            lock.lock(); intervals[label] = interval; lock.unlock()
        }
        return try stageResult("Итог " + label)
    }
    let commands = ["WORK_A","WORK_B","WORK_C"]
    agents.launch(cards[0],command:commands[0],store:store)
    try await until { agents.progress[cards[0].id]?.contains("A writes") == true }
    for index in order.dropFirst() { agents.launch(cards[index],command:commands[index],store:store) }
    try await until {
        agents.progress[cards[0].id]?.contains("A writes") == true &&
        agents.progress[cards[1].id]?.contains("B writes") == true &&
        agents.progress[cards[2].id]?.contains("a.swift · ждёт задачу «Карточка A»") == true
    }
    precondition(agents.stage(for:store.board.cards[2]) == .queued)
    let reason = agents.progress[cards[2].id] ?? ""
    precondition(try! String(contentsOf:a,encoding:.utf8) == "A-start")
    holdA.signal()
    try await until { !agents.scheduled(cards[2].id) }
    precondition(agents.scheduled(cards[1].id))
    precondition(try! String(contentsOf:a,encoding:.utf8) == "C-final")
    holdB.signal()
    try await until { !agents.busy }
    precondition(plansC >= 2)
    precondition(store.board.cards.map { $0.activity.last?.text } == ["Итог A","Итог B","Итог C"])
    guard let first = intervals["A"], let second = intervals["B"], first.intersects(second) else {
        throw BuroError("Нет пересечения интервалов фактической записи.")
    }
    let date = ISO8601DateFormatter()
    date.formatOptions = [.withInternetDateTime,.withFractionalSeconds]
    let time = { (interval: DateInterval) in date.string(from:interval.start) + " — " + date.string(from:interval.end) }
    print("PASS · \(order.map { ["A","B","C"][$0] }.joined(separator:",")) · A \(time(first)) · B \(time(second))")
    let scope = acrossProjects ? "Разные проекты с одной папкой" : "Один проект"
    print("PASS · \(scope). C: \(reason). После A прочитала A-final, записала C-final при активной B.")
}

@MainActor private func checkStagedEdits() async throws {
    let folder = ScratchDirectory.root.appendingPathComponent("Buro-staged-test-" + UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:folder) }
    let store = Workspace(directory:folder,seed:false)
    let root = folder.appendingPathComponent("project")
    let workflow = root.appendingPathComponent("docs/workflow")
    try FileManager.default.createDirectory(at:workflow,withIntermediateDirectories:true)
    let shared = root.appendingPathComponent("Desk.swift")
    let openingMarker = String(repeating:"<",count:7) + " Buro current"
    let base = "let background = 0\nlet example = \"\(openingMarker)\"\n" +
        (1...12).map { "// separator \($0)\n" }.joined() + "let sidebar = 0\n"
    try Data(base.utf8).write(to:shared)
    try Data("Правила\n".utf8).write(to:root.appendingPathComponent("AGENTS.md"))
    var project = Project(name:"Общий файл",folder:root.path)
    project.areas[0].projectFileEdits = true
    let supportTicket = Card(project:project.id,area:project.areas[0].id,title:"Разделители",
                             reference:"RS-900002",source:"ticket:example")
    let cards = [plannedCard(in:project,title:"Фон"), supportTicket, plannedCard(in:project,title:"Цвет")]
    store.change { $0.projects = [project]; $0.cards = cards }
    let reloadedArea = Workspace(directory:folder,seed:false).area(for:supportTicket)
    precondition(reloadedArea?.kind == .support && supportTicket.allowsFileEdits(in:reloadedArea))
    let commands = ["PATCH_BG","PATCH_SIDEBAR","PATCH_COLOR"]
    let gates = commands.map { _ in DispatchSemaphore(value:0) }
    let agents = Agents(isolation:{ _ in nil },stagesEdits:true) { job,_,cwd,prompt,writing,progress in
        guard let index = commands.firstIndex(where:prompt.contains) else { throw BuroError("Не найдено поручение.") }
        precondition(cwd == root.path)
        if job.responseSchema == WritePlan.schema { return try testWritePlan(["Desk.swift","AGENTS.md"]) }
        precondition(writing && job.access?.sandbox == .workspace)
        if index == 1 { precondition(prompt.contains("Тикет") || prompt.contains("RS-900002")) }
        guard let path = job.stageFiles?.paths.first(where:{ $0.hasSuffix("/Desk.swift") }) else {
            throw BuroError("Не выданы копии для подготовки правок.")
        }
        precondition(path != WriteScope(folder:shared.path).root)
        let copy = URL(fileURLWithPath:path)
        let text = try String(contentsOf:copy,encoding:.utf8)
        if index == 2, prompt.contains("Совмести обе правки") {
            precondition(text.split(whereSeparator:\.isNewline).contains { $0.hasPrefix(openingMarker + " Buro-edits-") })
            precondition(text.contains("let sidebar = 1"))
            let current = try String(contentsOf:shared,encoding:.utf8)
            precondition(current.contains("let background = 1"))
            try Data(current.replacingOccurrences(of:"background = 1",with:"background = 3").utf8).write(to:copy)
            return try stageResult("Пересечение устранено")
        }
        precondition(text == base)
        let variant = index == 1 ? base.replacingOccurrences(of:"sidebar = 0",with:"sidebar = 1")
            : base.replacingOccurrences(of:"background = 0",with:"background = \(index + 1)")
        try Data(variant.utf8).write(to:copy)
        progress("Правка подготовлена")
        guard gates[index].wait(timeout:.now()+10) == .success else { throw BuroError("Таймер подготовки правок.") }
        return try stageResult("Правка готова")
    }
    for (card,command) in zip(cards,commands) { agents.launch(card,command:command,store:store) }
    try await until { cards.allSatisfy { agents.progress[$0.id]?.contains("Правка подготовлена") == true } }
    precondition(try! String(contentsOf:shared,encoding:.utf8) == base)
    for index in cards.indices {
        gates[index].signal()
        try await until { store.board.cards[index].lastRunSucceeded == true }
    }
    let result = try String(contentsOf:shared,encoding:.utf8)
    precondition(result.contains("background = 3") && result.contains("sidebar = 1"))
    for card in store.board.cards {
        precondition(card.activity.filter { $0.label == "Правки применены" }.map(\.text) == ["Desk.swift"])
    }
    print("PASS · Доска: поддержка правит файл из тикета, независимые правки объединяются, пересечение разрешается.")
}

@MainActor private func checkPlanningDoesNotReserveFolder() async throws {
    let folder = ScratchDirectory.root.appendingPathComponent("Buro-plans-" + UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:folder) }
    let store = Workspace(directory:folder,seed:false)
    let project = Project(name:"Планирование",folder:folder.path)
    let cards = ["Медленный план","Готовый план"].map { plannedCard(in:project,title:$0) }
    store.change { $0.projects = [project]; $0.cards = cards }
    let letPlanFinish = DispatchSemaphore(value:0)
    let check = folder.appendingPathComponent("outputs/check.sqlite")
    let agents = Agents(isolation:{ _ in nil }) { job,_,_,prompt,writing,_ in
        if prompt.contains("SLOW_PLAN") {
            if job.responseSchema == WritePlan.schema {
                precondition(!writing)
                guard letPlanFinish.wait(timeout:.now()+8) == .success else { throw BuroError("Истекло время плана.") }
                return try testWritePlan(["a.swift"])
            }
            return try stageResult("A закончила")
        }
        if job.responseSchema == WritePlan.schema { return try testWritePlan(["b.swift"],check:check.path) }
        if job.stageFiles?.paths.first?.hasSuffix("b.swift") == true {
            try Data("B".utf8).write(to:folder.appendingPathComponent("b.swift"))
            try FileManager.default.createDirectory(at:check.deletingLastPathComponent(),withIntermediateDirectories:false)
        } else {
            precondition(job.stageFiles?.paths == [WriteScope(folder:check.path).root])
            try Data("проверено".utf8).write(to:check)
        }
        return try stageResult("B закончила этап")
    }
    agents.launch(cards[0],command:"SLOW_PLAN",store:store)
    agents.launch(cards[1],command:"READY_PLAN",store:store)
    try await until { store.board.cards[1].lastRunSucceeded == true }
    precondition(agents.progress[cards[0].id]?.contains("Планирует запись") == true)
    precondition(try! String(contentsOf:check,encoding:.utf8) == "проверено")
    letPlanFinish.signal()
    try await until { !agents.busy }
    precondition(store.board.cards[0].lastRunSucceeded == true)
    print("PASS · Незаконченный план не блокирует запись соседа. Путь проверки проверяется перед её этапом.")
}


@MainActor private func checkResourcesAndDependencies() async throws {
    let folder = ScratchDirectory.root.appendingPathComponent("Buro-resources-" + UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:folder) }
    let store = Workspace(directory:folder,seed:false)
    let project = Project(name:"Общая БД",folder:folder.path)
    let cards = ["A","B","Зависимая"].map { plannedCard(in:project,title:$0) }
    store.change { $0.projects = [project]; $0.cards = cards }
    let db = folder.appendingPathComponent("test.sqlite").path
    let hold = DispatchSemaphore(value:0), code = DispatchSemaphore(value:0)
    let lock = NSLock()
    var order: [String] = []
    let agents = Agents(isolation:{ _ in nil }) { job,_,path,prompt,_,progress in
        let a = prompt.contains("CHECK_A"), b = prompt.contains("CHECK_B")
        if job.responseSchema == WritePlan.schema {
            return try testWritePlan([a ? "a.swift" : b ? "b.swift" : "dependent.swift"],
                                     dependencies:a || b ? [] : [cards[0].id],check:a || b ? db : nil)
        }
        precondition(a || b,"Зависимый этап не должен выполняться после ошибки A")
        let name = a ? "A" : "B"
        if job.stageFiles?.paths.first?.hasSuffix("test.sqlite") == true {
            precondition(prompt.contains(name + " implementation") && prompt.contains("Общая тестовая БД"))
            precondition(prompt.contains("Выполни каждую команду из плана один раз"))
            precondition(job.executionScratch.map { prompt.contains($0.path) } == true && prompt.contains("«blocked»"))
            lock.lock(); order.append(name + " start"); lock.unlock()
            let sqlite = Process()
            sqlite.executableURL = URL(fileURLWithPath:"/usr/bin/sqlite3")
            sqlite.arguments = [db,"CREATE TABLE IF NOT EXISTS checks (card TEXT); INSERT INTO checks VALUES ('\(name)');"]
            try sqlite.run()
            sqlite.waitUntilExit()
            guard sqlite.terminationStatus == 0 else { throw BuroError("Не удалось записать проверку в SQLite.") }
            if a {
                progress("A checks")
                guard hold.wait(timeout:.now()+8) == .success else { throw BuroError("Таймер БД") }
            }
            lock.lock(); order.append(name + " end"); lock.unlock()
            return try stageResult(a ? "A failed" : "B verified",state:a ? "failed" : "done")
        }
        precondition(prompt.contains("На этапе правок выполняй только точечные проверки"))
        precondition(prompt.contains("Общие проверки, включая сборку всего проекта"))
        precondition(!prompt.contains("Общая тестовая БД"))
        try Data(name.utf8).write(to:URL(fileURLWithPath:path).appendingPathComponent(a ? "a.swift" : "b.swift"))
        if b {
            progress("B wrote code")
            guard code.wait(timeout:.now()+8) == .success else { throw BuroError("Таймер кода") }
        }
        return try stageResult(name + " implementation")
    }
    agents.launch(cards[0],command:"CHECK_A",store:store)
    try await until { agents.progress[cards[0].id]?.contains("A checks") == true }
    agents.launch(cards[1],command:"CHECK_B",store:store)
    agents.launch(cards[2],command:"WAIT_RESULT",store:store)
    try await until { agents.progress[cards[1].id]?.contains("B wrote code") == true }
    code.signal()
    try await until {
        agents.progress[cards[1].id]?.contains("Проверки · test.sqlite · ждёт задачу «A»") == true &&
        agents.progress[cards[2].id]?.contains("результат задачи «A»") == true
    }
    hold.signal()
    try await until { !agents.busy }
    precondition(order == ["A start","A end","B start","B end"])
    precondition(store.board.cards[1].lastRunSucceeded == true && store.board.cards[2].lastRunSucceeded == false)
    precondition(store.board.cards[0].activity.contains { $0.label == "Ошибка проверок" && $0.text.contains("A failed") })
    precondition(store.board.cards[2].activity.last?.text.contains("Нет успешного результата") == true)
    print("PASS · Код B записан во время проверки A. Общая БД: \(order.joined(separator:" → ")). Зависимая карточка завершилась ошибкой A.")
}

@MainActor private func checkFolderVerification(blocked: Bool = false) async throws {
    let folder = ScratchDirectory.root.appendingPathComponent("Buro-folder-check-" + UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:folder) }
    let store = Workspace(directory:folder,seed:false)
    let project = Project(name:"Очередь папки",folder:folder.path)
    let card = plannedCard(in:project,title:"Правки с общей проверкой")
    store.change { $0.projects = [project]; $0.cards = [card] }
    let source = folder.appendingPathComponent("source.swift")
    let check = folder.appendingPathComponent("verified")
    let agents = Agents(isolation:{ _ in nil }) { job,_,_,prompt,writing,_ in
        if job.responseSchema == WritePlan.schema {
            return try testWritePlan(["source.swift"],check:check.path,kind:"folder")
        }
        precondition(writing && job.stageFiles == nil && job.responseSchema == WriteStageResult.schema)
        if prompt.contains("Этап общих проверок") {
            precondition(prompt.contains("Исходник изменён") && prompt.contains("Общая тестовая БД"))
            precondition(try! String(contentsOf:source,encoding:.utf8) == "Правки готовы")
            if blocked { return try stageResult("Недоступна графическая сессия",state:"blocked") }
            try Data().write(to:check,options:.withoutOverwriting)
            return try stageResult("Общая проверка выполнена")
        }
        precondition(prompt.contains("На этапе правок выполняй только точечные проверки"))
        precondition(!prompt.contains("Общая тестовая БД"))
        try Data("Правки готовы".utf8).write(to:source)
        return try stageResult("Исходник изменён")
    }
    agents.launch(card,command:"Внеси правки и запусти тесты",store:store)
    try await until { !agents.busy }
    let finished = store.board.cards[0]
    let launches = finished.activity.filter { $0.label == "Передано в CLI" }
    precondition(launches.count == 2 && launches[1].text.hasPrefix("Проверки · "))
    if blocked {
        precondition(finished.lastRunSucceeded == false && !FileManager.default.fileExists(atPath:check.path))
        precondition(try! String(contentsOf:source,encoding:.utf8) == "Правки готовы")
        precondition(finished.activity.last?.label == "Проверки заблокированы")
        precondition(finished.activity.last?.text.contains("Недоступна графическая сессия") == true)
        print("PASS · недоступная графическая сессия блокирует проверку, применённая правка сохранена")
        return
    }
    precondition(finished.lastRunSucceeded == true && FileManager.default.fileExists(atPath:check.path))
    precondition(finished.activity.last?.text == "Исходник изменён\n\nОбщая проверка выполнена")
    print("PASS · При записи через очередь папки общая проверка запускается один раз после правок.")
}

@MainActor private func checkLegacyDependencies() async throws {
    let folder = ScratchDirectory.root.appendingPathComponent("Buro-legacy-dependencies-" + UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:folder) }
    let store = Workspace(directory:folder,seed:false)
    let project = Project(name:"Проверка старых результатов",folder:folder.path)
    let dependent = plannedCard(in:project,title:"Зависимая задача")
    var predecessor = Card(project:project.id,area:project.areas[1].id,title:"Старая задача",stage:.review)
    let launch = [Activity(label:"Поручение",text:"Подготовь результат"),
                  Activity(label:"Запуск",text:"Codex"), Activity(label:"Передано в CLI",text:"Codex")]
    let reply = Activity(label:"Codex",text:"СОХРАНЁННЫЙ_РЕЗУЛЬТАТ",runID:UUID())
    let cases = [([reply],true),
                 ([reply] + launch,false),
                 ([Activity(label:"Codex",text:"Какой вариант выбрать?",role:"Вопрос")],false),
                 ([Activity(label:"Ошибка запуска",text:"Первый исполнитель завершился ошибкой"),reply],false)]
    let command = "Продолжи с результатом зависимости"
    for (events,expected) in cases {
        predecessor.activity = launch + events
        store.change { $0.projects = [project]; $0.cards = [predecessor,dependent] }
        let dependencyID = predecessor.id
        let agents = Agents(isolation:{ _ in nil }) { job,_,_,prompt,_,_ in
            if job.responseSchema == WritePlan.schema {
                return try testWritePlan(["dependent.swift"],dependencies:[dependencyID])
            }
            precondition(expected && prompt.contains(reply.text))
            return try stageResult("Зависимая работа завершена")
        }
        agents.launch(dependent,command:command,store:store)
        try await until { !agents.busy }
        let card = store.board.cards[1]
        precondition(card.lastRunSucceeded == expected)
        if !expected {
            precondition(card.draft == command && card.activity.last?.text.contains(predecessor.title) == true)
        }
    }
    print("PASS · Старый результат на проверке передаётся зависимой задаче. Запуск без результата, вопрос и ошибка сохраняют поручение в черновике.")
}

@MainActor
private func checkAutomaticWriteQueue() async throws {
    let folder = ScratchDirectory.root.appendingPathComponent("buro-automatic-queue-" + UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:folder) }
    let store = Workspace(directory:folder,seed:false)
    var first = Project(name:"Проект 1",folder:folder.appendingPathComponent("one").path)
    var second = Project(name:"Проект 2",folder:folder.appendingPathComponent("two").path)
    for url in [first.folder, second.folder] {
        try FileManager.default.createDirectory(atPath:url,withIntermediateDirectories:true)
    }
    first.areas[1].setApprovalPolicy(.automatic,for:.codex)
    second.areas[1].setApprovalPolicy(.automatic,for:.codex)
    var writer = Card(project:first.id,area:first.areas[1].id,title:"Текущая запись")
    var same = Card(project:first.id,area:first.areas[1].id,title:"Ожидающая запись")
    var other = Card(project:second.id,area:second.areas[1].id,title:"Независимый проект")
    writer.setFileAccess(.workspace,for:.codex)
    same.setFileAccess(.workspace,for:.codex)
    other.setFileAccess(.workspace,for:.codex)
    var question = Card(project:first.id,area:first.areas[1].id,title:"Вопрос по ходу записи")
    question.setFileAccess(.readOnly,for:.codex)
    let readOnly = Card(project:first.id,area:first.areas[1].id,title:"Режим чтения")
    let remoteOrder = Card(project:first.id,area:first.areas[1].id,title:"Изменить заказ через API")
    store.change { $0.projects = [first,second]; $0.cards = [writer,same,other,question,readOnly,remoteOrder] }
    let release = DispatchSemaphore(value:0)
    let agents = Agents(isolation:{ _ in preconditionFailure("Для этого набора планов изоляция файлов не нужна.") }) { job,_,_,prompt,writing,progress in
        let isRemoteOrder = prompt.contains("EXTERNAL_ORDER_UPDATE")
        if job.responseSchema == WritePlan.schema {
            precondition(isRemoteOrder && !writing && job.access?.approvals == .never)
            precondition(prompt.contains("Запись через API или другую внешнюю систему без локальных правок относится к read"))
            return try testWritePlan([],kind:"read")
        }
        precondition(job.access?.approvals == .automatic)
        if isRemoteOrder {
            precondition(!writing && job.access?.sandbox == .readOnly && job.stageFiles == nil)
            precondition(prompt.contains("включая явно поручённые действия во внешних системах"))
            return "Внешний заказ обновлён"
        }
        if prompt.contains("READ_QUESTION") || prompt.contains("EXPLICIT_READ") {
            precondition(!writing && job.access?.sandbox == .readOnly)
            return "Ответ без правок"
        }
        precondition(writing && job.access?.sandbox == .workspace)
        if prompt.contains("HOLD_WRITE") {
            progress("Пишет в первом проекте")
            guard release.wait(timeout:.now()+8) == .success else { throw BuroError("Таймер первой записи") }
        }
        return "Сделано"
    }
    agents.launch(writer,command:"HOLD_WRITE",store:store)
    for _ in 0..<100 where agents.progress[writer.id]?.contains("Пишет в первом проекте") != true {
        try await Task.sleep(for:.milliseconds(20))
    }
    precondition(agents.progress[writer.id]?.contains("Пишет в первом проекте") == true)
    agents.launch(same,command:"SAME_PROJECT",store:store)
    agents.launch(other,command:"OTHER_PROJECT",store:store)
    agents.launch(question,command:"READ_QUESTION",store:store)
    agents.launch(readOnly,command:"EXPLICIT_READ",writing:false,store:store)
    agents.launch(remoteOrder,command:"EXTERNAL_ORDER_UPDATE",store:store)
    for _ in 0..<100 where ![2,3,4,5].allSatisfy({ store.board.cards[$0].stage == .review }) {
        try await Task.sleep(for:.milliseconds(20))
    }
    precondition([2,3,4,5].allSatisfy { store.board.cards[$0].stage == .review })
    precondition(store.board.cards[5].lastRunSucceeded == true && store.board.cards[5].activity.last?.text == "Внешний заказ обновлён")
    precondition(agents.stage(for:store.board.cards[1]) == .queued)
    precondition(agents.progress[same.id]?.contains(writer.title) == true)
    release.signal()
    for _ in 0..<100 where agents.busy { try await Task.sleep(for:.milliseconds(20)) }
    precondition(!agents.busy && store.board.cards[1].stage == .review)
    print("PASS · внешний заказ выполняется при занятой папке, автоподтверждение сохраняется, локальная запись показывает блокирующую задачу")
}

@MainActor func checkLiveRounds(in directory:URL, first:Engine) async throws {
    let store = Workspace(directory:directory,seed:false)
    let project = Project(name:"Проверка настройки",folder:directory.path)
    var card = Card(project:project.id,area:project.areas[0].id,title:"Сложение",engine:first,team:.rounds,rounds:2)
    card.setEffort(.low,for:.codex)
    card.setEffort(.low,for:.claude)
    store.change { $0.projects = [project]; $0.cards = [card] }
    let agents = Agents()
    agents.launch(card,command:"Сколько будет два плюс два? Ответ владельцу должен состоять из одной цифры. Данных достаточно, инструменты для этой задачи не нужны.",writing:false,store:store)
    let deadline = Date().addingTimeInterval(110)
    while agents.busy && Date() < deadline { try await Task.sleep(for:.milliseconds(100)) }
    if agents.busy { agents.stop(card.id); throw BuroError("Истекло время проверки CLI") }
    let history = store.board.cards[0].activity
    if let error = history.last(where:{ $0.label == "Ошибка запуска" }) { throw BuroError(error.text) }
    let replies = history.filter { Engine(rawValue:$0.label) != nil }
    guard replies.count == 1, replies[0].label == first.other.rawValue, replies[0].role == "Итог",
          replies[0].text == "4", history.allSatisfy({ $0.sentPrompt == nil }) else { throw BuroError("Ожидался единственный итог со значением 4.") }
    print("PASS · " + first.rawValue + " → " + first.other.rawValue + " · общий итог 4")
}
