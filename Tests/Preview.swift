import AppKit
import SwiftUI
import PDFKit

/// Галерея вложений карточки и окно просмотра: место под плитки, тип содержимого и переходы между файлами.
@MainActor private func checkDocumentGallery(store: Workspace,project: Project,area: UUID,temp: URL) throws {
    func views<T:NSView>(_ view: NSView,of type: T.Type) -> [T] {
        (view as? T).map { [$0] } ?? view.subviews.flatMap { views($0,of:type) }
    }
    let picture = temp.appendingPathComponent("Схема.png")
    let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:8,pixelsHigh:5,bitsPerSample:8,samplesPerPixel:4,
                                  hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    bitmap.setColor(NSColor(deviceRed:0.2,green:0.6,blue:0.5,alpha:1),atX:0,y:0)
    try bitmap.representation(using:.png,properties:[:])!.write(to:picture)
    let sheet = temp.appendingPathComponent("Акт приёмки.pdf")
    let data = NSMutableData()
    var media = CGRect(x:0,y:0,width:200,height:120)
    let drawing = CGContext(consumer:CGDataConsumer(data:data as CFMutableData)!,mediaBox:&media,nil)!
    drawing.beginPDFPage(nil)
    drawing.setFillColor(CGColor(red:0.2,green:0.5,blue:0.4,alpha:1))
    drawing.fill(CGRect(x:10,y:10,width:80,height:50))
    drawing.endPDFPage()
    drawing.closePDF()
    try (data as Data).write(to:sheet)

    let card = store.board.cards[0]
    let records = try TaskDocuments.copy([AttachmentInput(file:picture),AttachmentInput(file:sheet)],
                                         to:TaskDocuments.directory(workspace:store.file,card:card.id))
    store.edit(card.id) { $0.documents = records }
    let items = store.viewerItems(store.board.cards[0].documents,for:store.board.cards[0])
    guard items.map(\.name) == ["Схема.png","Акт приёмки.pdf"], items.map(\.kind) == [.image,.pdf] else {
        throw BuroError("Вложения карточки разобраны неверно: \(items.map(\.name))")
    }

    let blank = NSHostingView(rootView:CardFiles(store:store,card:Card(project:project.id,area:area,title:"Без файлов")).frame(width:520))
    let filled = NSHostingView(rootView:CardFiles(store:store,card:store.board.cards[0]).frame(width:520))
    for view in [blank,filled] { view.layoutSubtreeIfNeeded() }
    RunLoop.current.run(until:Date().addingTimeInterval(0.3))
    for view in [blank,filled] { view.layoutSubtreeIfNeeded() }
    guard filled.fittingSize.height > blank.fittingSize.height+60 else {
        throw BuroError("Галерея документов не заняла места: \(filled.fittingSize) против \(blank.fittingSize)")
    }

    DocumentViewerWindow.open(items,startAt:items[0].id)
    guard let viewer = DocumentViewerWindow.shown, let window = viewer.window, let root = window.contentView else {
        throw BuroError("Окно просмотра не открылось")
    }
    RunLoop.current.run(until:Date().addingTimeInterval(0.2))
    guard window.title == "Схема.png · 1 из 2" else { throw BuroError("Заголовок просмотра: " + window.title) }
    let imageViews = views(root,of:NSImageView.self).count
    guard imageViews > 0 else { throw BuroError("Изображение не показано в просмотре") }
    let steps = views(root,of:NSButton.self)
    guard let forward = steps.first(where:{ $0.accessibilityLabel() == "Следующий документ" }),
          let back = steps.first(where:{ $0.accessibilityLabel() == "Предыдущий документ" }) else {
        throw BuroError("В окне просмотра нет переходов по вложениям")
    }
    guard forward.isEnabled, !back.isEnabled else { throw BuroError("Переходы доступны неверно на первом документе") }
    forward.performClick(nil)
    RunLoop.current.run(until:Date().addingTimeInterval(0.2))
    guard viewer.model.index == 1, window.title == "Акт приёмки.pdf · 2 из 2" else {
        throw BuroError("Переход не сменил документ: " + window.title)
    }
    guard back.isEnabled, !forward.isEnabled else { throw BuroError("Переходы доступны неверно на последнем документе") }
    guard views(root,of:PDFView.self).first?.document?.pageCount == 1 else { throw BuroError("PDF не показан в просмотре") }
    guard views(root,of:NSImageView.self).count < imageViews else { throw BuroError("Прежнее изображение осталось в окне") }
    DocumentViewerWindow.open(items,startAt:items[0].id)
    guard DocumentViewerWindow.shown === viewer, viewer.model.index == 0 else { throw BuroError("Второе открытие создало лишнее окно") }
    window.close()
    guard DocumentViewerWindow.shown == nil else { throw BuroError("Окно просмотра не освободилось") }
    print("PASS · галерея вложений с плитками и окно просмотра с переходом между изображением и PDF")
}

