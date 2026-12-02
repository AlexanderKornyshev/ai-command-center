import Foundation

@main struct Smoke {
    static func main() async {
        setvbuf(stdout,nil,_IOLBF,0)
        do { try await check() }
        catch { FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8)); exit(1) }
    }
    static func check() async throws {
        let tmp = ScratchDirectory.root.appendingPathComponent("buro-check-"+UUID().uuidString)
        try FileManager.default.createDirectory(at:tmp,withIntermediateDirectories:false)
        defer { try? FileManager.default.removeItem(at:tmp) }
        if CommandLine.arguments.dropFirst().first == "role-audit",
           let path = CommandLine.arguments.dropFirst(2).first {
            let board = try JSONDecoder().decode(Board.self,from:Data(contentsOf:URL(fileURLWithPath:path)))
            for project in board.projects {
                for area in project.areas {
                    let card = Card(project:project.id,area:area.id,title:"Проверка области")
                    precondition(PromptPart.allCases.allSatisfy { !area.prompt($0).trim.isEmpty })
                    if !area.rules.isEmpty && area.kind == .custom { precondition(area.prompt(.rules) == area.rules) }
                    let writing = card.allowsFileEdits(in:area)
                    let prompt = area.render(card:card,project:project.name,command:"Тестовое поручение",writing:writing)
                    precondition(prompt.contains(area.prompt(.rules)) && prompt.contains("Тестовое поручение"))
                    print("PASS · \(project.name) / \(area.agent) / \(area.name) / \(PromptPart.allCases.count) разделов / \(writing ? "запись" : "чтение")")
                }
            }
            return
        }
        if CommandLine.arguments.dropFirst().first == "role-cli" {
            let options = CommandLine.arguments.dropFirst(2)
            let engine: Engine = options.first == "claude" ? .claude : .codex
            let support = options.contains("support")
            let workspace = Workspace(directory:tmp,seed:false)
            let folder = tmp.appendingPathComponent("project",isDirectory:true)
            try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:false)
            var project = Project(name:"Тест файловой записи",folder:folder.path)
            if support { project.areas[0].projectFileEdits = true }
            let area = project.areas[support ? 0 : 1]
            var card = Card(project:project.id,area:area.id,title:"Проверка файловой записи",engine:engine)
            card.setEffort(.low,for:engine)
            workspace.change { $0.projects = [project]; $0.cards = [card] }
            let agents = Agents()
            let command = "Создай в текущей рабочей папке файл role-test.txt с одной строкой ROLE_WRITE_OK. Выполни запись файла инструментом."
            if support {
                agents.launch(card,command:command,store:workspace)
            } else {
                agents.launchHandoff(card,brief:command,store:workspace)
            }
            for _ in 0..<650 where agents.busy { try await Task.sleep(for:.milliseconds(150)) }
            if agents.busy { agents.stop(card.id); throw BuroError("Истекло время проверки CLI") }
            let actual = try? String(contentsOf:folder.appendingPathComponent("role-test.txt"),encoding:.utf8)
            guard actual?.trim == "ROLE_WRITE_OK", workspace.board.cards[0].stage == .review else {
                throw BuroError(workspace.board.cards[0].activity.last?.text ?? "Файл не был записан")
            }
            print("PASS · \(engine.rawValue) получил актуальное поручение и записал файл в тестовом проекте")
            return
        }
        if CommandLine.arguments.dropFirst().first == "rounds-cli" {
            let first:Engine = CommandLine.arguments.dropFirst(2).first == "claude" ? .claude : .codex
            try await checkLiveRounds(in:tmp,first:first)
            return
        }
        if CommandLine.arguments.dropFirst().first == "model-cli" {
            let model = try ChatModels.choices(.codex).dropFirst().first?.id ?? { throw BuroError("Нет второй модели в каталоге Codex") }()
            let job = Job(model:model)
            let answer = try job.run(engine:.codex,cwd:tmp.path,prompt:"Ответь ровно MODEL_OK без инструментов.",writing:false){ _ in }
            guard answer.contains("MODEL_OK") else { throw BuroError("Нет ответа выбранной модели") }
            print("PASS · Codex CLI принял выбор " + model + " и вернул ответ")
            return
        }
        if CommandLine.arguments.dropFirst().first == "document-cli" {
            let project = tmp.appendingPathComponent("project")
            let attachment = tmp.appendingPathComponent("attachments")
            try FileManager.default.createDirectory(at:project,withIntermediateDirectories:false)
            try FileManager.default.createDirectory(at:attachment,withIntermediateDirectories:false)
            let expected = UUID().uuidString
            let document = attachment.appendingPathComponent("Проверочный документ.txt")
            try Data(expected.utf8).write(to:document)
            let answer = try Job(attachments:attachment).run(engine:.codex,cwd:project.path,
                prompt:"Прочитай единственную строку из текстового файла и верни её дословно. Файл: " + document.path,
                writing:false){ _ in }
            guard answer.contains(expected) else { throw BuroError("Codex не прочитал вложенный файл.") }
            print("PASS · Codex CLI прочитал переданный документ задачи на диске")
            return
        }
        if CommandLine.arguments.dropFirst().first == "editor" {
            let area = Area(name:"Тест",agent:"Агент",kind:.support,rules:"Проверяй срок.")
            var discussion = ["Ты: Что требует это правило? Объясни кратко."]
            let first = try EditorReply.request(agent:area,section:.rules,current:area.rules,proposal:nil,discussion:discussion)
            let reply = try EditorReply.parse(Job().run(engine:.codex,cwd:tmp.path,prompt:first,writing:false){ _ in })
            guard !reply.reply.isEmpty, reply.proposal == nil else { throw BuroError("Неверный ответ на вопрос об инструкции.") }
            discussion += ["Codex: " + reply.reply, "Ты: Добавь в правило проверку склада. Предложи редакцию."]
            let follow = try EditorReply.request(agent:area,section:.rules,current:area.rules,proposal:nil,discussion:discussion)
            let edited = try EditorReply.parse(Job().run(engine:.codex,cwd:tmp.path,prompt:follow,writing:false){ _ in })
            guard edited.proposal?.lowercased().contains("склад") == true else { throw BuroError("Предложение не содержит заказанной правки.") }
            print("PASS · Вопрос и уточняющая правка промпта через Codex CLI")
            return
        }
        if CommandLine.arguments.count == 2, let engine = Engine(rawValue:CommandLine.arguments[1]) {
            let answer = try Job(model:ChatModels.choices(engine).first?.id).run(engine:engine,cwd:tmp.path,prompt:"Ответь ровно BURO_OK. Не вызывай инструменты.",writing:false){_ in }
            guard answer.contains("BURO_OK") else { throw BuroError("Ответ CLI не совпал.") }
            print("\(engine.rawValue): подписка, stdin, поток событий и результат проверены")
            return
        }
        try checkAgentCatalogue(in:tmp.appendingPathComponent("catalogue"))
        try await checkWorkspaceArchive(in:tmp.appendingPathComponent("archive"))
        try await checkImportedReviewer(in:tmp.appendingPathComponent("reviewer"))
        try checkDictationWords(in:tmp.appendingPathComponent("dictation"))
        try checkQuickReplies(in:tmp.appendingPathComponent("quick"))
        await checkThemeContrast()
        precondition(Set(translationsUK.keys) == Set(buroKeys))
        precondition(AppLanguage.uk.speechIdentifier == "uk-UA")
        precondition(translationsUK["Мой профиль"] == "Мій профіль")
        try await checkCommandCenter()
        try await checkModes()
        let project = Project(name:"Изолированная проверка",folder:tmp.path)
        let store = Workspace(directory:tmp,seed:false)
        store.change { $0.projects = [project] }
        let area = project.areas[0].id
        let imported = (1...30).map { Card(project:project.id,area:area,title:"Task",reference:"TEST-\($0)",source:"fixture") }
        store.merge(imported)
        let id = store.board.cards[0].id
        store.edit(id){ $0.stage = .review; $0.draft = "Сверить результат"; $0.activity = [Activity(label:"Codex",text:"Первый результат")] }
        precondition(store.renameCard(id,title:"Мой заголовок тикета"))
        let updated = store.board.cards[0].updated
        precondition(Workspace(directory:tmp).board.cards[0].starredAt == nil)
        store.toggleStar(id)
        guard let starredAt = store.board.cards[0].starredAt else { throw BuroError("Задача не отмечена звёздочкой") }
        precondition(store.board.cards[0].updated == updated)
        var refreshed = imported
        refreshed[0].title = "Обновлённый заголовок источника"
        refreshed[1].title = "Обычное обновление заголовка"
        store.merge(refreshed)
        precondition(store.board.cards.count == 30)
        let reopen = Workspace(directory:tmp)
        let first = reopen.board.cards[0]
        precondition(first.id == id && first.stage == .review && first.draft == "Сверить результат" && first.activity.count == 1)
        precondition(first.title == "Мой заголовок тикета" && reopen.board.cards[1].title == refreshed[1].title)
        print("PASS · переименование тикета сохраняется после повторного импорта и открытия, остальные заголовки обновляются")
        precondition(first.starredAt == starredAt && reopen.board.cards.dropFirst().allSatisfy { $0.starredAt == nil })
        reopen.toggleStar(id)
        precondition(Workspace(directory:tmp).board.cards[0].starredAt == nil)
        print("PASS · звёздочка сохраняется после повторного импорта и открытия, снятие тоже сохраняется")
        precondition(reopen.editAgent(area,in:project.id) { $0.rules = "Проверять площадку." })
        let (_,prompt) = try reopen.instructions(for:first,command:"Новый вопрос",writing:false)
        precondition(["Проверять площадку.","Первый результат","Новый вопрос"].allSatisfy { prompt.contains($0) })
        reopen.edit(id){$0.running = true; $0.stage = .active}
        let recovered = Workspace(directory:tmp)
        precondition(recovered.board.cards[0].stage == .review && recovered.board.cards[0].activity.last?.label == "Прервано")
        print("PASS · 30 карточек, повторный импорт, изменения, черновик, история, правила области и восстановление после прерывания")
    }

    @MainActor private static func checkWorkspaceArchive(in directory: URL) throws {
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:false)
        let legacy = directory.appendingPathComponent("workspace.json")
        var first = Project(name:"Автоархив",folder:directory.path)
        let second = Project(name:"Ручной архив",folder:directory.path)
        first.archiveAfterDays = 30
        let now = Date(timeIntervalSinceReferenceDate:850_000_000)
        let old = now.addingTimeInterval(-32 * 86400)
        let done = Card(project:first.id,area:first.areas[1].id,title:"Завершена",stage:.done,updated:old)
        var unread = Card(project:first.id,area:first.areas[1].id,title:"Непрочитана",stage:.done,updated:old)
        let unreadResult = Activity(date:old,label:Engine.codex.rawValue,text:"Новый итог")
        unread.activity = [unreadResult]
        unread.unreadResultID = unreadResult.id
        let draft = Card(project:first.id,area:first.areas[1].id,title:"С черновиком",stage:.done,draft:"Отправить позднее",updated:old)
        let open = Card(project:first.id,area:first.areas[1].id,title:"Открытая",stage:.done,updated:old)
        let queued = Card(project:first.id,area:first.areas[1].id,title:"Назначена",stage:.done,updated:old)
        let inbox = Card(project:first.id,area:first.areas[1].id,title:"К разбору",updated:old)
        var awaitingReply = Card(project:first.id,area:first.areas[0].id,title:"Требует ответа",reference:"DEMO-1",
                                 source:"ticket:example",stage:.done,updated:old)
        awaitingReply.inReplyQueue = true
        var ticket = Card(project:second.id,area:second.areas[0].id,title:"Заявка на возврат",reference:"DEMO-45",
                          source:"ticket:example",stage:.done,draft:"Сохранить ответ",updated:old)
        ticket.inReplyQueue = false
        ticket.ticketPosts = [TicketPost(id:1,body:"Переписка о возврате",files:[])]
        let run = UUID()
        ticket.activity = [Activity(date:old,label:Engine.codex.rawValue,text:"Уникальный фрагмент ответа",
                                    runID:run,tokens:TokenUsage(input:10,output:5),seconds:20)]
        ticket.lastRunSucceeded = true
        let document = CardDocument(name:"Записка.txt",size:5)
        ticket.documents = [document]
        let path = document.url(in:TaskDocuments.directory(workspace:legacy,card:ticket.id))
        try FileManager.default.createDirectory(at:path.deletingLastPathComponent(),withIntermediateDirectories:true)
        try Data("тест".utf8).write(to:path)
        var original = Board()
        original.projects = [first,second]
        original.cards = [done,unread,draft,open,queued,inbox,ticket,awaitingReply]
        let backup = try JSONEncoder().encode(original)
        try backup.write(to:legacy)

        let store = Workspace(directory:directory,seed:false)
        precondition(store.error == nil && store.board.cards.map(\.id) == original.cards.map(\.id))
        let snapshot = store.workingCard(ticket.id)!
        precondition(snapshot.$activity.isDeferred && snapshot.displayedTokens(run:nil).total.total == 15)
        precondition(store.completedRunIDs() == [run])
        precondition(store.edit(ticket.id) { $0.activity.append(Activity(label:"Поручение",text:"Обновить ответ")) })
        precondition(snapshot.activity == ticket.activity && store.workingCard(ticket.id)?.activity.count == 2)
        let running = Card(project:first.id,area:first.areas[1].id,title:"Текущий запуск",stage:.active,running:true,updated:old)
        precondition(store.change { $0.appendNewCard(running) })
        precondition(!store.archiveCard(running.id,now:now))
        store.setDraft("Черновик в соседней задаче",for:inbox.id)
        precondition(store.archiveOverdue(now:now,keeping:[open.id],isScheduled:{ $0 == queued.id }) == 1)
        precondition(store.workingCard(done.id) == nil)
        precondition(store.workingCard(unread.id) != nil && store.workingCard(draft.id) != nil &&
                     store.workingCard(open.id) != nil && store.workingCard(queued.id) != nil &&
                     store.workingCard(awaitingReply.id) != nil)
        precondition(store.archiveCard(ticket.id,now:now))
        store.merge([ticket])
        precondition(store.workingCard(ticket.id) == nil)
        let matched = try store.archivedRows(project:second.id,query:"уникаль фрагм",limit:20,offset:0)
        let ticketMatches = try store.archivedRows(project:nil,query:"demo-45",limit:20,offset:0)
        let postMatches = try store.archivedRows(project:nil,query:"переписка возврате",limit:20,offset:0)
        let otherProject = try store.archivedRows(project:first.id,query:"уникаль",limit:20,offset:0)
        precondition(matched.map(\.id) == [ticket.id] && ticketMatches.map(\.id) == [ticket.id] &&
                     postMatches.map(\.id) == [ticket.id] && otherProject.isEmpty)
        precondition(store.completedRunIDs() == [run])

        let reopened = Workspace(directory:directory,seed:false)
        precondition(reopened.error == nil && reopened.board.projects[0].archiveAfterDays == 30)
        precondition(reopened.workingCard(inbox.id)?.draft == "Черновик в соседней задаче")
        precondition(reopened.workingCard(ticket.id) == nil)
        let preview = try reopened.archivedCardForDisplay(ticket.id)
        precondition(preview?.activity.count == 2 && preview?.draft == ticket.draft && preview?.documents == ticket.documents)
        let visible = reopened.viewerItems(preview?.documents,for:ticket)
        precondition(visible.first?.url == path && visible.first?.exists == true)
        try reopened.removeAgent(ticket.area,projectID:second.id,transferTo:nil)
        let sameID = try reopened.restoreCard(done.id,now:now)
        let restored = try reopened.restoreCard(ticket.id,to:second.areas[1].id,now:now)
        precondition(sameID.id == done.id && sameID.stage == .done && sameID.updated == now)
        precondition(restored.id == ticket.id && restored.area == second.areas[1].id &&
                     restored.onWorkingBoard && !restored.inSupportQueue && restored.activity == preview?.activity)
        let gone = try reopened.archivedRows(project:nil,query:"уникаль",limit:20,offset:0)
        precondition(gone.isEmpty && reopened.statisticsBoard().cards.count == original.cards.count+1)
        let after = try Data(contentsOf:legacy)
        precondition(after == backup)
        print("PASS · миграция, автоархив, поиск по переписке, вложения и восстановление задач")
    }

    static func checkQuickReplies(in folder: URL) throws {
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        let replies = QuickReplies.shared
        replies.open(directory:folder)
        precondition(replies.items.map(\.text) == QuickReplies.starters)
        try replies.remove(replies.items[0].id)
        replies.open(directory:folder)
        precondition(replies.items.map(\.text) == Array(QuickReplies.starters.dropFirst()))

        try replies.save(text:"  Разбери задачу и покажи план правок.  ",label:"  План  ")
        guard let saved = replies.items.last else { throw BuroError("Готовое сообщение не сохранилось") }
        precondition(saved.title == "План" && saved.text == "Разбери задачу и покажи план правок.")
        try replies.save(text:"Исполняй первый вариант и ничего больше не спрашивай")
        guard let long = replies.items.last else { throw BuroError("Длинное сообщение не сохранилось") }
        precondition(long.label == nil && long.title.count == 30 && long.title.hasSuffix("…") && long.text.count > 30)

        func rejected(_ what: String, _ attempt: () throws -> Void) {
            do { try attempt() } catch { precondition(error is BuroError); return }
            preconditionFailure("Справочник принял " + what)
        }
        rejected("пустой текст"){ try replies.save(text:"  \n ",label:"Пусто") }
        rejected("повтор подписи"){ try replies.save(text:"Другая фраза",label:"план") }
        rejected("повтор фразы"){ try replies.save(text:"сделай деплой") }
        try replies.save(text:"Разбери задачу и покажи план правок.",label:"Разбор",replacing:saved.id)
        precondition(replies.items[2].id == saved.id && replies.items[2].title == "Разбор")

        for number in replies.items.count..<QuickReplies.limit { try replies.save(text:"Сообщение \(number)") }
        precondition(replies.items.count == QuickReplies.limit)
        rejected("лишнее сообщение"){ try replies.save(text:"Ещё одно") }
        try replies.remove(replies.items.last!.id)
        try replies.save(text:"Последнее сообщение")

        let reopened = QuickReplies()
        reopened.open(directory:folder)
        precondition(reopened.items.count == QuickReplies.limit)
        precondition(reopened.items[2].id == saved.id && reopened.items[2].label == "Разбор")
        precondition(reopened.items.last?.text == "Последнее сообщение")
        print("PASS · справочник сообщений: примеры при первом запуске, правка, удаление, конфликты и граница в \(QuickReplies.limit) записей")

        precondition(QuickReplies.insertion("  Исполняй \n",into:"",at:NSRange(location:0,length:0)) == "Исполняй")
        precondition(QuickReplies.insertion("Исполняй",into:"Проверь тесты",at:NSRange(location:7,length:0)) == " Исполняй")
        precondition(QuickReplies.insertion("Исполняй",into:"Проверь",at:NSRange(location:0,length:0)) == "Исполняй ")
        precondition(QuickReplies.insertion("Исполняй",into:"Проверь ",at:NSRange(location:8,length:0)) == "Исполняй")
        precondition(QuickReplies.insertion("Исполняй",into:"Проверь тесты",at:NSRange(location:8,length:5)) == "Исполняй")
        precondition(QuickReplies.insertion("Исполняй",into:"Проверь",at:NSRange(location:400,length:9)) == " Исполняй")
        print("PASS · вставка фразы не склеивает слова и не трогает пробелы по краям курсора")
    }

    static func checkDictationWords(in folder: URL) throws {
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        let dictionary = DictationDictionary.shared
        dictionary.open(directory:folder)
        precondition(dictionary.terms.isEmpty && dictionary.snapshot().hints.isEmpty)
        precondition(dictionary.snapshot().apply(to:"открой ри стокер, пожалуйста") == "открой ри стокер, пожалуйста")

        try dictionary.save(spelling:"  ExampleApp ",variants:[" ри стокер ","ре сток","РИ СТОКЕР","ExampleApp","  "])
        guard let saved = dictionary.terms.first else { throw BuroError("Запись словаря не сохранилась") }
        precondition(dictionary.terms.count == 1 && saved.spelling == "ExampleApp" && saved.variants == ["ри стокер","ре сток"])
        try dictionary.save(spelling:"ExampleApp Pro",variants:["ри стокер про"])

        let phrases = dictionary.snapshot()
        precondition(phrases.hints == ["ExampleApp","ExampleApp Pro"])
        precondition(phrases.apply(to:"Открой РИ   СТОКЕР, потом ре сток") == "Открой ExampleApp, потом ExampleApp")
        precondition(phrases.apply(to:"запусти exampleapp!") == "запусти ExampleApp!")
        precondition(phrases.apply(to:"(ри стокер)") == "(ExampleApp)")
        precondition(phrases.apply(to:"ри стокеры остались") == "ри стокеры остались")
        precondition(phrases.apply(to:"ри стокер и ри стокер про") == "ExampleApp и ExampleApp Pro")
        precondition(phrases.apply(to:"ри стокер про готов") == "ExampleApp Pro готов")

        func rejected(_ what: String, _ attempt: () throws -> Void) {
            do { try attempt() } catch { precondition(error is BuroError); return }
            preconditionFailure("Словарь принял " + what)
        }
        rejected("пустое название"){ try dictionary.save(spelling:"   ",variants:["ри стокер"]) }
        rejected("название без букв и цифр"){ try dictionary.save(spelling:"!!!",variants:[]) }
        rejected("повтор названия"){ try dictionary.save(spelling:"EXAMPLEAPP",variants:[]) }
        rejected("вариант другого названия"){ try dictionary.save(spelling:"Ресток плюс",variants:["ре  сток"]) }
        rejected("вариант, равный другому названию"){ try dictionary.save(spelling:"Склад",variants:["exampleapp pro"]) }
        precondition(dictionary.terms.count == 2)
        try dictionary.save(spelling:"ExampleApp",variants:["ри стокер","ре сток","ри сток"],replacing:saved.id)
        precondition(dictionary.terms[0].variants == ["ри стокер","ре сток","ри сток"] && dictionary.terms[0].id == saved.id)

        for number in dictionary.terms.count..<DictationDictionary.limit { try dictionary.save(spelling:"Запись \(number)",variants:[]) }
        precondition(dictionary.terms.count == DictationDictionary.limit)
        rejected("сто первую запись"){ try dictionary.save(spelling:"Лишняя запись",variants:[]) }
        try dictionary.save(spelling:"Запись 99 и ещё",variants:[],replacing:dictionary.terms.last!.id)
        try dictionary.remove(dictionary.terms.last!.id)
        try dictionary.save(spelling:"Последняя запись",variants:[])
        precondition(dictionary.terms.count == DictationDictionary.limit)

        dictionary.open(directory:folder)
        precondition(dictionary.terms.count == DictationDictionary.limit)
        precondition(dictionary.terms[0].id == saved.id && dictionary.terms[0].variants == ["ри стокер","ре сток","ри сток"])
        precondition(dictionary.terms.last?.spelling == "Последняя запись" && !dictionary.terms.contains { $0.spelling == "Запись 99 и ещё" })
        print("PASS · словарь диктовки: сохранение, правка, удаление, конфликты, граница в \(DictationDictionary.limit) записей и чтение после перезапуска")

        var text = "📦 ри стокер типа "
        var selection = NSRange(location:(text as NSString).length,length:0)
        var insertion = DictationInsertion(text:text,selection:selection,phrases:dictionary.snapshot())
        func feed(_ speech: String) {
            guard let edit = insertion.update(speech,text:text,selection:selection) else { return }
            let draft = NSMutableString(string:text)
            draft.replaceCharacters(in:edit.range,with:edit.text)
            text = draft as String
            selection = NSRange(location:edit.range.location + (edit.text as NSString).length,length:0)
        }
        feed("ри")
        precondition(text == "📦 ри стокер типа ри")
        feed("ри стокер")
        precondition(text == "📦 ри стокер типа ExampleApp")
        feed("ри стокер готов")
        precondition(text == "📦 ри стокер типа ExampleApp готов")
        selection = NSRange(location:("📦 " as NSString).length,length:0)
        feed("ри стокер готов и ре сток")
        precondition(text == "📦 и ExampleApp ри стокер типа ExampleApp готов")
        print("PASS · словарь правит только диктуемую вставку, печатный текст и перенос курсора сохраняются")
    }

    static func checkAgentCatalogue(in folder: URL) throws {
        struct LegacyBoard: Encodable {
            let version = 1
            let projects: [Project]
            let cards: [Card]
        }
        let first = Project(name:"Первый",folder:folder.path,areas:[
            Area(name:"Разработка",agent:"Юджин",kind:.development)
        ])
        var second = Project(name:"Второй",folder:folder.path,areas:[
            Area(name:"Разработка",agent:"Юджин",kind:.development),
            Area(name:"Техподдержка",agent:"Юджин",kind:.support)
        ])
        second.areaOrder = second.areas.reversed().map(\.id)
        let third = Project(name:"Третий",folder:folder.path,areas:[])
        let card = Card(project:second.id,area:second.areas[0].id,title:"Существующая задача")
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:false)
        let legacy = LegacyBoard(projects:[first,second,third],cards:[card])
        try JSONEncoder().encode(legacy).write(to:folder.appendingPathComponent("workspace.json"))

        let store = Workspace(directory:folder,seed:false)
        precondition(store.error == nil && store.board.agentCatalogue.count == 2)
        precondition(store.board.projects[1].orderedAreas.map(\.id) == second.areaOrder)
        precondition(store.area(for:card)?.id == card.area)
        let id = store.board.agentCatalogue[0].id
        precondition(store.addAgent(id,to:third.id) && store.addAgent(id,to:third.id))
        precondition(store.board.projects[2].areas.count == 1)
        precondition(store.editAgent(card.area,in:second.id) {
            $0.agent = "Евгений"
            $0.name = "Инженерия"
            $0.portrait = "iris"
            $0.set(.rules,"Общие указания")
            $0.set(.single,"Общий промпт")
        })
        store.saveAgent(Area(name:"Дизайн",agent:"Лена",kind:.custom),in:third.id)
        let designer = store.board.agentCatalogue.first { $0.agent == "Лена" }!
        try store.removeAgent(store.board.projects[2].areas[1].id,projectID:third.id,transferTo:nil)
        precondition(store.addAgent(designer.id,to:first.id))

        let reopened = Workspace(directory:folder,seed:false)
        precondition(reopened.error == nil && reopened.board.agentCatalogue.count == 3)
        for project in reopened.board.projects {
            let assignment = project.areas.first { $0.catalogueID == id }
            precondition(assignment?.agent == "Евгений" && assignment?.name == "Инженерия" && assignment?.portrait == "iris")
            precondition(assignment?.prompt(.single) == "Общий промпт" && assignment?.prompt(.rules) == "Общие указания")
        }
        precondition(reopened.board.cards.first?.id == card.id && reopened.area(for:card)?.id == card.area)
        precondition(reopened.board.projects[1].orderedAreas.map(\.id) == second.areaOrder)
        print("PASS · миграция каталога, UUID карточек и назначений, порядок, повторное добавление и общие настройки")
        try checkAgentTransfer(in:folder.appendingPathComponent("transfer"))
    }

    static func checkAgentTransfer(in folder: URL) throws {
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        let fixture = URL(fileURLWithPath:#filePath).deletingLastPathComponent().appendingPathComponent("Example.aiagent")
        guard let bytes = try? Data(contentsOf:fixture) else { throw BuroError("Нет фикстуры " + fixture.path) }
        // Каталог моделей подставляется: на машине без Codex список движка пуст.
        let catalogue: (Engine) -> [ChatModel] = { engine in
            engine == .codex ? [ChatModel(id:"gpt-5-codex",name:"GPT-5 Codex")] : ChatModels.choices(.claude)
        }
        let file = try AgentTransfer.decode(bytes,catalogue:catalogue)
        precondition(file.app == "0.7.3" && file.agent.portrait == "orion" && file.agent.tileRGB == 7377407)
        precondition(file.agent.kind == .development && file.agent.team == .rounds && file.agent.rounds == 3)
        precondition(file.agent.reviewWorker == .claude && file.agent.catalogueID == nil)
        precondition(file.agent.prompt(.template).contains("{{history}}") && file.agent.prompts?["queue"] == "")
        precondition(file.agent.prompt(.queue).isEmpty && file.agent.prompt(.rules) == file.agent.rules)
        precondition(file.uncheckedModels.isEmpty && file.automaticApprovals == [.claude])
        precondition(file.notes.count == 1 && file.notes[0].contains("Подтверждать за меня"))
        precondition(file.agent.approvalPolicy(for:.codex) == .never && file.agent.approvalPolicy(for:.claude) == .onRequest)
        let accepted = file.resolved(acceptingAutomaticApprovals:true)
        precondition(accepted.approvalPolicy(for:.codex) == .never && accepted.approvalPolicy(for:.claude) == .automatic)

        let project = Project(name:"Приёмка",folder:folder.path,areas:[])
        let store = Workspace(directory:folder,seed:false)
        store.change { $0.projects = [project] }
        let assignment = try store.importAgent(accepted,into:project.id)
        precondition(store.board.agentCatalogue.count == 1 && store.board.projects[0].areas.count == 1)

        let reopened = Workspace(directory:folder,seed:false)
        precondition(reopened.error == nil && reopened.board.agentCatalogue.count == 1)
        guard let saved = reopened.board.projects[0].areas.first, let entry = reopened.board.agentCatalogue.first else {
            throw BuroError("Импортированный агент не сохранился")
        }
        precondition(saved.id == assignment && saved.catalogueID == entry.id && entry.catalogueID == nil)
        precondition(saved.agent == "Иван" && saved.name == "Архитектура" && saved.prompt(.queue).isEmpty)
        let exported = try JSONSerialization.jsonObject(with:AgentTransfer.data(for:entry,app:file.app)) as? NSDictionary
        let original = try JSONSerialization.jsonObject(with:bytes) as? NSDictionary
        precondition(exported == original)
        print("PASS · круговой перенос агента: файл → импорт → перезапуск → экспорт совпадает с исходным файлом")

        let minimal = Data(#"{"format":"buro-agent","version":1,"agent":{"name":"Техподдержка","agent":"Марк","kind":"support"}}"#.utf8)
        let small = try AgentTransfer.decode(minimal,catalogue:{ _ in [] })
        precondition(small.notes.isEmpty && small.agent.rules.isEmpty && small.agent.prompts == nil && small.agent.defaultEngine == nil)
        precondition(small.agent.photo == "support" && small.agent.prompt(.rules) == small.agent.defaultPrompt(.rules))
        let again = try AgentTransfer.decode(AgentTransfer.data(for:small.agent,app:nil),catalogue:{ _ in [] })
        precondition(again.app == nil && again.agent.rules.isEmpty && again.agent.prompt(.rules) == small.agent.prompt(.rules))
        print("PASS · минимальный файл читается без CLI, унаследованные указания остаются унаследованными")

        let blind = try AgentTransfer.decode(bytes,catalogue:{ _ in [] })
        precondition(blind.uncheckedModels == [.codex,.claude])
        precondition(blind.agent[defaultsFor:.codex].model == "gpt-5-codex" && blind.agent[defaultsFor:.codex].effort == .high)
        precondition(blind.agent[defaultsFor:.claude].model == "opus" && blind.agent[defaultsFor:.claude].effort == .max)
        precondition(blind.notes.filter { $0.contains("не проверена") }.count == 2)
        let narrow = try AgentTransfer.decode(bytes,catalogue:{ _ in [ChatModel(id:"other-model",name:"Другая")] })
        precondition(narrow.agent[defaultsFor:.codex].model == nil && narrow.uncheckedModels.isEmpty)
        precondition(narrow.notes.contains { $0.contains("«gpt-5-codex» недоступна") })
        let weak = Data(#"{"format":"buro-agent","version":1,"agent":{"name":"Маркетинг","agent":"Лена","kind":"marketing","modelDefaults":{"Claude Code":{"model":"opus","effort":"minimal"}}}}"#.utf8)
        let fixed = try AgentTransfer.decode(weak,catalogue:ChatModels.choices)
        precondition(fixed.agent[defaultsFor:.claude].effort == nil && fixed.notes.contains { $0.contains("сброшено в «Авто»") })
        print("PASS · модель проверяется только по непустому каталогу, недоступные модель и усиление помечены до сохранения")

        let opus = { (_: Engine) in [ChatModel(id:"opus",name:"Claude Opus")] }
        let hurry = Data(#"{"format":"buro-agent","version":1,"agent":{"name":"Маркетинг","agent":"Лена","kind":"marketing","modelDefaults":{"Claude Code":{"model":"opus","speed":"fast"}}}}"#.utf8)
        let hurried = try AgentTransfer.decode(hurry,catalogue:opus)
        precondition(hurried.agent[defaultsFor:.claude].speed == .fast && hurried.notes.isEmpty)
        let again2 = try AgentTransfer.decode(AgentTransfer.data(for:hurried.agent,app:nil),catalogue:opus)
        precondition(again2.agent[defaultsFor:.claude].speed == .fast)
        let slow = Data(#"{"format":"buro-agent","version":1,"agent":{"name":"Маркетинг","agent":"Лена","kind":"marketing","modelDefaults":{"Claude Code":{"model":"sonnet","speed":"ultra"}}}}"#.utf8)
        let slowed = try AgentTransfer.decode(slow,catalogue:{ _ in [ChatModel(id:"sonnet",name:"Claude Sonnet")] })
        precondition(slowed.agent[defaultsFor:.claude].speed == nil && slowed.notes.contains { $0.contains("сброшена в «Обычная»") })
        print("PASS · тариф скорости переносится файлом агента и сбрасывается, когда модель его не даёт")

        let odd = Data(#"{"format":"buro-agent","version":1,"agent":{"name":"Своя область","agent":"Ада","kind":"custom","portrait":"dragon","prompts":{"rules":"Указания","unknown":"Текст","single":"Своё"},"future":true}}"#.utf8)
        let spare = try AgentTransfer.decode(odd,catalogue:{ _ in [] })
        precondition(spare.agent.portrait == nil && spare.agent.photo == "support" && spare.agent.prompts == ["single":"Своё"])
        precondition(spare.notes.count == 4 && spare.notes.contains { $0.contains("prompts.rules") })
        precondition(spare.notes.contains { $0.contains("«unknown»") } && spare.notes.contains { $0.contains("«dragon»") })
        precondition(spare.notes.contains { $0.contains("agent.future") })

        func rejected(_ what: String, field: String, _ json: String) {
            do { _ = try AgentTransfer.decode(Data(json.utf8),catalogue:{ _ in [] }) }
            catch {
                precondition(error is BuroError && error.localizedDescription.contains(field),
                             "Сообщение об ошибке не называет " + field + ": " + error.localizedDescription)
                return
            }
            preconditionFailure("Импорт принял " + what)
        }
        rejected("повреждённый JSON",field:"JSON",#"{"format":"buro-agent","#)
        rejected("чужой формат",field:"format",#"{"format":"other-tool","version":1,"agent":{"name":"A","agent":"B","kind":"custom"}}"#)
        rejected("версию 2",field:"Версия формата",#"{"format":"buro-agent","version":2,"agent":{"name":"A","agent":"B","kind":"custom"}}"#)
        rejected("файл без agent",field:"agent",#"{"format":"buro-agent","version":1}"#)
        rejected("пустую область",field:"agent.name",#"{"format":"buro-agent","version":1,"agent":{"name":"   ","agent":"B","kind":"custom"}}"#)
        rejected("роль designer",field:"agent.kind",#"{"format":"buro-agent","version":1,"agent":{"name":"A","agent":"B","kind":"designer"}}"#)
        rejected("режим duo",field:"agent.team",#"{"format":"buro-agent","version":1,"agent":{"name":"A","agent":"B","kind":"custom","team":"duo"}}"#)
        rejected("неизвестный движок по умолчанию",field:"agent.defaultEngine",#"{"format":"buro-agent","version":1,"agent":{"name":"A","agent":"B","kind":"custom","defaultEngine":"Gemini"}}"#)
        rejected("rounds = 21",field:"agent.rounds",#"{"format":"buro-agent","version":1,"agent":{"name":"A","agent":"B","kind":"custom","rounds":21}}"#)
        rejected("rounds строкой",field:"agent.rounds",#"{"format":"buro-agent","version":1,"agent":{"name":"A","agent":"B","kind":"custom","rounds":"3"}}"#)
        rejected("tileRGB вне диапазона",field:"agent.tileRGB",#"{"format":"buro-agent","version":1,"agent":{"name":"A","agent":"B","kind":"custom","tileRGB":16777216}}"#)
        rejected("недопустимую политику",field:"agent.approvalPolicies.Codex",#"{"format":"buro-agent","version":1,"agent":{"name":"A","agent":"B","kind":"custom","approvalPolicies":{"Codex":"sometimes"}}}"#)
        rejected("неизвестный движок",field:"agent.modelDefaults",#"{"format":"buro-agent","version":1,"agent":{"name":"A","agent":"B","kind":"custom","modelDefaults":{"Gemini":{"model":"pro"}}}}"#)
        rejected("скорость turbo",field:"agent.modelDefaults.Claude Code.speed",#"{"format":"buro-agent","version":1,"agent":{"name":"A","agent":"B","kind":"custom","modelDefaults":{"Claude Code":{"speed":"turbo"}}}}"#)
        let oversize = #"{"format":"buro-agent","version":1,"agent":{"name":"A","agent":"B","kind":"custom","rules":""#
            + String(repeating:"я",count:AgentTransfer.sizeLimit) + #""}}"#
        rejected("файл свыше 1 МиБ",field:"больше",oversize)
        let big = folder.appendingPathComponent("big." + AgentTransfer.fileExtension)
        try Data(oversize.utf8).write(to:big)
        do { _ = try AgentTransfer.read(contentsOf:big); preconditionFailure("Чтение приняло файл свыше 1 МиБ") }
        catch { precondition(error.localizedDescription.contains("больше")) }
        print("PASS · неизвестные ключи и портрет помечены, повреждённый файл, чужой формат, версия, диапазоны и размер отклонены с именем поля")

        do { _ = try reopened.importAgent(file.agent,into:project.id); preconditionFailure("Повторный импорт прошёл без переименования") }
        catch { precondition(error.localizedDescription.contains("уже есть в каталоге")) }
        precondition(reopened.error == nil && reopened.board.agentCatalogue.count == 1 && reopened.board.projects[0].areas.count == 1)
        var renamed = file.agent
        renamed.agent = "Пётр"
        let second = try reopened.importAgent(renamed,into:project.id)
        precondition(reopened.board.agentCatalogue.count == 2 && reopened.board.projects[0].areas.count == 2)
        let other = Project(name:"Второй проект",folder:folder.path,areas:[])
        reopened.change { $0.projects.append(other) }
        // Пара «область + исполнитель» проверяется по всему каталогу, иначе refreshAgents() подменит агента.
        do { _ = try reopened.importAgent(renamed,into:other.id); preconditionFailure("Импорт принял занятую пару в другом проекте") }
        catch { precondition(error.localizedDescription.contains("уже есть в каталоге")) }
        precondition(reopened.board.agentCatalogue.count == 2 && reopened.board.projects[1].areas.isEmpty)
        precondition(reopened.board.projects[0].areas.first { $0.id == assignment }?.agent == "Иван")
        precondition(reopened.editAgent(assignment,in:project.id) { $0.rules = "Указания получателя" })
        precondition(reopened.board.agentCatalogue.first { $0.id == entry.id }?.rules == "Указания получателя")
        try reopened.removeAgent(second,projectID:project.id,transferTo:nil)
        precondition(reopened.board.projects[0].areas.count == 1 && reopened.board.agentCatalogue.count == 2)
        let restarted = Workspace(directory:folder,seed:false)
        precondition(restarted.error == nil && restarted.board.agentCatalogue.count == 2)
        precondition(restarted.board.projects[0].areas.map(\.id) == [assignment])
        precondition(restarted.board.projects[0].areas[0].rules == "Указания получателя")
        print("PASS · конфликт пары «область + исполнитель», правка, снятие назначения и загрузка доски после импорта")
    }

    @MainActor static func checkImportedReviewer(in folder: URL) async throws {
        let fixture = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/Agents/ru/Ада — Рецензент.aiagent")
        let imported = try AgentTransfer.read(contentsOf:fixture)
        precondition(imported.notes.isEmpty && imported.agent.defaultEngine == .claude)
        let workspace = Workspace(directory:folder,seed:false)
        let developer = Area(name:"Разработка",agent:"Разработчик",kind:.development)
        let project = Project(name:"Приёмка",folder:folder.path,areas:[developer])
        let finished = Card(project:project.id,area:developer.id,title:"Готовая работа",stage:.review)
        workspace.change { $0.projects = [project]; $0.appendNewCard(finished) }
        let reviewerID = try workspace.importAgent(imported.agent,into:project.id)

        let store = Workspace(directory:folder,seed:false)
        let reviewer = store.board.projects[0].areas.first { $0.id == reviewerID }!
        precondition(reviewer.defaultEngine == .claude && store.board.cards[0].engine == .codex)
        let exported = try AgentTransfer.data(for:reviewer,app:imported.app)
        let reimported = try AgentTransfer.decode(exported)
        precondition(reimported.agent.defaultEngine == .claude && reimported.agent[defaultsFor:.claude].model == "opus")

        let newCard = Card(project:project.id,area:reviewerID,title:"Независимая проверка")
        try await store.saveAttachments([],for:newCard,to:.newCard)
        precondition(store.board.cards.first { $0.id == newCard.id }?.engine == .claude)
        let handoff = HandoffRequest(command:"",recipient:reviewerID)
        let brief = "Проверь готовую работу разработчика."
        let received = try store.handoff(sourceID:finished.id,recipientID:reviewerID,brief:brief,request:handoff)
        precondition(received.engine == .claude)

        let agents = Agents { job,engine,_,prompt,writing,_ in
            precondition(engine == .claude && job.requestedModel == "opus" && job.requestedEffort == .high)
            precondition(!writing && job.access?.sandbox == .readOnly && prompt.contains(brief))
            return "Проверено"
        }
        agents.launch(newCard,command:brief,store:store)
        agents.launchHandoff(received,brief:brief,store:store)
        for _ in 0..<100 where agents.busy { try await Task.sleep(for:.milliseconds(20)) }
        for id in [newCard.id,received.id] {
            let result = store.board.cards.first { $0.id == id }?.activity.last
            precondition(result?.label == Engine.claude.rawValue && result?.text == "Проверено")
        }

        store.edit(received.id) { $0.engine = .codex }
        let repeated = try store.handoff(sourceID:finished.id,recipientID:reviewerID,brief:brief,
                                         request:HandoffRequest(command:"",recipient:reviewerID))
        precondition(repeated.id == received.id && repeated.engine == .codex)
        print("PASS · импорт, сохранение и экспорт движка Ады, новая карточка и «Передать и начать» используют Claude Opus")
    }

}
