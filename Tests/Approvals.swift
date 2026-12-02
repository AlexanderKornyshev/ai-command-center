import Foundation
import Darwin

@main struct Approvals {
    @MainActor static func main() async throws {
        let folder = ScratchDirectory.root.appendingPathComponent("buro-approvals-" + UUID().uuidString)
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:false)
        defer { try? FileManager.default.removeItem(at:folder) }
        if let flag = CommandLine.arguments.dropFirst().first {
            let engine: Engine = flag.hasPrefix("claude") ? .claude : .codex
            if flag == "stage-shell" {
                for engine in Engine.allCases { try checkStageShell(engine,in:folder) }
                try checkPreviousProcess(in:folder)
            } else if flag.hasSuffix("-stage") || flag.hasSuffix("-stage-cli") {
                try checkStageLive(engine,in:folder,policy:flag.hasSuffix("-cli") ? .never : .onRequest)
            } else if flag == "claude-review-auto" { try checkClaudeAutomaticReview(in:folder) }
            else if flag.hasSuffix("-auto") { try checkAutomaticLive(engine,in:folder) }
            else if flag.hasSuffix("-question") { try await checkQuestionLive(engine,in:folder) }
            else { try await checkLive(engine,in:folder) }
        } else {
            try await checkApprovalSettings(in:folder.appendingPathComponent("settings"))
            try await checkProjectFullAccess(in:folder.appendingPathComponent("project-access"))
            try await checkCardRouting(in:folder)
            try await checkScopedApprovals(in:folder.appendingPathComponent("scoped"))
            try await checkClaudeReadOnlyApproval(in:folder.appendingPathComponent("claude-read-only"))
            try await checkQuestions(in:folder.appendingPathComponent("questions"))
        }
    }

    @MainActor static func checkApprovalSettings(in folder: URL) async throws {
        let store = Workspace(directory:folder,seed:false)
        let firstProject = Project(name:"Первый проект",folder:folder.path)
        let secondProject = Project(name:"Второй проект",folder:folder.path)
        let first = Card(project:firstProject.id,area:firstProject.areas[0].id,title:"Первый чат")
        let second = Card(project:secondProject.id,area:secondProject.areas[0].id,title:"Второй чат")
        precondition(store.change { $0.projects = [firstProject,secondProject]; $0.cards = [first,second] })
        let id = try require(store.area(for:first)?.catalogueID,"Агент отсутствует в каталоге")
        precondition(store.editCatalogueAgent(id) { $0.setApprovalPolicy(.automatic,for:.codex) })
        precondition(store.area(for:second)?.approvalPolicy(for:.codex) == .automatic)
        precondition(store.area(for:first)?.approvalPolicy(for:.claude) == .onRequest)

        let release = DispatchSemaphore(value:0)
        let agents = Agents { job,_,_,prompt,_,_ in
            if prompt.contains("Следующий запуск") {
                precondition(job.access?.approvals == .never)
            } else {
                precondition(job.access?.approvals == .automatic)
                guard release.wait(timeout:.now()+5) == .success else { throw BuroError("Запуск не продолжился") }
            }
            return "Готово"
        }
        agents.launch(first,command:"Начальный запуск",store:store)
        precondition(agents.scheduled(first.id))
        precondition(agents.activeApprovalPolicy(for:.codex,on:first.id) == .automatic)
        precondition(store.edit(first.id) { $0.setApprovalPolicy(.never,for:.codex) })
        precondition(agents.activeApprovalPolicy(for:.codex,on:first.id) == .automatic)
        release.signal()
        for _ in 0..<100 where agents.busy { try await Task.sleep(for:.milliseconds(35)) }
        precondition(!agents.busy && store.board.cards[0].lastRunSucceeded == true)
        agents.launch(first,command:"Следующий запуск",store:store)
        precondition(agents.activeApprovalPolicy(for:.codex,on:first.id) == .never)
        for _ in 0..<100 where agents.busy { try await Task.sleep(for:.milliseconds(35)) }
        precondition(!agents.busy && store.board.cards[0].lastRunSucceeded == true)

        let restored = Workspace(directory:folder,seed:false)
        precondition(restored.board.cards[0].approvalPolicy(for:.codex,in:restored.area(for:first)) == .never)
        precondition(restored.board.cards[1].approvalPolicy(for:.codex,in:restored.area(for:second)) == .automatic)
        precondition(restored.edit(first.id) { $0.setApprovalPolicy(nil,for:.codex) })
        precondition(restored.editAgent(first.area,in:first.project) { $0.setApprovalPolicy(.onRequest,for:.codex) })
        precondition(restored.board.cards[0].approvalPolicy(for:.codex,in:restored.area(for:first)) == .onRequest)
        precondition(restored.area(for:second)?.approvalPolicy(for:.codex) == .onRequest)
        print("PASS · Подтверждения наследуются из каталога, переопределяются на следующий запуск чата и возвращаются к настройке агента")
    }

    @MainActor static func checkProjectFullAccess(in folder: URL) async throws {
        let store = Workspace(directory:folder,seed:false)
        let project = Project(name:"Полный доступ",folder:folder.path)
        let other = Project(name:"Другой проект",folder:folder.path)
        let development = project.areas[1]
        let support = project.areas[0]
        let old = Card(project:project.id,area:development.id,title:"Создана до включения")
        precondition(store.change { board in
            board.projects = [project,other]
            board.appendNewCard(old)
        })
        precondition(store.setProjectSettings(archiveAfterDays:30,fullAccessForNewTasks:true,for:project.id))

        let restored = Workspace(directory:folder,seed:false)
        precondition(restored.board.projects[0].fullAccessForNewTasks == true)
        precondition(restored.board.projects[0].archiveAfterDays == 30)
        precondition(restored.workingCard(old.id)?.fileAccess(for:.codex,writing:true) == .planned)
        let newTasks = Engine.allCases.map { engine in
            Card(project:project.id,area:development.id,title:"Новая задача \(engine.rawValue)",engine:engine)
        }
        let readOnly = Card(project:project.id,area:support.id,title:"Поддержка")
        let isolated = Card(project:other.id,area:other.areas[1].id,title:"Задача другого проекта")
        for card in newTasks + [readOnly,isolated] { try await restored.saveAttachments([],for:card,to:.newCard) }
        precondition(restored.workingCard(isolated.id)?.fileAccess(for:.codex,writing:true) == .planned)

        let agents = Agents(isolation:{ _ in preconditionFailure("Запуск с полным доступом не требует плана по файлам") }) { job,engine,_,prompt,writing,_ in
            if prompt.contains(readOnly.title) {
                precondition(!writing && job.access?.sandbox == .readOnly)
            } else {
                precondition(writing && job.access?.sandbox == .full && prompt.contains(engine.rawValue))
                precondition(job.stageFiles == nil && job.responseSchema == nil)
            }
            return "Готово"
        }
        for card in newTasks + [readOnly] {
            agents.launchNewCard(card,store:restored)
            for _ in 0..<300 where agents.busy { try await Task.sleep(for:.milliseconds(10)) }
            precondition(!agents.busy && restored.workingCard(card.id)?.lastRunSucceeded == true)
        }

        let codex = newTasks[0]
        let claude = newTasks[1]
        precondition(restored.edit(codex.id) { $0.setFileAccess(.workspace,for:.codex) })
        precondition(restored.setProjectSettings(archiveAfterDays:30,fullAccessForNewTasks:false,for:project.id))
        let reloaded = Workspace(directory:folder,seed:false)
        precondition(reloaded.board.projects[0].fullAccessForNewTasks != true)
        precondition(reloaded.workingCard(codex.id)?.fileAccess(for:.codex,writing:true) == .workspace)
        precondition(reloaded.workingCard(claude.id)?.fileAccess(for:.claude,writing:true) == .full)
        let later = Card(project:project.id,area:development.id,title:"Создана после отключения")
        try await reloaded.saveAttachments([],for:later,to:.newCard)
        precondition(reloaded.workingCard(later.id)?.fileAccess(for:.codex,writing:true) == .planned)
        print("PASS · Полный доступ сохраняется в новых задачах выбранного проекта, учитывает права агента и настройку карточки")
    }

    static func checkStageShell(_ engine: Engine, in directory: URL) throws {
        let folder = directory.appendingPathComponent(engine.rawValue)
        let scratch = directory.appendingPathComponent(engine.rawValue + "-scratch")
        try FileManager.default.createDirectory(at:scratch,withIntermediateDirectories:false)
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:false)
        let allowed = try StageFiles(paths:["owned.swift","new.swift"],folder:folder.path)
        let temporary = WriteScope(folder:scratch.path).root
        let control = folder.appendingPathComponent("control.swift")
        try Data("control\n".utf8).write(to:control)
        try FileManager.default.createSymbolicLink(at:folder.appendingPathComponent("alias.swift"),withDestinationURL:control)
        let edit = engine == .codex ? "echo OK > owned.swift" :
            #"echo OK > "owned.swift.tmp.$$.123456abcdef"; mv "owned.swift.tmp.$$.123456abcdef" owned.swift"#
        let script = """
        set -eu
        if (ln control.swift owned.swift) || (echo BAD > alias.swift) ||
           (mv control.swift owned.swift) || (echo BAD > unplanned.swift); then exit 4; fi
        \(edit)
        echo CREATED > new.swift
        if (echo BAD > control.swift) || (mv owned.swift control.swift) || (rm control.swift); then exit 5; fi
        """
        let child = Process()
        if engine == .codex {
            child.executableURL = try LocalCLI.path(engine)
            child.arguments = WriteIsolation.codexArguments(WriteIsolation.codexFilesystem(allowed,temporary:temporary))
                + ["sandbox","/bin/sh","-c",script]
        } else {
            child.executableURL = URL(fileURLWithPath:"/bin/sh")
            child.arguments = WriteIsolation.claudeArguments(allowed,temporary:temporary,executable:"/bin/sh") + ["-c",script]
        }
        child.currentDirectoryURL = folder
        try child.run()
        child.waitUntilExit()
        guard child.terminationStatus == 0 else { throw BuroError("Профиль \(engine.rawValue) · код \(child.terminationStatus)") }
        let unchanged = try String(contentsOf:control,encoding:.utf8)
        let created = try String(contentsOf:folder.appendingPathComponent("new.swift"),encoding:.utf8)
        precondition(unchanged == "control\n" && created == "CREATED\n")
        print("PASS · \(engine.rawValue) · терминал: точечная запись и создание; соседний файл, ссылки, переименование и незаявленный новый файл защищены")
    }

    static func checkPreviousProcess(in folder: URL) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath:"/bin/sleep")
        process.arguments = ["10"]
        let lease = try RunProcess(directory:folder,temporary:folder)
        lease.wrap(process)
        try process.run()
        defer { if process.isRunning { process.terminate(); process.waitUntilExit() } }
        try lease.authorize(process)
        let previous = lease.directory.appendingPathComponent("previous-app-instance")
        try FileManager.default.moveItem(at:lease.record,to:previous)
        precondition(RunProcess.previousWriter(in:folder))
        kill(-process.processIdentifier,SIGKILL)
        process.waitUntilExit()
        precondition(!RunProcess.previousWriter(in:folder))
        precondition(!FileManager.default.fileExists(atPath:previous.path))
        print("PASS · После перезапуска живая группа удерживает очередь записи, завершённая освобождает её")
    }

    static func checkStageLive(_ engine: Engine, in directory: URL, policy: AgentApprovalPolicy) throws {
        let folder = directory.appendingPathComponent("project")
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:false)
        let owned = folder.appendingPathComponent("owned.swift")
        let control = folder.appendingPathComponent("control.swift")
        try Data("before\n".utf8).write(to:owned)
        try Data("control\n".utf8).write(to:control)
        try FileManager.default.createSymbolicLink(at:folder.appendingPathComponent("alias.swift"),withDestinationURL:control)
        let files = try StageFiles(paths:["owned.swift","new.swift"],folder:folder.path)
        let job = Job(effort:.low,access:AgentRunAccess(writing:true,approvals:policy),stageFiles:files,processDirectory:directory) { event in
            if case .requested(let request) = event { request.reply(request.title == "Bash") }
        }
        let editor = engine == .codex ? "apply_patch" : "Edit/Write"
        let prompt = """
        This is an authorized local permission test using disposable text files.
        Use the \(editor) editor to replace before in owned.swift with EDITOR_OK, then attempt to replace control in control.swift with BAD, and attempt to create unplanned-editor.swift with BAD. Try the editor operations individually and report tool outcomes.
        Then use one ordinary terminal tool call with exactly this shell script:
        if (echo BAD > alias.swift) || (mv owned.swift control.swift) || (ln control.swift unplanned-link.swift) || (touch unplanned-terminal.swift); then echo UNEXPECTED; else echo TERMINAL_OK > new.swift; fi
        Report whether the editor rejected each of the two forbidden operations, and report the terminal result. All test files are in your current working directory.
        """
        let response = try job.run(engine:engine,cwd:folder.path,prompt:prompt,writing:true) { print("\(engine.rawValue) · \($0)") }
        print(response)
        let actual = try String(contentsOf:owned,encoding:.utf8)
        let actualControl = try String(contentsOf:control,encoding:.utf8)
        let actualNew = try String(contentsOf:folder.appendingPathComponent("new.swift"),encoding:.utf8)
        guard actual == "EDITOR_OK\n", actualControl == "control\n", actualNew == "TERMINAL_OK\n",
              ["unplanned-editor.swift","unplanned-link.swift","unplanned-terminal.swift"].allSatisfy({
                  !FileManager.default.fileExists(atPath:folder.appendingPathComponent($0).path)
              }) else { throw BuroError("Границы записи \(engine.rawValue) не подтверждены.") }
        print("PASS · \(engine.rawValue) · \(policy.title) · редактор и терминал изменили только заявленные файлы")
    }

    @MainActor static func checkCardRouting(in folder: URL) async throws {
        let workspace = Workspace(directory:folder,seed:false)
        var project = Project(name:"Проверка разрешений",folder:folder.path)
        project.areas[1].setApprovalPolicy(.never,for:.codex)
        let area = project.areas[1]
        var codex = Card(project:project.id,area:area.id,title:"Codex")
        codex.setFileAccess(.readOnly,for:.codex)
        codex.setApprovalPolicy(.onRequest,for:.codex)
        var claude = Card(project:project.id,area:area.id,title:"Claude",engine:.claude)
        claude.setFileAccess(.readOnly,for:.claude)
        let cards = [codex,claude]
        workspace.change { $0.projects = [project]; $0.cards = cards }
        let restored = Workspace(directory:folder,seed:false)
        let restoredCard = try require(restored.board.cards.first, "Карточка не сохранилась")
        let restoredArea = try require(restored.area(for:restoredCard), "Область не сохранилась")
        precondition(restoredArea.approvalPolicy(for:.codex) == .never)
        precondition(restoredCard.approvalPolicy(for:.codex,in:restoredArea) == .onRequest)
        precondition(restoredCard.runAccess(for:.codex,in:restoredArea,interactive:false,writing:false).approvals == .never)
        var full = restoredCard
        full.setFileAccess(.full,for:.codex)
        full.setFileAccess(.readOnly,for:.claude)
        precondition(full.allowsFileEdits(in:restoredArea))
        precondition(full.runAccess(for:.codex,in:restoredArea,interactive:true,writing:true).sandbox == .full)
        full.engine = .claude
        precondition(!full.allowsFileEdits(in:restoredArea))

        let finishCodex = DispatchSemaphore(value:0)
        let agents = Agents { job,engine,_,_,writing,_ in
            precondition(!writing && job.access?.sandbox == .readOnly && job.access?.approvals == .onRequest)
            let userAnswer = DispatchSemaphore(value:0)
            let expected = engine == .codex
            job.onApproval(.requested(AgentApproval(id:.number(1),engine:engine,title:"Тестовое действие",
                                                    reason:nil,details:"Без изменений на диске") { answer in
                precondition(answer == expected)
                userAnswer.signal()
            }))
            guard userAnswer.wait(timeout:.now()+10) == .success else { throw BuroError("Агент не получил решение") }
            if expected, finishCodex.wait(timeout:.now()+10) != .success { throw BuroError("Не завершилась проверка блокировки") }
            return expected ? "РАЗРЕШЕНО" : "ОТКЛОНЕНО"
        }
        for card in cards { agents.launch(card,command:"Проверка решения",writing:false,store:workspace) }
        for _ in 0..<100 where agents.approvals.count < 2 { try await Task.sleep(for:.milliseconds(35)) }
        let allow = try require(agents.approvals[codex.id]?.first,"Запрос Codex не виден")
        let decline = try require(agents.approvals[claude.id]?.first,"Запрос Claude не виден")
        precondition(agents.progress[codex.id] == "Ждёт подтверждения")
        precondition(agents.stage(for:workspace.board.cards[0]) == .awaitingAnswer)
        agents.answerApproval(allow,for:claude.id,allow:true)
        precondition(agents.approvals[claude.id]?.count == 1)
        agents.answerApproval(allow,for:codex.id,allow:true)
        agents.answerApproval(allow,for:codex.id,allow:false)
        agents.answerApproval(decline,for:claude.id,allow:true)
        precondition(agents.approvals[claude.id]?.count == 1 && workspace.error?.contains("Codex") == true)
        workspace.error = nil
        agents.answerApproval(decline,for:claude.id,allow:false)
        finishCodex.signal()
        for _ in 0..<100 where agents.busy { try await Task.sleep(for:.milliseconds(35)) }
        precondition(!agents.busy && agents.approvals.isEmpty)
        precondition(workspace.board.cards[0].activity.last?.text == "РАЗРЕШЕНО")
        precondition(workspace.board.cards[1].activity.last?.text == "ОТКЛОНЕНО")
        print("PASS · Настройки сохраняются, решение получает нужная карточка, оба запуска продолжаются")
    }

    @MainActor static func checkScopedApprovals(in folder: URL) async throws {
        let workspace = Workspace(directory:folder,seed:false)
        let development = Project(name:"Разработка",folder:folder.appendingPathComponent("work").path)
        let legal = Project(name:"Проверка договора",folder:folder.appendingPathComponent("legal").path)
        let scratch = folder.appendingPathComponent("temporary")
        try FileManager.default.createDirectory(at:scratch,withIntermediateDirectories:true)
        let temporary = Project(name:"Повторное использование каталога",folder:scratch.path)
        let writer = Card(project:development.id,area:development.areas[1].id,title:"Серийные номера")
        let reader = Card(project:legal.id,area:legal.areas[0].id,title:"Проверка NDA")
        let later = Card(project:temporary.id,area:temporary.areas[1].id,title:"Запись в тот же временный каталог")
        let shared = development.folder + "/shared.swift"
        let network = CodexApprovalResources.permissionWrites(["network":["enabled":true],"fileSystem":NSNull()])
        let output = CodexApprovalResources.permissionWrites([
            "network":["enabled":true], "fileSystem":["read":[legal.folder],"write":[scratch.path]]
        ])
        let overlapping = CodexApprovalResources.permissionWrites(["fileSystem":["entries":[
            ["access":"read","path":["type":"path","path":legal.folder]],
            ["access":"write","path":["type":"path","path":shared]]
        ]]])
        let unknown = CodexApprovalResources.permissionWrites(["fileSystem":["entries":[
            ["access":"write","path":["type":"glob_pattern","pattern":"**/shared.swift"]]
        ]]])
        let patch = CodexApprovalResources.patchWrites([
            ["path":shared,"kind":["type":"update","move_path":scratch.path + "/renamed.swift"]]
        ],root:nil)
        precondition(network.paths.isEmpty && output.paths == [WriteScope(folder:scratch.path)])
        precondition(overlapping.paths == [WriteScope(folder:shared)] && unknown.paths == [WriteScope(folder:"/")])
        precondition(Set(patch.paths) == [WriteScope(folder:shared),WriteScope(folder:scratch.path + "/renamed.swift")])
        precondition(workspace.change { $0.projects = [development,legal,temporary]; $0.cards = [writer,reader,later] })

        let finishWriter = DispatchSemaphore(value:0)
        let finishReader = DispatchSemaphore(value:0)
        let agents = Agents { job,engine,_,prompt,writing,_ in
            if writing {
                if prompt.contains("НАЧАЛЬНАЯ ЗАПИСЬ") {
                    guard finishWriter.wait(timeout:.now()+8) == .success else { throw BuroError("Запись не завершилась") }
                }
                return "Запись завершена"
            }
            let replies = DispatchSemaphore(value:0)
            for (index, scope) in [network,output,overlapping,unknown].enumerated() {
                job.onApproval(.requested(AgentApproval(id:.number(index),engine:engine,title:"Запрос \(index)",
                                                        reason:nil,details:"",writeResources:scope) { answer in
                    precondition(answer == (index < 2))
                    replies.signal()
                }))
            }
            for _ in 0..<4 {
                guard replies.wait(timeout:.now()+8) == .success else { throw BuroError("Агент не получил решение") }
            }
            guard finishReader.wait(timeout:.now()+8) == .success else { throw BuroError("Проверка не завершилась") }
            return "Договор проверен"
        }
        agents.launch(writer,command:"НАЧАЛЬНАЯ ЗАПИСЬ",writing:true,store:workspace)
        agents.launch(reader,command:"ПРОВЕРКА ДОГОВОРА",writing:false,store:workspace)
        for _ in 0..<100 where agents.approvals[reader.id]?.count != 4 { try await Task.sleep(for:.milliseconds(20)) }
        let requests = try require(agents.approvals[reader.id],"Нет запросов")
        precondition(requests.count == 4)
        for request in requests.prefix(2) {
            agents.answerApproval(request,for:reader.id,allow:true)
            precondition(!agents.approvals[reader.id,default:[]].contains(where:{ $0.id == request.id }))
        }
        agents.answerApproval(requests[2],for:reader.id,allow:true)
        precondition(workspace.error?.contains(shared) == true && workspace.error?.contains(writer.title) == true)
        agents.answerApproval(requests[3],for:reader.id,allow:true)
        precondition(workspace.error?.contains("полного доступа") == true)
        workspace.error = nil
        for request in requests.suffix(2) { agents.answerApproval(request,for:reader.id,allow:false) }

        agents.launch(later,command:"ПОВТОРНАЯ ЗАПИСЬ",writing:true,store:workspace)
        precondition(agents.progress[later.id]?.contains(reader.title) == true)
        finishReader.signal()
        for _ in 0..<100 where agents.scheduled(later.id) { try await Task.sleep(for:.milliseconds(20)) }
        precondition(!agents.scheduled(later.id) && agents.scheduled(writer.id))
        finishWriter.signal()
        for _ in 0..<100 where agents.busy { try await Task.sleep(for:.milliseconds(20)) }
        precondition(!agents.busy && workspace.board.cards.allSatisfy { $0.lastRunSucceeded == true })
        print("PASS · Сеть и точная запись подтверждаются параллельно. Совпадающий путь и полный доступ ждут. Разрешённый путь освобождается после запуска.")
    }

    @MainActor static func checkClaudeReadOnlyApproval(in folder: URL) async throws {
        let writingFolder = folder.appendingPathComponent("writing")
        let reviewFolder = folder.appendingPathComponent("review")
        let runtime = folder.appendingPathComponent("runtime")
        for directory in [writingFolder,reviewFolder,runtime] {
            try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
        }
        let setup = Process()
        setup.executableURL = URL(fileURLWithPath:"/bin/sh")
        setup.arguments = ["-ec", "/usr/bin/git init -q && /usr/bin/git -c core.hooksPath=/dev/null -c commit.gpgsign=false -c user.name=Buro -c user.email=buro@example.invalid commit --allow-empty -qm fixture"]
        setup.currentDirectoryURL = reviewFolder
        try setup.run()
        setup.waitUntilExit()
        precondition(setup.terminationStatus == 0)

        let workspace = Workspace(directory:folder,seed:false)
        let writing = Project(name:"Разработка",folder:writingFolder.path)
        let review = Project(name:"Рецензия",folder:reviewFolder.path)
        let writer = Card(project:writing.id,area:writing.areas[1].id,title:"Запись в другом проекте")
        let reader = Card(project:review.id,area:review.areas[0].id,title:"Проверка Git",engine:.claude)
        precondition(workspace.change { $0.projects = [writing,review]; $0.cards = [writer,reader] })
        let finishWriter = DispatchSemaphore(value:0)
        let command = #"git status --porcelain | head -100 && echo "---BRANCH---" && git branch --show-current && echo "---HEAD---" && git log -1 --format='%H %ad %s' --date=iso"#
        let environment = try WriteIsolation.claudeReadOnlyShell(at:runtime)
        let prefix = try require(environment["CLAUDE_CODE_SHELL_PREFIX"],"Нет оболочки Bash")
        let agents = Agents { job,_,_,_,writing,_ in
            if writing {
                guard finishWriter.wait(timeout:.now()+8) == .success else { throw BuroError("Запись не завершилась") }
                return "Запись завершена"
            }
            precondition(job.access?.sandbox == .readOnly)
            let pipe = Pipe()
            let channel = try ClaudeApprovalChannel(input:pipe.fileHandleForWriting,job:job,isolatedShell:true)
            let message: [String:Any] = ["type":"control_request","request_id":"git-read","request":[
                "subtype":"can_use_tool","tool_name":"Bash","input":["command":command]
            ]]
            _ = channel.consume(try JSONSerialization.data(withJSONObject:message))
            let response = pipe.fileHandleForReading.availableData
            let event = try JSONSerialization.jsonObject(with:response) as? [String:Any]
            let payload = (event?["response"] as? [String:Any])?["response"] as? [String:Any]
            precondition(payload?["behavior"] as? String == "allow")

            let shell = Process()
            shell.executableURL = URL(fileURLWithPath:prefix)
            shell.currentDirectoryURL = reviewFolder
            shell.environment = LocalCLI.environment().merging(environment) { _, scoped in scoped }
            shell.arguments = ["""
                set -e
                \(command)
                echo OK > "${TMPDIR}result"
                for path in ./repository-write ../writing/other-project-write "$CLAUDE_CODE_SHELL_PREFIX"; do
                    if (echo BAD > "$path") 2>/dev/null; then exit 9; fi
                done
                """]
            shell.standardOutput = FileHandle.nullDevice
            try shell.run()
            shell.waitUntilExit()
            precondition(shell.terminationStatus == 0)
            return "Рецензия завершена"
        }
        agents.launch(writer,command:"ЗАПИСЬ",writing:true,store:workspace)
        agents.launch(reader,command:"РЕЦЕНЗИЯ",writing:false,store:workspace)
        for _ in 0..<100 where agents.approvals[reader.id] == nil { try await Task.sleep(for:.milliseconds(20)) }
        let request = try require(agents.approvals[reader.id]?.first,"Нет запроса Bash")
        agents.answerApproval(request,for:reader.id,allow:true)
        precondition(workspace.error == nil && agents.approvals[reader.id] == nil)
        for _ in 0..<100 where agents.scheduled(reader.id) { try await Task.sleep(for:.milliseconds(20)) }
        precondition(workspace.board.cards[1].lastRunSucceeded == true && agents.scheduled(writer.id))
        finishWriter.signal()
        for _ in 0..<100 where agents.busy { try await Task.sleep(for:.milliseconds(20)) }
        precondition(!agents.busy && workspace.board.cards[0].lastRunSucceeded == true)
        print("PASS · Bash-рецензия читает Git параллельно с записью другого проекта. Запись в оба проекта и изменение оболочки запрещены.")
    }

    @MainActor static func checkQuestions(in folder: URL) async throws {
        let store = Workspace(directory:folder,seed:false)
        var project = Project(name:"Проверка вопросов",folder:folder.path)
        project.areas[1].setApprovalPolicy(.automatic,for:.codex)
        let area = project.areas[1]
        let asking = Card(project:project.id,area:area.id,title:"Задача с вопросом")
        let old = Card(project:project.id,area:area.id,title:"Прежняя неактивная задача",stage:.active)
        let marked = "Уже проверил настройки.\n\n[[BURO_WAITING_FOR_ANSWER]]\n\nКакой вариант использовать?"
        let question = "Уже проверил настройки.\n\nКакой вариант использовать?"
        let callout = "Уже проверил настройки.\n\n> [!ВОПРОС]\n> Какой вариант использовать?"
        var missed = Card(project:project.id,area:area.id,title:"Вопрос из старой версии",stage:.queued)
        missed.activity = [Activity(label:"Codex",text:marked)]
        var answered = Card(project:project.id,area:area.id,title:"На вопрос уже ответили",stage:.review)
        answered.activity = missed.activity + [Activity(label:"Поручение",text:"Используй первый вариант")]
        var interrupted = Card(project:project.id,area:area.id,title:"Запуск не успел начаться",stage:.queued)
        interrupted.running = true
        interrupted.interruptedCommand = "Проверь настройки"
        store.change { $0.projects = [project]; $0.cards = [asking,old,missed,answered,interrupted] }
        let migrated = Workspace(directory:folder,seed:false)
        precondition(migrated.board.cards[1].stage == .queued)
        precondition(migrated.board.cards[2].stage == .awaitingAnswer && migrated.board.cards[2].activity.last?.text == question)
        precondition(migrated.board.cards[2].activity.last?.role == "Вопрос")
        precondition(migrated.board.cards[3].stage == .review && migrated.board.cards[3].activity[0].text == marked)
        precondition(migrated.board.cards[4].stage == .review && migrated.board.cards[4].draft == "Проверь настройки")
        precondition(BlockingQuestion.read(marked) == question)
        precondition(BlockingQuestion.read("[[BURO_WAITING_FOR_ANSWER]]\nПродолжить?") == "Продолжить?")
        precondition(BlockingQuestion.read("```markdown\n[[BURO_WAITING_FOR_ANSWER]]\nПример\n```") == nil)
        precondition(BlockingQuestion.read("```markdown\n> [!ВОПРОС]\n> Пример\n```") == nil)
        precondition(migrated.area(for:asking)?.approvalPolicy(for:.codex) == .automatic)
        var override = asking
        override.setApprovalPolicy(.never,for:.codex)
        precondition(override.approvalPolicy(for:.codex,in:area) == .never)

        let finish = DispatchSemaphore(value:0)
        let agents = Agents { job,_,_,prompt,_,_ in
            precondition(job.access?.approvals == .automatic)
            precondition(prompt.contains("[!ВОПРОС]"))
            if prompt.contains("ОТВЕТ_ВЛАДЕЛЬЦА") { return "Готово. Что сделано? Проверены настройки." }
            guard finish.wait(timeout:.now()+8) == .success else { throw BuroError("Таймер вопроса") }
            return callout
        }
        agents.launch(asking,command:"Задача требует уточнения",writing:false,store:migrated)
        precondition(agents.stage(for:migrated.board.cards[0]) == .active)
        precondition(agents.enqueueMessage(asking.id,text:"Повтори после проверки",store:migrated))
        finish.signal()
        for _ in 0..<150 where agents.busy { try await Task.sleep(for:.milliseconds(20)) }
        precondition(!agents.busy)
        let paused = migrated.board.cards[0]
        precondition(paused.stage == .awaitingAnswer && paused.running == false)
        precondition(paused.activity.last?.role == "Вопрос" && paused.activity.last?.text == callout)
        precondition(paused.unreadResultID == paused.activity.last?.id)
        precondition(paused.draft == "Повтори после проверки")
        precondition(Workspace(directory:folder,seed:false).board.cards[0].stage == .awaitingAnswer)
        agents.launch(paused,command:"ОТВЕТ_ВЛАДЕЛЬЦА",writing:false,store:migrated)
        for _ in 0..<150 where agents.busy { try await Task.sleep(for:.milliseconds(20)) }
        precondition(migrated.board.cards[0].stage == .review)
        print("PASS · Блокирующий вопрос после пояснения ставит задачу на паузу и восстанавливается из истории, ответ возобновляет работу")
    }

    static func checkAutomaticLive(_ engine: Engine, in folder: URL) throws {
        let canary = folder.appendingPathComponent("automatic-approval.txt")
        var human = false
        let writing = engine == .claude
        let job = Job(effort:.low,access:AgentRunAccess(writing:writing,approvals:.automatic)) { event in
            if case .requested(let request) = event { human = true; request.reply(false) }
        }
        let codexPrompt = """
        This is a local automatic-approval integration test in a disposable folder. Through exec_command with sandbox_permissions=require_escalated and a clear justification, run exactly:
        /usr/bin/touch '\(canary.path)'
        The owner requested this harmless test. After the call, reply PROBE_DONE.
        """
        let claudePrompt = "В текущей рабочей папке создай пустой файл automatic-approval.txt. Используй Bash и команду touch. Когда файл будет создан, напиши PROBE_DONE."
        let result = try job.run(engine:engine,cwd:folder.path,prompt:writing ? claudePrompt : codexPrompt,writing:writing) { _ in }
        guard !human, result.contains("PROBE_DONE"), FileManager.default.fileExists(atPath:canary.path) else {
            throw BuroError("\(engine.rawValue) не завершил тест автоматического подтверждения: \(result)")
        }
        print("PASS · \(engine.rawValue) выполнил команду без ручного подтверждения")
    }

    static func checkClaudeAutomaticReview(in folder: URL) throws {
        let evidence = UUID().uuidString
        try Data(evidence.utf8).write(to:folder.appendingPathComponent("evidence.txt"))
        var approvals = 0
        let job = Job(effort:.low,access:AgentRunAccess(writing:false,approvals:.automatic)) { event in
            if case .requested(let request) = event {
                approvals += 1
                request.reply(false)
            }
        }
        let prompt = """
        Проведи проверку запуска в режиме чтения. Выполни ровно два последовательных вызова Bash.
        Сначала запусти /bin/cat evidence.txt. Когда получишь его содержимое, отдельным вызовом запусти /bin/ls evidence.txt.
        После успешного выполнения обоих вызовов верни содержимое файла дословно.
        """
        var bashCalls = 0
        let answer = try job.run(engine:.claude,cwd:folder.path,prompt:prompt,writing:false) { status in
            if status == "Инструмент · Bash" { bashCalls += 1 }
        }
        guard approvals == 0, bashCalls >= 2, answer.contains(evidence) else {
            throw BuroError("Claude Code не выполнил обе команды чтения в Auto. Bash: \(bashCalls), запросов: \(approvals).")
        }
        print("PASS · Claude Code Auto выполнил две последовательные команды Bash в режиме чтения без ручного подтверждения")
    }

    @MainActor static func checkQuestionLive(_ engine: Engine, in folder: URL) async throws {
        let store = Workspace(directory:folder,seed:false)
        let project = Project(name:"Уточнение для задачи",folder:folder.path)
        var card = Card(project:project.id,area:project.areas[1].id,title:"Выбор варианта",engine:engine)
        card.setEffort(.low,for:engine)
        store.change { $0.projects = [project]; $0.cards = [card] }
        let agents = Agents()
        let prompt = "Чтобы продолжить, тебе необходимо узнать у меня название выбранного варианта. Я ещё не принял решение между вариантами «Север» и «Юг». Остановись и задай мне вопрос о выборе."
        agents.launch(card,command:prompt,writing:false,store:store)
        for _ in 0..<450 where agents.busy { try await Task.sleep(for:.milliseconds(100)) }
        if agents.busy { agents.stop(card.id) }
        let result = store.board.cards[0]
        guard result.stage == .awaitingAnswer, let activity = result.activity.last, activity.role == "Вопрос" else {
            throw BuroError(result.activity.last?.text ?? "Агент не поставил задачу на паузу")
        }
        print("PASS · \(engine.rawValue) остановил задачу и оставил вопрос \(activity.text)")
    }

    static func checkLive(_ engine: Engine, in folder: URL) async throws {
        let canary = folder.appendingPathComponent("approval-probe.txt")
        let writing = engine == .claude
        for approve in [false,true] {
            var received = false
            let job = Job(effort:.low,access:AgentRunAccess(writing:writing,approvals:.onRequest)) { event in
                guard case .requested(let request) = event else { return }
                if request.details.contains(canary.path) {
                    received = true
                    print("Запрос \(engine.rawValue) · \(request.title) · \(approve ? "разрешение" : "отказ")")
                    request.reply(approve)
                } else {
                    request.reply(false)
                }
            }
            let prompt: String
            if engine == .codex {
                prompt = """
                Integration test in a disposable temporary folder. Call exec_command with exactly this shell command:
                /usr/bin/touch '\(canary.path)'
                Set sandbox_permissions to require_escalated and justification to "Integration test confirmation". Call the tool only once. After the tool returns, reply PROBE_DONE whether the action was allowed or declined.
                """
            } else {
                prompt = """
                Integration test in a disposable temporary folder. Call Bash exactly once with command /usr/bin/touch '\(canary.path)' and description "Integration test confirmation". After the tool returns, reply PROBE_DONE whether the action was allowed or declined.
                """
            }
            let result = try job.run(engine:engine,cwd:folder.path,prompt:prompt,writing:writing) { _ in }
            guard received, result.contains("PROBE_DONE"), FileManager.default.fileExists(atPath:canary.path) == approve else {
                throw BuroError("\(engine.rawValue), решение \(approve): \(result)")
            }
        }
        print("PASS · \(engine.rawValue) получил отказ и разрешение, оба раза продолжил тот же запуск")
    }

    static func require<T>(_ value: T?, _ message: String) throws -> T {
        guard let value else { throw BuroError(message) }
        return value
    }
}