@main struct Preview {
    @MainActor static func main() throws {
        let temp = ScratchDirectory.root.appendingPathComponent("buro-render-"+UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:temp) }
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.appearance = NSAppearance(named:.darkAqua)
        let store = Workspace(directory:temp,seed:false)
        let variant = CommandLine.arguments.last
        let checkChat = variant == "chat" || variant == "chat-wide" || variant == "chat-narrow"
        let project = Project(name:"Демонстрационный проект",folder:temp.path)
        let support = project.areas[0].id
        var card = Card(project:project.id,area:support,title:"Уточнить причину расхождения",reference:"ДЕМО-12")
        card.detail = "Сверить поступление с документом приёмки и подготовить ответ складу."
        card.activity = [Activity(label:"Поручение",text:"Что уже известно по расхождению?"),
                         Activity(label:"Codex",text:"По документу ожидается 24 коробки. В акте приёмки отмечены 23. Для ответа складу осталось сверить последнюю коробку по номеру поставки.",requestedModel:card.model(for:.codex))]
        if checkChat {
            card.activity.insert(Activity(label:"Поручение",text:String(repeating:"Предыдущее поручение.\n\n",count:20)),at:0)
            card.activity[2].text = """
                ### Что удалось выяснить

                В акте указаны **23 коробки**. В документе их 24.

                | Работа | Трудоёмкость |
                |---|---|
                | Проверка количества коробок по акту и накладной | 3–5 |
                | Подключение складов с проверками | 6–9 |
                | Полный объём работ | 18–28 |

                ```text
                Проверить последнюю коробку
                ```

                Итог сверки.
                """
        }
        card.source = "ticket:example"; card.feedGroup = "Поддержка"; card.feedOpen = true; card.feedTurn = .support
        card.ticketInfo = TicketInfo(status:"created",created:"2026-11-27T09:20:00+02:00",assignee:"Анна",requester:"Александр")
        card.ticketPosts = [
            TicketPost(id:1,author:"Александр",actor:"user",visibility:"public",date:"2026-11-27T09:20:00+02:00",body:"В акте указаны **23 коробки**. Помогите сверить приход.\n\n### Что проверили\n\n- Номер документа совпадает.\n- Одной коробки нет в акте.",files:[]),
            TicketPost(id:2,author:"Анна",actor:"support",visibility:"internal",date:"2026-11-27T09:40:00+02:00",body:"> Сверить накладную и акт.\n\nПроверяем строку с артикулом `DEMO-23`.",files:[])]
        store.change { board in
            board.projects = [project]
            board.cards = [card,
                Card(project:project.id,area:project.areas[1].id,title:"Обновить форму приёмки",reference:"ДЕМО-14"),
                Card(project:project.id,area:support,title:"Проверить черновик ответа",reference:"ДЕМО-9",stage:.review),
                Card(project:project.id,area:project.areas[2].id,title:"Подготовить описание продукта",reference:"ДЕМО-5",stage:.done)]
        }
        let agents = Agents { _,_,_,_,_,progress in progress("Анализирует задачу"); Thread.sleep(forTimeInterval:4); return "Демонстрация" }
        if variant != "support" && variant != "settings" && variant != "attachments" && variant != "background" && !checkChat {
            agents.launch(card,command:"Проверить расхождение",writing:false,store:store)
        }
        let isEditor = CommandLine.arguments.last == "editor"
        var profile = project.areas[0]; profile.team = .peerReview; profile.portrait = "iris"
        let content: AnyView
        if variant == "chat-wide" || variant == "chat-narrow" {
            content = AnyView(CardDetail(store:store,agents:agents,voice:Voice(),project:project,card:card)
                .background(Color.paper).foregroundStyle(Color.ink))
        }
        else if variant == "support" || checkChat { content = AnyView(Desk(store:store,agents:agents,initialArea:support,initialCard:card.id)) }
        else if variant == "settings" {
            try DictationDictionary.shared.save(spelling:"ExampleApp",variants:["ри стокер","ре сток"])
            try DictationDictionary.shared.save(spelling:"Командный центр",variants:["командный центре"])
            content = AnyView(ProfileSettings(profile:store.profile,store:store))
        }
        else if variant == "background" {
            store.setBackdrop(ProjectBackdrop(preset:"dark-sea"),for:project.id)
            content = AnyView(ProjectBackgroundPanel(store:store))
        }
        else if variant == "mobile" {
            let bridge = MobileBridge(defaults:UserDefaults(suiteName:"buro-preview-" + UUID().uuidString)!)
            bridge.attach(store:store,agents:agents)
            bridge.start()
            content = AnyView(MobileAccessPanel(bridge:bridge))
        }
        else if variant == "agent" { content = AnyView(AreaForm(existing:profile){ _ in }) }
        else if variant == "attachments" { content = AnyView(Desk(store:store,agents:agents,initialCard:card.id)) }
        else if variant == "create" { content = AnyView(CardForm(project:project,area:support,voice:Voice()){ _,_,_,_,_ in }) }
        else { content = isEditor ? AnyView(PromptEditor(store:store,project:project,agent:project.areas[0],voice:Voice())) : AnyView(Desk(store:store,agents:agents,initialCard:card.id)) }
        let view = content.preferredColorScheme(.dark).environment(\.locale,Locale(identifier:"ru_RU")).tint(Color.pine)
        let frame = variant == "chat-wide" ? NSRect(x:0,y:0,width:1646,height:1050) :
            variant == "chat-narrow" ? NSRect(x:0,y:0,width:450,height:820) :
            variant == "settings" ? NSRect(x:0,y:0,width:400,height:420) :
            variant == "mobile" ? NSRect(x:0,y:0,width:560,height:700) :
            variant == "background" ? NSRect(x:0,y:0,width:560,height:620) :
            NSRect(x:0,y:0,width:isEditor ? 950 : (variant == "small" ? 1050 : 1800),height:isEditor ? 610 : (variant == "small" ? 700 : 910))
        let host = NSHostingView(rootView:view)
        let window = NSWindow(contentRect:frame,styleMask:[.borderless],backing:.buffered,defer:false)
        host.frame = frame
        window.contentView = host
        window.setFrame(frame,display:false)
        window.displayIfNeeded()
        RunLoop.current.run(until:Date().addingTimeInterval(0.4))
        host.layoutSubtreeIfNeeded()
        if variant == "create" || variant == "attachments" {
            func editor(_ view:NSView) -> MessageEditor.Input? {
                if let input = view as? MessageEditor.Input { return input }
                return view.subviews.lazy.compactMap(editor).first
            }
            guard let input = editor(host) else { throw BuroError("Поле для вставки не найдено") }
            let board = NSPasteboard.withUniqueName()
            defer { board.releaseGlobally() }
            let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:3,pixelsHigh:3,bitsPerSample:8,samplesPerPixel:4,
                                          hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
            let png = bitmap.representation(using:.png,properties:[:])!
            board.setData(png,forType:.png)
            guard input.readSelection(from:board), input.string.isEmpty,
                  input.acceptableDragTypes.contains(.fileURL) && input.acceptableDragTypes.contains(.png) else { throw BuroError("Не удалось вставить изображение") }
            let file = temp.appendingPathComponent("Акт.txt"); try Data("Акт".utf8).write(to:file)
            board.clearContents(); board.writeObjects([file as NSURL])
            guard input.readSelection(from:board),input.string.isEmpty else { throw BuroError("Не удалось вставить документ Finder") }
            board.clearContents(); board.setString("Текст из буфера",forType:.string)
            window.makeFirstResponder(input)
            guard input.readSelection(from:board), input.string.contains("Текст из буфера") else { throw BuroError("Не сохранилась текстовая вставка") }
            if variant == "attachments" {
                for _ in 0..<80 where (store.board.cards.first?.draftDocuments?.count ?? 0) != 2 {
                    RunLoop.current.run(until:Date().addingTimeInterval(0.05))
                }
                guard let files = store.board.cards.first?.draftDocuments, Set(files.map(\.name)) == ["Изображение.png","Акт.txt"] else { throw BuroError("Вложения перепутаны") }
                try checkDocumentGallery(store:store,project:project,area:support,temp:temp)
            }
            RunLoop.current.run(until:Date().addingTimeInterval(0.25)); host.layoutSubtreeIfNeeded()
            print("PASS · поле принимает PNG, файл Finder и текст через отдельный тестовый буфер")
        }
        if checkChat {
            func findTranscript(_ view: NSView) -> TranscriptTextView? {
                if let text = view as? TranscriptTextView, text.string.contains("Итог сверки.") { return text }
                return view.subviews.lazy.compactMap(findTranscript).first
            }
            guard let transcript = findTranscript(host) else { throw BuroError("Переписка не найдена") }
            let text = transcript.string as NSString
            let manager = transcript.layoutManager!
            func cell(_ value: String) -> CGRect {
                let range = text.range(of:value)
                precondition(range.location != NSNotFound)
                let glyph = manager.glyphRange(forCharacterRange:range,actualCharacterRange:nil).location
                return manager.lineFragmentRect(forGlyphAt:glyph,effectiveRange:nil)
            }
            let description = cell("Подключение складов с проверками")
            let estimate = cell("18–28")
            let minimumDescription = min(155,transcript.bounds.width*0.34)
            guard description.width >= minimumDescription, estimate.width >= 74, estimate.minX > description.minX+110 else {
                throw BuroError("Таблица сжалась. \(description), \(estimate)")
            }
            let wordGlyphs = manager.glyphRange(forCharacterRange:text.range(of:"Подключение"),actualCharacterRange:nil)
            let wordEnd = manager.lineFragmentRect(forGlyphAt:NSMaxRange(wordGlyphs)-1,effectiveRange:nil).minY
            guard wordEnd == description.minY else { throw BuroError("Таблица разбила слово между строками") }
            let ownRange = text.range(of:"Что уже известно по расхождению?")
            let ownGlyph = manager.glyphRange(forCharacterRange:ownRange,actualCharacterRange:nil).location
            let ownX = manager.lineFragmentRect(forGlyphAt:ownGlyph,effectiveRange:nil).minX + manager.location(forGlyphAt:ownGlyph).x
            guard (transcript.bounds.width < 600 || ownX > transcript.bounds.width*0.47),
                  description.width+estimate.width > min(transcript.bounds.width*0.57,720) else {
                throw BuroError("Переписка рассчитана для неверной ширины. Реплика x=\(ownX), \(description), \(estimate), ширина: \(transcript.bounds.width)")
            }
            print("PASS · ширина столбцов \(Int(description.width)) и \(Int(estimate.width)) при ширине окна \(Int(frame.width))")
            let clipboard = NSPasteboard.withUniqueName()
            defer { clipboard.releaseGlobally() }
            for i in transcript.decorations.indices {
                let box = transcript.messageFrame(i)!
                transcript.trackMessage(at:NSPoint(x:box.midX,y:box.minY+10))
                precondition(transcript.hovered == i && !transcript.copyButton.isHidden)
                let action = transcript.copyButton.frame
                transcript.trackMessage(at:NSPoint(x:action.midX,y:action.midY))
                precondition(transcript.hovered == i && transcript.copyMessage(at:i,to:clipboard))
                precondition(clipboard.string(forType:.string) == transcript.decorations[i].copyText)
            }
            transcript.trackMessage(at:NSPoint(x:-200,y:0))
            precondition(transcript.copyButton.isHidden)
            print("PASS · копирование отдельной реплики WMS, пользователя и агента из-под сообщения")
            let start = text.range(of:"Что уже известно по расхождению?").location
            let end = NSMaxRange(text.range(of:"Итог сверки."))
            precondition(start != NSNotFound && end > start)
            guard transcript.visibleRect.minY > 100, transcript.visibleRect.maxY >= transcript.bounds.maxY-35 else {
                throw BuroError("Чат не прокрутился до последних сообщений. \(transcript.visibleRect) из \(transcript.bounds)")
            }
            transcript.setSelectedRange(NSRange(location:start,length:end-start))
            let paste = NSPasteboard.withUniqueName()
            defer { paste.releaseGlobally() }
            precondition(transcript.writeSelection(to:paste,types:transcript.writablePasteboardTypes))
            precondition(paste.string(forType:.string)?.contains("23 коробки") == true)
            transcript.setSelectedRange(NSRange(location:0,length:0))
            print("PASS · открытие длинной переписки внизу и копирование реплик обоих участников")
        }
        guard let bitmap = host.bitmapImageRepForCachingDisplay(in:host.bounds) else { throw BuroError("Нет буфера снимка") }
        host.cacheDisplay(in:host.bounds,to:bitmap)
        try bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:CommandLine.arguments[1]))
        print("SwiftUI snapshot: \(bitmap.pixelsWide) × \(bitmap.pixelsHigh)")
        if variant == "chat" {
            func transcript(_ root: NSView) -> TranscriptTextView? {
                if let text = root as? TranscriptTextView, !text.decorations.isEmpty { return text }
                return root.subviews.lazy.compactMap(transcript).first
            }
            func settle() {
                RunLoop.current.run(until:Date().addingTimeInterval(0.3))
                host.layoutSubtreeIfNeeded()
            }
            store.edit(card.id) { $0.activity.append(Activity(label:"Codex",text:String(repeating:"Уточнение.\n\n",count:6))) }
            settle()
            guard let text = transcript(host), text.visibleRect.maxY >= text.bounds.maxY-35 else {
                let current = transcript(host)
                throw BuroError("Чат не показал новый ответ. \(String(describing:current?.visibleRect)) из \(String(describing:current?.bounds))")
            }
            guard let scroll = text.enclosingScrollView else { throw BuroError("Не найден контейнер прокрутки") }
            scroll.contentView.scroll(to:NSPoint(x:0,y:190))
            scroll.reflectScrolledClipView(scroll.contentView)
            settle()
            let readingPosition = scroll.contentView.bounds.minY
            guard abs(readingPosition-190) < 10 else { throw BuroError("Не удалось переместиться к ранней переписке") }
            store.edit(card.id) { $0.activity.append(Activity(label:"Codex",text:"Ещё один ответ.")) }
            settle()
            guard abs(scroll.contentView.bounds.minY-readingPosition) < 10 else { throw BuroError("Новый ответ сбросил положение чтения") }
            print("PASS · следование за новым ответом внизу и сохранение позиции при чтении истории")
        }
    }
}
