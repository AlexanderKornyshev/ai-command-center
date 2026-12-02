import AppKit
import SwiftUI
import Vision

@MainActor
private final class TestDictation: DictationBackend {
    var receive: ((String) -> Void)?
    var ended: ((Error?) -> Void)?
    private(set) var finishCount = 0
    private(set) var hints: [String] = []

    func start(hints: [String], receive: @escaping (String) -> Void, ended: @escaping (Error?) -> Void) async throws {
        self.hints = hints
        self.receive = receive
        self.ended = ended
    }
    func finish() { finishCount += 1 }
    func cancel() {}
}

/// Запоминает, какую из двух кнопок формы новой задачи нажали.
private final class CreateLog {
    var launch: Bool?
}

@main struct SplitInteraction {
    @MainActor static func main() {
        do { try check() } catch { print(error.localizedDescription); exit(1) }
    }
    @MainActor static func check() throws {
        guard CGSessionCopyCurrentDictionary() != nil else {
            throw BuroError("Для UI-проверки нужна пользовательская графическая сессия macOS.")
        }
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.appearance = NSAppearance(named:.darkAqua)
        let folder = ScratchDirectory.root.appendingPathComponent("split-ui-"+UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:folder) }
        let store = Workspace(directory:folder,seed:false)
        let project = Project(name:"Тест",folder:folder.path)
        let first = Card(project:project.id,area:project.areas[0].id,title:"ALPHA TASK",draft:"ALPHA")
        let second = Card(project:project.id,area:project.areas[1].id,title:"OMEGA TASK",stage:.review,draft:"OMEGA")
        let unreadReviewTest = CommandLine.arguments.contains("--unread-review")
        guard let defaults = UserDefaults(suiteName:folder.lastPathComponent) else {
            throw BuroError("Не удалось создать настройки UI-проверки.")
        }
        defer { defaults.removePersistentDomain(forName:folder.lastPathComponent) }
        func unreadCard(_ title: String, resultAge: TimeInterval, editAge: TimeInterval) -> Card {
            var card = Card(project:project.id,area:second.area,title:title,stage:.review,draft:title)
            let result = Activity(date:Date(timeIntervalSinceNow:-resultAge),label:Engine.codex.rawValue,text:"Тестовый результат")
            card.activity = [result]
            card.unreadResultID = result.id
            card.updated = Date(timeIntervalSinceNow:-editAge)
            return card
        }
        let older = unreadCard("EARLIER TASK",resultAge:120,editAge:10)
        let newest = unreadCard("NEWEST TASK",resultAge:60,editAge:60)
        if unreadReviewTest {
            defaults.register(defaults:["desk.split.fraction":0.54,"lastCard":older.id.uuidString])
        }
        guard store.change({ $0.projects = [project]; $0.cards = unreadReviewTest ? [first,second,older,newest] : [first,second] }) else {
            throw BuroError(store.error ?? "Не удалось сохранить карточки UI-проверки.")
        }
        let release = DispatchSemaphore(value:0)
        let agents = Agents { _,_,_,_,_,_ in
            guard release.wait(timeout:.now()+45) == .success else { throw BuroError("Истёк таймер проверки") }
            return "Ответ для второй задачи"
        }
        let voiceTest = CommandLine.arguments.contains("--voice-send")
        let voiceCreateTest = CommandLine.arguments.contains("--voice-create")
        let createLaunchTest = CommandLine.arguments.contains("--create-launch")
        let voicePromptTest = CommandLine.arguments.contains("--voice-prompt")
        let dictionaryTest = CommandLine.arguments.contains("--dictionary")
        let quickTest = CommandLine.arguments.contains("--quick-replies")
        let quickInsertTest = CommandLine.arguments.contains("--quick-insert")
        let backdropTest = CommandLine.arguments.contains("--backdrop")
        if backdropTest { defaults.register(defaults:["lastProject":project.id.uuidString]) }
        let backend = TestDictation()
        let voice = Voice(prepareBackend:{ backend })
        let content: AnyView
        let createLog = CreateLog()
        if voiceCreateTest || createLaunchTest {
            content = AnyView(CardForm(project:project,area:first.area,voice:voice) { name,detail,area,files,launch in
                createLog.launch = launch
                let card = Card(project:project.id,area:area,title:name,detail:detail)
                try await store.saveAttachments(files,for:card,to:.newCard)
            })
        } else if voiceTest || quickInsertTest {
            content = AnyView(CardDetail(store:store,agents:agents,voice:voice,project:project,card:first))
        } else if voicePromptTest {
            content = AnyView(PromptEditor(store:store,project:project,agent:project.areas[0],voice:voice))
        } else if dictionaryTest || quickTest {
            content = AnyView(ProfileSettings(profile:store.profile,store:store))
        } else if backdropTest {
            content = AnyView(ProjectBackgroundPanel(store:store).background(Color.paper))
        } else {
            content = AnyView(Desk(store:store,agents:agents,initialCard:unreadReviewTest ? nil : first.id))
        }
        let windowContent = unreadReviewTest ? AnyView(content.environment(\.appearsActive,true)) : content
        let host = NSHostingView(rootView:windowContent.preferredColorScheme(.dark).defaultAppStorage(defaults))
        let rect = dictionaryTest || quickTest ? NSRect(x:10,y:30,width:460,height:860) :
            backdropTest ? NSRect(x:10,y:30,width:560,height:700) : NSRect(x:10,y:30,width:1500,height:820)
        let window = NSWindow(contentRect:rect,styleMask:[.titled,.resizable],backing:.buffered,defer:false)
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        defer { window.orderOut(nil) }
        func settle(_ interval: Double = 0.2) {
            RunLoop.current.run(until:Date().addingTimeInterval(interval)); host.layoutSubtreeIfNeeded()
        }
        func words() throws -> [(text:String,box:CGRect,candidate:VNRecognizedText)] {
            guard let bitmap = host.bitmapImageRepForCachingDisplay(in:host.bounds) else { throw BuroError("Нет снимка окна") }
            host.cacheDisplay(in:host.bounds,to:bitmap)
            guard let image = bitmap.cgImage else { throw BuroError("Нет изображения окна") }
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.recognitionLanguages = ["ru-RU","en-US"]
            try VNImageRequestHandler(cgImage:image).perform([request])
            return (request.results ?? []).compactMap { row in
                row.topCandidates(1).first.map { (text:$0.string,box:row.boundingBox,candidate:$0) }
            }
        }
        func clickText(_ label: String, leftSide: Bool? = nil, near: CGFloat? = nil) throws {
            // Соседние кнопки попадают в одну строку распознавания, поэтому клик идёт по рамке самой подписи.
            let rows = try words().compactMap { row -> CGRect? in
                guard let range = row.text.range(of:label,options:[.caseInsensitive]) else { return nil }
                let box = (try? row.candidate.boundingBox(for:range))?.boundingBox ?? row.box
                guard leftSide == nil || (box.midX < 0.5) == leftSide else { return nil }
                return box
            }
            // Одинаковые подписи в списках настроек различаются строкой, рядом с которой стоит кнопка.
            let match = near.flatMap { line in rows.min { abs($0.midY - line) < abs($1.midY - line) } } ?? rows.first
            guard let box = match else { throw BuroError("Не найден видимый текст " + label) }
            click(NSPoint(x:box.midX*host.bounds.width,y:box.midY*host.bounds.height))
        }
        func rowY(_ label: String) throws -> CGFloat {
            guard let box = try words().first(where:{ $0.text.lowercased().contains(label.lowercased()) })?.box else {
                throw BuroError("Не найдена строка списка " + label)
            }
            return box.midY
        }
        func click(_ point: NSPoint) {
            for kind in [NSEvent.EventType.leftMouseDown,.leftMouseUp] {
                let event = NSEvent.mouseEvent(with:kind,location:point,modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,
                    windowNumber:window.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:kind == .leftMouseDown ? 1 : 0)!
                NSApp.postEvent(event,atStart:false)
            }
            let until = Date().addingTimeInterval(0.2)
            while let event = NSApp.nextEvent(matching:.any,until:until,inMode:.default,dequeue:true) { NSApp.sendEvent(event); if Date() >= until { break } }
            settle()
        }
        func editor(_ view: NSView) -> NSTextView? {
            if let edit = view as? NSTextView, edit.isEditable, !edit.isFieldEditor { return edit }
            return view.subviews.lazy.compactMap(editor).first
        }
        func select(_ card: Card) throws {
            try clickText(card.title,leftSide:true)
            guard let expected = store.board.cards.first(where:{ $0.id == card.id })?.draft, editor(host)?.string == expected else {
                throw BuroError("Редактор справа не показывает выбранную задачу: " + card.title)
            }
        }
        func enter(_ message: String) throws {
            guard let input = editor(host) else { throw BuroError("Поле сообщения недоступно") }
            window.makeFirstResponder(input)
            input.insertText(message,replacementRange:NSRange(location:0,length:input.string.utf16.count))
            settle()
        }
        func pressReturn(shift: Bool = false) throws {
            guard let input = editor(host) else { throw BuroError("Поле сообщения недоступно") }
            window.makeFirstResponder(input)
            guard let event = NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:shift ? [.shift] : [],
                                               timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:window.windowNumber,
                                               context:nil,characters:"\r",charactersIgnoringModifiers:"\r",isARepeat:false,keyCode:36) else {
                throw BuroError("Не удалось создать событие Enter")
            }
            window.sendEvent(event)
            settle()
        }
        settle(0.5)
        if CommandLine.arguments.contains("--rename-task") {
            func setTitle(_ title: String) throws {
                guard let input = window.firstResponder as? NSTextView, input.isFieldEditor else {
                    throw BuroError("Поле заголовка должно получить фокус")
                }
                input.insertText(title,replacementRange:NSRange(location:0,length:input.string.utf16.count))
                settle()
            }
            try clickText("Переименовать",leftSide:false)
            guard (window.firstResponder as? NSTextView)?.string == first.title else {
                throw BuroError("В поле должно быть текущее название")
            }
            try setTitle("ОТМЕНЁННЫЙ ЗАГОЛОВОК")
            try clickText("Отмена",leftSide:false)
            guard store.board.cards.first?.title == first.title else { throw BuroError("Отмена изменила заголовок") }

            try clickText("Переименовать",leftSide:false)
            try setTitle("   ")
            try clickText("Сохранить",leftSide:false)
            guard store.board.cards.first?.title == first.title else { throw BuroError("Сохранён пустой заголовок") }
            let title = "НОВЫЙ ЗАГОЛОВОК"
            try setTitle("  " + title + "  ")
            try clickText("Сохранить",leftSide:false)

            let reopened = Workspace(directory:folder,seed:false).board.cards
            guard reopened.count == 2, let renamed = reopened.first(where:{ $0.id == first.id }),
                  renamed.title == title, renamed.draft == first.draft, renamed.stage == first.stage,
                  reopened.first(where:{ $0.id == second.id })?.title == second.title else {
                throw BuroError("После открытия хранилища новая запись должна быть заголовком той же задачи")
            }
            let updated = try words().filter { $0.text.contains(title) }
            guard updated.contains(where:{ $0.box.midX < 0.5 }), updated.contains(where:{ $0.box.midX >= 0.5 }) else {
                throw BuroError("Обновлённый заголовок должен появиться на доске и в открытой карточке")
            }
            print("PASS · правка заголовка в карточке, отмена, запрет пустого текста, обновление доски и повторное открытие")
            return
        }
        if backdropTest {
            func saved() throws -> ProjectBackdrop? {
                guard let fresh = store.board.projects.first else { throw BuroError("Проект пропал из хранилища") }
                return fresh.backdrop
            }
            guard try saved() == nil, try words().contains(where:{ $0.text.contains("Стандартный") }) else {
                throw BuroError("До выбора фон проекта должен оставаться стандартным")
            }
            try clickText("Светлая")
            try clickText("Туман")
            guard try saved()?.preset == "light-mist" else {
                throw BuroError("Готовый вариант не сохранился: " + String(describing:try saved()))
            }
            guard Workspace(directory:folder,seed:false).board.projects.first?.backdrop?.preset == "light-mist" else {
                throw BuroError("Выбранный фон не дожил до следующего запуска")
            }
            // Личное изображение копируется в хранилище и вытесняет готовый вариант.
            let picture = folder.appendingPathComponent("Фон.png")
            let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:12,pixelsHigh:8,bitsPerSample:8,samplesPerPixel:4,
                                          hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
            bitmap.setColor(NSColor(deviceRed:0.3,green:0.5,blue:0.7,alpha:1),atX:0,y:0)
            try bitmap.representation(using:.png,properties:[:])!.write(to:picture)
            try store.setBackdropImage(from:picture,for:project.id)
            settle()
            guard let name = try saved()?.image, try saved()?.preset == nil,
                  FileManager.default.fileExists(atPath:ProjectBackgrounds.url(name,workspace:store.file).path) else {
                throw BuroError("Личное изображение не стало фоном проекта")
            }
            guard try words().contains(where:{ $0.text.contains("Личное") }) else {
                throw BuroError("Окно выбора не показало личное изображение текущим фоном")
            }
            try clickText("Сбросить фон")
            guard try saved() == nil,
                  !FileManager.default.fileExists(atPath:ProjectBackgrounds.url(name,workspace:store.file).path) else {
                throw BuroError("Сброс оставил фон проекта или копию изображения")
            }
            print("PASS · выбор готового варианта фона, личное изображение в хранилище, сброс и перезапуск")
            return
        }
        if dictionaryTest {
            let dictionary = DictationDictionary.shared
            func type(_ value: String) throws {
                guard let input = window.firstResponder as? NSTextView, input.isFieldEditor else {
                    throw BuroError("Поле словаря не получило фокус")
                }
                input.insertText(value,replacementRange:NSRange(location:0,length:input.string.utf16.count))
                settle()
            }
            func focusField(_ placeholder: String) throws {
                func walk(_ view: NSView) -> [NSTextField] {
                    (view as? NSTextField).map { [$0] } ?? view.subviews.flatMap(walk)
                }
                guard let field = walk(host).first(where:{ $0.isEditable && $0.placeholderString?.hasPrefix(placeholder) == true }) else {
                    throw BuroError("В настройках нет поля «" + placeholder + "»")
                }
                window.makeFirstResponder(field)
                settle()
            }
            func fill(_ spelling: String,_ variants: String) throws {
                try focusField("Правильное написание")
                try type(spelling)
                try focusField("Варианты распознавания")
                try type(variants)
            }
            try clickText("Добавить запись",leftSide:true)
            try fill("ExampleApp","ри стокер, ре сток")
            try clickText("Сохранить",leftSide:true)
            guard dictionary.terms.count == 1, dictionary.terms[0].spelling == "ExampleApp",
                  dictionary.terms[0].variants == ["ри стокер","ре сток"] else {
                throw BuroError("Настройки не сохранили запись словаря")
            }
            try clickText("Добавить запись",leftSide:true)
            try fill("Ресток плюс","ре сток")
            try clickText("Сохранить",leftSide:true)
            guard dictionary.terms.count == 1, try words().contains(where:{ $0.text.contains("закреплён") }) else {
                throw BuroError("Конфликт варианта должен остановить сохранение и показать причину")
            }
            try fill("Ресток плюс","рес ток")
            try clickText("Сохранить",leftSide:true)
            guard dictionary.terms.count == 2, dictionary.terms[1].variants == ["рес ток"] else {
                throw BuroError("Исправленная запись не сохранилась")
            }
            try clickText("Изменить",leftSide:false,near:try rowY("ExampleApp"))
            try fill("ExampleApp Pro","ри стокер про")
            try clickText("Сохранить",leftSide:true)
            guard dictionary.terms.count == 2, dictionary.terms[0].spelling == "ExampleApp Pro",
                  dictionary.terms[0].variants == ["ри стокер про"] else {
                throw BuroError("Правка записи не применилась")
            }
            try clickText("Удалить",leftSide:false,near:try rowY("ExampleApp"))
            guard dictionary.terms.count == 1, dictionary.terms[0].spelling == "Ресток плюс" else {
                throw BuroError("Удаление сняло не ту запись")
            }
            let reopened = DictationDictionary()
            reopened.open(directory:folder)
            guard reopened.terms.map(\.spelling) == ["Ресток плюс"], reopened.terms[0].variants == ["рес ток"] else {
                throw BuroError("После перезапуска словарь отличается от настроек")
            }
            print("PASS · настройки добавляют, правят и удаляют записи словаря, отклоняют конфликт и переживают перезапуск")
            return
        }
        if quickTest {
            let replies = QuickReplies.shared
            guard replies.items.map(\.text) == QuickReplies.starters else {
                throw BuroError("Первый запуск не показал примеры готовых сообщений")
            }
            func type(_ value: String) throws {
                guard let input = window.firstResponder as? NSTextView, input.isFieldEditor else {
                    throw BuroError("Поле справочника не получило фокус")
                }
                input.insertText(value,replacementRange:NSRange(location:0,length:input.string.utf16.count))
                settle()
            }
            func focusField(_ placeholder: String) throws {
                func walk(_ view: NSView) -> [NSTextField] {
                    (view as? NSTextField).map { [$0] } ?? view.subviews.flatMap(walk)
                }
                guard let field = walk(host).first(where:{ $0.isEditable && $0.placeholderString?.hasPrefix(placeholder) == true }) else {
                    throw BuroError("В настройках нет поля «" + placeholder + "»")
                }
                window.makeFirstResponder(field)
                settle()
            }
            func fill(_ text: String,_ label: String) throws {
                try focusField("Текст сообщения")
                try type(text)
                try focusField("Подпись кнопки")
                try type(label)
            }
            try clickText("Удалить",leftSide:false,near:try rowY("Покажи результат"))
            guard replies.items.map(\.text) == Array(QuickReplies.starters.prefix(2)) else {
                throw BuroError("Удаление сняло не тот пример: " + replies.items.map(\.text).joined(separator:", "))
            }
            try clickText("Добавить сообщение",leftSide:true)
            try fill("  Сверь результат с постановкой.  ","  Сверка  ")
            try clickText("Сохранить",leftSide:true)
            guard replies.items.count == 3, replies.items.last?.title == "Сверка",
                  replies.items.last?.text == "Сверь результат с постановкой." else {
                throw BuroError("Настройки не сохранили готовое сообщение")
            }
            try clickText("Добавить сообщение",leftSide:true)
            try fill("Собери отчёт по задаче.","сверка")
            try clickText("Сохранить",leftSide:true)
            guard replies.items.count == 3, try words().contains(where:{ $0.text.contains("уже есть") }) else {
                throw BuroError("Повтор подписи должен остановить сохранение и показать причину")
            }
            try fill("Собери отчёт по задаче.","Отчёт")
            try clickText("Сохранить",leftSide:true)
            guard replies.items.count == 4, replies.items.last?.title == "Отчёт" else {
                throw BuroError("Исправленное сообщение не сохранилось")
            }
            try clickText("Изменить",leftSide:false,near:try rowY("Сверка"))
            try fill("Сверь результат с постановкой и приложи ссылки.","Сверка итогов")
            try clickText("Сохранить",leftSide:true)
            guard replies.items.count == 4, replies.items[2].title == "Сверка итогов",
                  replies.items[2].text.hasSuffix("приложи ссылки.") else {
                throw BuroError("Правка готового сообщения не применилась")
            }
            try clickText("Удалить",leftSide:false,near:try rowY("Отчёт"))
            guard replies.items.count == 3, !replies.items.contains(where:{ $0.title == "Отчёт" }) else {
                throw BuroError("Удаление сняло не то сообщение")
            }
            let reopened = QuickReplies()
            reopened.open(directory:folder)
            guard reopened.items.map(\.title) == Array(QuickReplies.starters.prefix(2)) + ["Сверка итогов"],
                  reopened.items.last?.text.hasSuffix("приложи ссылки.") == true else {
                throw BuroError("После перезапуска справочник отличается от настроек")
            }
            print("PASS · настройки добавляют, правят и удаляют готовые сообщения, отклоняют повтор подписи и переживают перезапуск")
            return
        }
        if quickInsertTest {
            guard let input = editor(host) else { throw BuroError("Поле сообщения недоступно") }
            guard QuickReplies.shared.items.map(\.text) == QuickReplies.starters else {
                throw BuroError("Под полем сообщения нет готовых фраз")
            }
            // Поле ещё не получало фокус: фраза уходит в конец черновика.
            try clickText("Исполняй")
            guard input.string == first.draft + " Исполняй" else {
                throw BuroError("Фраза не дописалась к черновику: " + input.string)
            }
            guard store.board.cards.first(where:{ $0.id == first.id })?.draft == input.string else {
                throw BuroError("Черновик задачи не получил вставленную фразу")
            }
            try enter("Проверь тесты")
            window.makeFirstResponder(input)
            input.setSelectedRange(NSRange(location:7,length:0))
            settle()
            try clickText("Сделай деплой")
            guard input.string == "Проверь Сделай деплой тесты" else {
                throw BuroError("Фраза встала не на место курсора: " + input.string)
            }
            guard input.selectedRange() == NSRange(location:21,length:0) else {
                throw BuroError("Курсор не остался за вставленной фразой")
            }
            // Фокус ушёл из поля, но позиция курсора сохраняется.
            window.makeFirstResponder(nil)
            settle()
            try clickText("Покажи результат")
            guard input.string == "Проверь Сделай деплой Покажи результат тесты" else {
                throw BuroError("Вставка после потери фокуса ушла не туда: " + input.string)
            }
            guard store.board.cards.first(where:{ $0.id == first.id })?.draft == input.string else {
                throw BuroError("Черновик задачи не совпал с полем после вставок")
            }
            print("PASS · кнопки готовых фраз вставляют текст в позицию курсора, дописывают черновик и сохраняют его в задаче")
            return
        }
        if voicePromptTest {
            func fields(_ view: NSView) -> [MessageEditor.Input] {
                (view as? MessageEditor.Input).map { [$0] } ?? view.subviews.flatMap(fields)
            }
            guard let question = fields(host).first(where:{ $0.accessibilityLabel() == "Вопрос или правка" }) else {
                throw BuroError("В редакторе промптов нет поля вопроса")
            }
            try DictationDictionary.shared.save(spelling:"ExampleApp",variants:["ри стокер"])
            try clickText("Диктовать",leftSide:false)
            guard voice.phase == .listening, backend.hints == ["ExampleApp"] else {
                throw BuroError("Диктовка в редакторе промптов началась без словаря")
            }
            backend.receive?("Расскажи про ри стокер")
            settle()
            guard question.string == "Расскажи про ExampleApp" else {
                throw BuroError("Словарь не подставил написание в обсуждении промпта: " + question.string)
            }
            voice.stop()
            print("PASS · словарь диктовки подставляет написание в обсуждении редактора промптов")
            return
        }
        if createLaunchTest {
            let labels = try words().map(\.text).joined(separator:" ")
            guard labels.contains("Создать задачу"), labels.contains("работу") else {
                throw BuroError("В форме новой задачи нет двух кнопок создания: " + labels)
            }
            let brief = "Постановка для немедленного запуска"
            try enter(brief)
            try clickText("в работу",leftSide:false)
            for _ in 0..<50 where createLog.launch == nil { settle(0.1) }
            guard createLog.launch == true else { throw BuroError("Фиолетовая кнопка не запросила отправку задачи в работу") }
            let saved = Workspace(directory:folder,seed:false).board.cards.filter { $0.id != first.id && $0.id != second.id }
            guard saved.count == 1, saved.first?.detail == brief else {
                throw BuroError("Отправка в работу должна сохранить одну новую задачу с постановкой")
            }
            print("PASS · фиолетовая кнопка создаёт задачу и просит отправить её в работу")
            return
        }
        if voiceCreateTest {
            func begin() throws {
                try clickText("Диктовать",leftSide:false)
                guard voice.phase == .listening else { throw BuroError("Диктовка в новой задаче не началась") }
            }
            func create() throws { try clickText("Создать задачу",leftSide:false) }
            try begin()
            try create()
            guard voice.phase == .finishing, voice.sendPending else {
                throw BuroError("Создание не остановило диктовку до появления текста")
            }
            backend.ended?(nil)
            settle()
            guard store.board.cards.count == 2, !voice.sendPending else { throw BuroError("Создана пустая задача") }

            try begin()
            backend.receive?("Черновик задачи")
            settle()
            try create()
            backend.ended?(BuroError("Связь с распознаванием прервана"))
            settle()
            guard store.board.cards.count == 2, editor(host)?.string == "Черновик задачи", voice.issue != nil else {
                throw BuroError("Ошибка распознавания должна сохранить черновик формы")
            }

            try DictationDictionary.shared.save(spelling:"ExampleApp",variants:["ри стокер"])
            try enter("")
            try begin()
            guard backend.hints == ["ExampleApp"] else { throw BuroError("Словарь не передал подсказки форме новой задачи") }
            backend.receive?("Проверить ри стокер")
            settle()
            guard editor(host)?.string == "Проверить ExampleApp" else {
                throw BuroError("Словарь не подставил написание в постановке задачи: " + (editor(host)?.string ?? ""))
            }
            voice.stop()
            print("PASS · словарь диктовки подставляет написание в постановке новой задачи")

            try enter("")
            try begin()
            try create()
            try create()
            guard voice.phase == .finishing, voice.sendPending, backend.finishCount == 3, store.board.cards.count == 2 else {
                throw BuroError("Новая задача должна ждать окончания распознавания после одного запроса")
            }
            let dictated = "Постановка из диктовки с последними словами"
            backend.receive?(dictated)
            backend.ended?(nil)
            settle()
            let saved = Workspace(directory:folder,seed:false).board.cards.filter { $0.id != first.id && $0.id != second.id }
            guard saved.count == 1, saved.first?.title == dictated, saved.first?.detail == dictated,
                  !voice.busy, !voice.sendPending else { throw BuroError("Распознанный текст должен сохраниться в одной новой задаче") }
            guard createLog.launch == false else { throw BuroError("Обычная кнопка не должна отправлять задачу в работу") }
            print("PASS · кнопка создания завершает диктовку, сохраняет последние слова один раз и сохраняет черновик при ошибке")
            return
        }
        if unreadReviewTest {
            func completed(_ card: Card) throws -> Card {
                agents.launch(card,command:"Проверь задачу",store:store)
                guard agents.scheduled(card.id) else { throw BuroError("Проверочный запуск не начался") }
                release.signal()
                let deadline = Date().addingTimeInterval(5)
                while agents.scheduled(card.id) && Date() < deadline { settle(0.1) }
                settle()
                guard let saved = Workspace(directory:folder,seed:false).board.cards.first(where:{ $0.id == card.id }),
                      saved.stage == .review, let result = saved.activity.last, saved.unreadResultID == result.id else {
                    throw BuroError("Завершившийся запуск должен оставить непросмотренный результат: " + card.title)
                }
                return saved
            }
            func checkReview(_ order: [Card], unreadCount: Int) throws {
                let board = try words().filter { $0.box.midX < 0.54 }
                let positions = order.compactMap { card in board.first { $0.text.contains(card.title) }?.box.midY }
                guard positions.count == order.count, positions == positions.sorted(by:>) else {
                    throw BuroError("Неверный порядок карточек на проверке: ожидались \(order.map(\.title)), на доске \(board.map(\.text))")
                }
                let badges = board.filter {
                    !$0.text.contains(where: \.isNumber) &&
                        $0.text.filter(\.isLetter).caseInsensitiveCompare("Непросмотрено") == .orderedSame
                }
                guard badges.count == unreadCount else {
                    throw BuroError("На доске распознано \(badges.count) отметок из \(unreadCount): \(board.map(\.text))")
                }
            }
            guard editor(host)?.string == older.draft else { throw BuroError("Последний открытый чат не восстановился") }
            try checkReview([newest,older,second],unreadCount:2)
            try select(newest)
            let saved = Workspace(directory:folder,seed:false).board.cards
            guard saved.first(where:{ $0.id == newest.id })?.stage == .review,
                  saved.first(where:{ $0.id == newest.id })?.unreadResultID == nil,
                  saved.first(where:{ $0.id == older.id })?.unreadResultID == older.unreadResultID else {
                throw BuroError("Просмотр должен снять отметку только с открытого результата и сохранить этап проверки")
            }
            // Открытая задача остаётся на своём месте: щелчок снимает отметку, но очередь проверки не перестраивается.
            try checkReview([newest,older,second],unreadCount:1)
            let completedInOpenChat = try completed(newest)
            try checkReview([newest,older,second],unreadCount:2)
            try clickText("Отметить просмотренным",leftSide:false)
            guard let reviewed = Workspace(directory:folder,seed:false).board.cards.first(where:{ $0.id == newest.id }),
                  reviewed.stage == .review, reviewed.unreadResultID == nil,
                  reviewed.updated == completedInOpenChat.updated else {
                throw BuroError("Подтверждение просмотра должно снять отметку, сохранив этап и порядок карточки")
            }
            try checkReview([newest,older,second],unreadCount:1)
            _ = try completed(second)
            try checkReview([second,newest,older],unreadCount:2)
            try select(second)
            try checkReview([second,newest,older],unreadCount:1)
            print("PASS · непросмотренные результаты видны и отсортированы после запуска в открытом и фоновом чате, восстановление окна сохраняет отметку, просмотр снимает её и оставляет карточку на месте")
            return
        }
        if CommandLine.arguments.contains("--columns") {
            settle(0.4)
            func onBoard(_ label: String) throws -> Bool {
                try words().contains { $0.text.lowercased().contains(label.lowercased()) && $0.box.midX < 0.5 }
            }
            func folded(_ stage: String) -> Bool { defaults.string(forKey:"collapsedColumns")?.contains(stage) == true }
            guard try onBoard("ALPHA") else { throw BuroError("Задача не видна на доске до сворачивания") }
            try clickText("К разбору",leftSide:true)
            guard folded("К разбору") else { throw BuroError("Щелчок по заголовку не свернул столбец") }
            guard try !onBoard("ALPHA") else { throw BuroError("Свёрнутый столбец показывает задачи") }
            guard let neighbour = try words().first(where:{ $0.text.contains("Ожидают очереди") }) else { throw BuroError("Не найден соседний столбец") }
            // Свёрнутая полоса стоит слева от соседнего столбца: отступ 9, промежуток 8 и половина ширины полосы.
            click(NSPoint(x:neighbour.box.minX*host.bounds.width - 44,y:neighbour.box.midY*host.bounds.height))
            guard !folded("К разбору") else { throw BuroError("Щелчок по свёрнутой полосе не развернул столбец") }
            guard try onBoard("ALPHA") else { throw BuroError("Развёрнутый столбец не вернул задачи") }
            print("PASS · заголовок сворачивает столбец до полосы, повторный щелчок разворачивает его обратно")
            defaults.set(true,forKey:"collapseEmptyColumns")
            settle(0.4)
            let state = (queue:try onBoard("Ожидают очереди"),review:try onBoard("На проверке"),card:try onBoard("OMEGA"),inbox:try onBoard("К разбору"))
            defaults.removeObject(forKey:"collapseEmptyColumns")
            defaults.removeObject(forKey:"collapsedColumns")
            guard !state.queue, state.review, state.card, state.inbox else { throw BuroError("Настройка свернула не те столбцы: \(state)") }
            print("PASS · по настройке сворачиваются только столбцы без задач")
            return
        }
        if CommandLine.arguments.contains("--inflight") {
            try enter("Первое задание")
            try pressReturn()
            guard agents.scheduled(first.id) else { throw BuroError("Первая задача не запустилась") }
            try enter("Уточнение в процессе")
            try pressReturn()
            guard store.board.cards[0].queuedMessages?.first?.text == "Уточнение в процессе",
                  store.board.cards[0].activity.last?.text == "Уточнение в процессе", editor(host)?.string.isEmpty == true else {
                throw BuroError("Поле должно принять уточнение во время запуска и очиститься")
            }
            release.signal()
            release.signal()
            settle(0.6)
            let entries = store.board.cards[0].activity
            guard entries.filter({ $0.label == "Codex" }).count == 2,
                  entries.compactMap(\.sentPrompt).last?.contains("Уточнение в процессе") == true else {
                throw BuroError("Уточнение не запустилось следующим ходом")
            }
            print("PASS · Enter принимает и отправляет уточнение в открытой карточке работающего агента")
            return
        }
        if voiceTest {
            guard let input = editor(host) as? MessageEditor.Input else { throw BuroError("Нет поля для диктовки") }
            let prefix = "📦 Начало. "
            func placeCaret(after prefix: String) throws {
                window.makeFirstResponder(input)
                input.moveToBeginningOfDocument(nil)
                for _ in prefix { input.moveRight(nil) }
                let range = NSRange(location:prefix.utf16.count,length:0)
                guard input.selectedRange() == range else { throw BuroError("Курсор не установлен после «\(prefix)»") }
            }
            func begin(_ draft: String = "Начало", after prefix: String? = nil, replacing fragment: String = "") throws {
                try enter(draft)
                if let prefix {
                    try placeCaret(after:prefix)
                    for _ in fragment { input.moveRightAndModifySelection(nil) }
                }
                click(NSPoint(x:60,y:32))
                guard voice.phase == .listening else { throw BuroError("Диктовка не началась") }
            }
            let draft = "📦 Начало. Старый текст. Конец."
            try begin(draft,after:prefix,replacing:"Старый текст.")
            backend.receive?("  ")
            guard input.string == draft else { throw BuroError("Без распознанных слов выделенный текст должен сохраниться") }
            backend.receive?("Новый")
            settle()
            guard input.string == "📦 Начало. Новый Конец." else { throw BuroError("Диктовка не заменила выделение: \(input.string)") }
            backend.receive?("Новый текст. После паузы.")
            settle()
            guard input.string == "📦 Начало. Новый текст. После паузы. Конец.",
                  input.selectedRange() == NSRange(location:"📦 Начало. Новый текст. После паузы.".utf16.count,length:0),
                  store.board.cards.first(where:{ $0.id == first.id })?.draft == input.string else {
                throw BuroError("Обновление диктовки должно сохранить окружающий текст и поставить курсор после вставки")
            }
            voice.stop()
            try begin(draft,after:prefix)
            backend.receive?("Вставка.")
            settle()
            guard input.string == "📦 Начало. Вставка. Старый текст. Конец." else {
                throw BuroError("Диктовка не вставила текст в позицию курсора: \(input.string)")
            }
            voice.stop()
            try begin(draft)
            try placeCaret(after:prefix)
            backend.receive?("Первая фраза.")
            settle()
            guard input.string == "📦 Начало. Первая фраза. Старый текст. Конец." else {
                throw BuroError("Диктовка не учла перемещение курсора до первого результата: \(input.string)")
            }
            try placeCaret(after:"📦 Начало. Первая фраза. Старый текст. ")
            backend.receive?("Первая фраза. Вторая фраза.")
            settle()
            backend.receive?("Первая фраза. Вторая фраза целиком.")
            settle()
            guard input.string == "📦 Начало. Первая фраза. Старый текст. Вторая фраза целиком. Конец.",
                  store.board.cards.first(where:{ $0.id == first.id })?.draft == input.string else {
                throw BuroError("Диктовка не продолжилась с нового места курсора: \(input.string)")
            }
            voice.stop()
            try begin(draft)
            backend.receive?("Первая фраза.")
            settle()
            input.setSelectedRange((input.string as NSString).range(of:"Старый текст."))
            backend.receive?("Первая фраза.")
            guard input.string == draft + " Первая фраза." else { throw BuroError("Повтор результата не должен удалить выделение") }
            backend.receive?("Первая фраза. Исправление.")
            settle()
            guard input.string == "📦 Начало. Исправление. Конец. Первая фраза." else {
                throw BuroError("Диктовка не заменила выделение во время записи: \(input.string)")
            }
            voice.stop()
            print("PASS · кнопка диктовки заменяет выделенный текст до начала и во время записи, сохраняет соседний текст и обновляет черновик")
            let dictionary = DictationDictionary.shared
            try dictionary.save(spelling:"ExampleApp",variants:["ри стокер","ре сток"])
            try begin(draft,after:prefix)
            guard backend.hints == ["ExampleApp"] else { throw BuroError("Словарь не передал подсказки механизму диктовки") }
            backend.receive?("ри")
            settle()
            backend.receive?("ри стокер")
            settle()
            backend.receive?("ри стокер готов")
            settle()
            guard input.string == "📦 Начало. ExampleApp готов Старый текст. Конец." else {
                throw BuroError("Словарь не подставил написание в уточняемую вставку: " + input.string)
            }
            voice.stop()
            try begin("Напечатано ри стокеры")
            backend.receive?("Открой РИ   СТОКЕР, потом ре сток")
            settle()
            guard input.string == "Напечатано ри стокеры Открой ExampleApp, потом ExampleApp",
                  store.board.cards.first(where:{ $0.id == first.id })?.draft == input.string else {
                throw BuroError("Словарь должен править только распознанные слова: " + input.string)
            }
            voice.stop()
            print("PASS · словарь диктовки подставляет написание в карточке, сохраняет напечатанный текст и передаёт подсказки механизму")

            func sent() -> [String] {
                store.board.cards.first(where:{ $0.id == first.id })?.activity.filter { $0.label == "Поручение" }.map(\.text) ?? []
            }
            for byButton in [false,true] {
                try begin()
                backend.receive?("часть")
                settle()
                if byButton { click(NSPoint(x:host.bounds.width - 60,y:32)) }
                else { try pressReturn() }
                guard voice.sendPending else {
                    throw BuroError(byButton ? "Кнопка не завершила диктовку" : "Enter не завершил диктовку")
                }
                try pressReturn()
                let expectedCount = byButton ? 1 : 0
                guard voice.sendPending, voice.phase == .finishing, sent().count == expectedCount,
                      backend.finishCount == expectedCount + 1 else {
                    throw BuroError("Диктовка должна завершиться перед единственной отправкой")
                }
                backend.receive?("часть и последние слова")
                backend.ended?(nil)
                release.signal()
                settle(0.45)
                guard sent() == Array(repeating:"Начало часть и последние слова",count:expectedCount + 1),
                      !voice.busy, !voice.sendPending else { throw BuroError("Последние слова не попали в отправленное сообщение") }
            }
            try begin()
            backend.receive?("черновик")
            try pressReturn()
            backend.ended?(BuroError("Связь с распознаванием прервана"))
            settle()
            guard sent().count == 2, input.string == "Начало черновик", voice.issue != nil, !voice.sendPending else {
                throw BuroError("Ошибка распознавания должна вернуть черновик в редактирование")
            }
            print("PASS · Enter и кнопка завершают диктовку, отправляют последние слова один раз и сохраняют черновик при ошибке")
            return
        }
        guard let input = editor(host), let scroll = input.enclosingScrollView,
              let font = input.font, let layout = input.layoutManager else { throw BuroError("Не удалось измерить поле сообщения") }
        let viewportHeight = scroll.contentSize.height
        let lineHeight = layout.defaultLineHeight(for:font)
        try enter(Array(repeating:"Строка",count:5).joined(separator:"\n"))
        let fiveLines = scroll.contentSize.height
        guard fiveLines >= viewportHeight + lineHeight else { throw BuroError("Поле не выросло до пяти строк, высота \(fiveLines), исходная \(viewportHeight)") }
        try pressReturn(shift:true)
        guard scroll.contentSize.height > fiveLines else { throw BuroError("Пустая строка после Shift+Enter должна увеличить высоту") }
        try enter(String(repeating:"Длинная строка без явного перевода. ",count:40))
        guard scroll.contentSize.height > fiveLines else { throw BuroError("Автоматический перенос не увеличил высоту") }
        try enter(Array(repeating:"Строка",count:40).joined(separator:"\n"))
        let cappedHeight = scroll.contentSize.height
        try enter(Array(repeating:"Строка",count:50).joined(separator:"\n"))
        guard scroll.contentSize.height == cappedHeight, input.bounds.height > cappedHeight else {
            throw BuroError("Длинное сообщение должно прокручиваться внутри поля")
        }
        try enter("Коротко")
        guard scroll.contentSize.height == viewportHeight else { throw BuroError("Поле не уменьшилось после удаления текста") }
        print("PASS · рост при переносах и Shift+Enter, уменьшение и прокрутка длинного черновика")
        if CommandLine.arguments.contains("--editor") {
            try enter("📦 Начало. Конец.")
            let caret = NSRange(location:("📦 Начало. " as NSString).length,length:0)
            input.setSelectedRange(caret)
            guard let receive = (input as? MessageEditor.Input)?.dictationReceiver() else {
                throw BuroError("Не удалось начать тестовую диктовку в поле")
            }
            receive("Вставка")
            settle()
            receive("Вставка после паузы.")
            settle()
            guard input.string == "📦 Начало. Вставка после паузы. Конец.",
                  input.selectedRange().location == ("📦 Начало. Вставка после паузы. " as NSString).length,
                  store.board.cards.first(where:{ $0.id == first.id })?.draft == input.string else {
                throw BuroError("Диктовка должна обновить только вставку и сохранить черновик с курсором после неё")
            }
            print("PASS · распознанный текст вставляется в середину реального поля ввода")
            try enter(Array(repeating:"Строка",count:7).joined(separator:"\n"))
            try pressReturn()
            release.signal()
            settle()
            guard input.string.isEmpty, scroll.contentSize.height == viewportHeight else {
                throw BuroError("Поле должно вернуться к исходной высоте после отправки")
            }
            print("PASS · очистка и возврат к исходной высоте после Enter")
            return
        }
        try select(first)
        var updates = 0
        let observation = store.objectWillChange.sink { updates += 1 }
        try enter("Черновик первой задачи")
        guard updates == 0 else { throw BuroError("Набор черновика обновил доску") }
        observation.cancel()
        try select(second)
        guard editor(host)?.string == "OMEGA" else { throw BuroError("Чужой черновик во второй задаче") }
        try enter("Первая строка")
        try pressReturn(shift:true)
        guard editor(host)?.string == "Первая строка\n", !agents.scheduled(second.id) else {
            throw BuroError("Shift+Enter должен добавить перевод строки")
        }
        let secondInput = editor(host)!
        secondInput.insertText("Вторая строка",replacementRange:secondInput.selectedRange())
        settle()
        try pressReturn()
        guard agents.scheduled(second.id),
              store.board.cards.first(where:{ $0.id == second.id })?.activity.contains(where:{ $0.label == "Поручение" && $0.text == "Первая строка\nВторая строка" }) == true else {
            throw BuroError("Enter не отправил текст второй задачи")
        }
        try select(first)
        guard editor(host)?.string == "Черновик первой задачи", agents.scheduled(second.id) else { throw BuroError("Переключение потеряло черновик или прервало запуск") }
        release.signal()
        settle(0.45)
        guard store.board.cards.first(where:{ $0.id == second.id })?.activity.last?.text == "Ответ для второй задачи",
              store.board.cards.first(where:{ $0.id == first.id })?.activity.isEmpty == true else { throw BuroError("Ответ попал в другую карточку") }
        try select(second)
        let disk = Workspace(directory:folder,seed:false)
        guard disk.board.cards.first(where:{ $0.id == first.id })?.draft == "Черновик первой задачи" else { throw BuroError("Черновик не сохранён на диск") }
        print("PASS · Две карточки выбраны на доске, правая панель обновилась, набранный текст и фоновый ответ принадлежат правильным задачам")
    }
}
