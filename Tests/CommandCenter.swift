import Foundation
import AppKit
import SwiftUI
import CoreMedia
import AVFoundation
import PDFKit

@MainActor
func checkCommandCenter() async throws {
    let tmp = ScratchDirectory.root.appendingPathComponent("command-center-test-"+UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:tmp) }
    let store = Workspace(directory:tmp,seed:false)
    var permissionPrompts = 0
    let requestPermission = { permissionPrompts += 1; return true }
    for state in [AVAuthorizationStatus.notDetermined, .authorized, .authorized, .denied, .restricted] {
        let ok = await Voice.microphoneAllowed(status:state,request:requestPermission)
        precondition(ok == (state == .authorized || state == .notDetermined))
    }
    precondition(permissionPrompts == 1)
    try await checkHandoff(in:tmp.appendingPathComponent("handoff"))
    try await checkPreparedHandoff(in:tmp.appendingPathComponent("prepared-handoff"))
    try await checkNewCardLaunch(in:tmp.appendingPathComponent("new-card-launch"))
    try await checkTokenUsage(in:tmp.appendingPathComponent("tokens"))
    try checkUsageStatistics()
    print("PASS · однократный запрос микрофона и передача в обе стороны")
    let avatarURL = tmp.appendingPathComponent("avatar.png")
    let avatar = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:2,pixelsHigh:2,bitsPerSample:8,samplesPerPixel:4,
                                  hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    avatar.setColor(NSColor(deviceRed:0.1,green:0.7,blue:0.7,alpha:1),atX:0,y:0)
    try avatar.representation(using:.png,properties:[:])!.write(to:avatarURL)
    try await checkAgentPreferencesAndAttachments(in:tmp.appendingPathComponent("agents"),image:avatarURL)
    try store.profile.importPhoto(from:avatarURL)
    let mine = Activity(label:"Поручение",text:"Моя реплика").markdownSection(area:nil,profile:store.profile)
    let reply = Activity(label:"Codex",text:"Ответ агента",authorName:"Марк").markdownSection(area:nil,profile:store.profile)
    let (readable,decorations,_) = MarkdownDocument.render([mine,reply],width:650)
    precondition(mine.bubble?.speaker == .user && mine.bubble?.image != nil)
    precondition(reply.bubble?.speaker == .agent && reply.title.contains("Марк"))
    precondition(decorations.count == 2 && readable.string.contains("Моя реплика\nМарк"))
    let starts = decorations.map { readable.attribute(.paragraphStyle,at:$0.characters.location,effectiveRange:nil) as! NSParagraphStyle }
    precondition(starts[0].headIndent > starts[1].headIndent)
    let ownWidth = 650 - starts[0].headIndent + starts[0].tailIndent
    let agentWidth = 650 - starts[1].headIndent + starts[1].tailIndent
    precondition(ownWidth < 300 && agentWidth > 450)
    try checkReplyImages(in:tmp,source:avatarURL,profile:store.profile)
    try checkReplyFileReferences(in:tmp,profile:store.profile)
    let asked = Activity(label:"Codex",text:"Начало.\n\n> [!ВОПРОС]\n> Какой вариант выбрать?\n\nКонец.",authorName:"Марк")
        .markdownSection(area:nil,profile:store.profile)
    let (withQuestion,_,panels) = MarkdownDocument.render([asked],width:650)
    precondition(panels.count == 1 && !withQuestion.string.contains("[!ВОПРОС]"))
    precondition((withQuestion.string as NSString).substring(with:panels[0].characters) == "Вопрос\nКакой вариант выбрать?")
    let blocking = Activity(label:"Codex",text:"Что проверено.\n\n> [!ВОПРОС]\n> Какой вариант выбрать?",role:"Вопрос",authorName:"Марк")
        .markdownSection(area:nil,profile:store.profile)
    precondition(blocking.question)
    let (waiting,_,waitingPanels) = MarkdownDocument.render([blocking],width:650)
    precondition(waitingPanels.count == 1 && waiting.string.contains("Что проверено."))
    precondition((waiting.string as NSString).substring(with:waitingPanels[0].characters) == "Какой вариант выбрать?")
    precondition(waitingPanels[0].leading > 0 && waitingPanels[0].trailing > 0)
    print("PASS · вопрос агента выделен отдельной панелью")
    precondition(Workspace(directory:tmp,seed:false).profile.photo != nil)
    try store.profile.removePhoto()
    precondition(Workspace(directory:tmp,seed:false).profile.photo == nil)
    print("PASS · стороны реплик и сохранение фото профиля")
    var project = Project(name:"Тест",folder:tmp.path)
    project.areas[1].team = .peerReview
    project.areas[1].reviewWorker = .claude
    store.change { $0.projects = [project] }
    let body = String(repeating:"Большой текст\n",count:5100)+"КОНЕЦ"
    var original = Card(project:project.id,area:project.areas[1].id,title:"Проверка макета",detail:body)
    original.setModel("gpt-test",for:.codex)
    original.setModel("sonnet",for:.claude)
    original.setEffort(.xhigh,for:.codex)
    original.setEffort(.high,for:.claude)
    for engine in Engine.allCases {
        let cmd = LocalCLI.args(engine,writing:false,model:original.model(for:engine),effort:original.effort(for:engine))
        precondition(cmd.firstIndex(of:"--model").map { cmd[$0+1] } == original.model(for:engine))
        if engine == .codex { precondition(cmd.contains("model_reasoning_effort=\"xhigh\"")) }
        else { precondition(cmd.firstIndex(of:"--effort").map { cmd[$0+1] } == "high") }
        let hurried = LocalCLI.args(engine,writing:false,model:original.model(for:engine),
                                    speed:engine == .codex ? .ultra : .fast)
        if engine == .codex { precondition(hurried.contains("service_tier=\"ultrafast\"")) }
        else { precondition(hurried.firstIndex(of:"--settings").map { hurried[$0+1].contains("fastMode") } == true) }
        precondition(!LocalCLI.args(engine,writing:false,model:original.model(for:engine)).joined().contains("service_tier"))
    }
    // Ускорение и список подтверждений Claude Code живут в одном слое `--settings`.
    let asking = LocalCLI.args(.claude,writing:true,speed:.fast,access:AgentRunAccess(writing:true,approvals:.onRequest))
    let layer = asking.firstIndex(of:"--settings").map { asking[$0+1] } ?? ""
    precondition(asking.filter { $0 == "--settings" }.count == 1)
    precondition(layer.contains("fastMode") && layer.contains("\"ask\"") && layer.contains("WebSearch"))
    precondition(!LocalCLI.args(.claude,writing:true,access:AgentRunAccess(writing:true,approvals:.onRequest)).joined().contains("fastMode"))
    // Fast mode есть только у Opus, поэтому карточка на другой модели теряет выбранный тариф.
    precondition(ChatModels.speeds(for:.claude,model:"opus") == [.fast] && ChatModels.speeds(for:.claude,model:"sonnet").isEmpty)
    var hurry = original
    hurry.setModel("opus",for:.claude)
    hurry.setSpeed(.fast,for:.claude)
    precondition(hurry.speed(for:.claude) == .fast)
    hurry.setModel("sonnet",for:.claude)
    precondition(hurry.speed(for:.claude) == nil && hurry.speedChoice(for:.claude) == .inherit)
    var quick = project.areas[1]
    quick[defaultsFor:.claude] = AgentModelDefaults(model:"opus",speed:.fast)
    var inheriting = Card(project:project.id,area:quick.id,title:"Скорость")
    precondition(inheriting.speed(for:.claude,area:quick) == .fast && inheriting.speedChoice(for:.claude) == .inherit)
    inheriting.chooseSpeed(.standard,for:.claude)
    precondition(inheriting.speed(for:.claude,area:quick) == nil && inheriting.speedChoice(for:.claude) == .standard)
    var speedState = AgentOutput()
    _ = speedState.consume(Data(#"{"type":"system","subtype":"init","fast_mode_state":"off","fast_mode_disabled_reason":"cooldown"}"#.utf8),engine:.claude)
    precondition(speedState.fastMode == false)
    _ = speedState.consume(Data(#"{"type":"system","subtype":"init","fast_mode_state":"on"}"#.utf8),engine:.claude)
    precondition(speedState.fastMode == true)
    precondition(Activity(label:"Codex",text:"",requestedSpeed:.ultra,speedApplied:false).heading.contains(L("Скорость не включена")))
    precondition(!Activity(label:"Codex",text:"",requestedSpeed:.ultra,speedApplied:true).heading.contains(L("Скорость не включена")))
    print("PASS · тариф скорости доходит до CLI и сбрасывается на модели без ускорения")
    var parsed = AgentOutput()
    _ = parsed.consume(Data(#"{"type":"assistant","message":{"model":"claude-test-exact","content":[]}}"#.utf8),engine:.claude)
    precondition(parsed.model == "claude-test-exact")
    let source = tmp.appendingPathComponent("Требования с пробелами.txt")
    try Data("материал".utf8).write(to:source)
    let dropped = try await DocumentPicker.fileURL(from:NSItemProvider(object:source as NSURL))
    precondition(dropped.standardizedFileURL.path == source.standardizedFileURL.path)
    try await store.saveDocuments([dropped],for:original,creating:true)
    let timestamp = store.board.cards[0].updated
    var boardChanges = 0
    let observation = store.objectWillChange.sink { boardChanges += 1 }
    for value in ["Ц","Цц","Ццц","Черновик до паузы"] { store.setDraft(value,for:original.id) }
    precondition(boardChanges == 0 && store.board.cards[0].updated == timestamp)
    store.flushDrafts()
    precondition(Workspace(directory:tmp,seed:false).board.cards[0].draft == "Черновик до паузы")
    observation.cancel()
    print("PASS · набор черновика сохраняется, не обновляя доску и порядок карточек")
    try FileManager.default.removeItem(at:source)
    let reloaded = Workspace(directory:tmp,seed:false)
    let card = reloaded.board.cards[0]
    precondition(card.effort(for:.codex) == .xhigh && card.effort(for:.claude) == .high)
    let doc = card.documents![0]
    let path = doc.url(in:TaskDocuments.directory(workspace:store.file,card:card.id))
    let savedText = try String(contentsOf:path,encoding:.utf8)
    precondition(savedText == "материал" && card.detail == body)
    try await checkDocumentViewer(in:tmp.appendingPathComponent("viewer"))
    final class Trace { var calls: [(Engine,Bool,String)] = [] }
    let trace = Trace()
    let agents = Agents { job,engine,_,prompt,write,_ in
        precondition(job.attachments != nil && job.requestedModel == original.model(for:engine))
        precondition(job.requestedEffort == original.effort(for:engine))
        trace.calls.append((engine,write,prompt))
        return trace.calls.count == 1 ? "РАБОТА-ГОТОВА" : "РЕЦЕНЗИЯ-ГОТОВА"
    }
    let otherProject = Project(name:"Соседний проект",folder:tmp.path)
    precondition(reloaded.change { $0.projects.append(otherProject) })
    precondition(reloaded.board.projectStatus(for:project.id) == nil)
    agents.launch(card,command:"Выполни поручение",writing:true,store:reloaded)
    precondition(reloaded.board.projectStatus(for:project.id) == .running)
    precondition(reloaded.board.projectStatus(for:otherProject.id) == nil)
    for _ in 0..<400 where agents.busy { try await Task.sleep(nanoseconds:10_000_000) }
    precondition(trace.calls.map(\.0) == [.claude,.codex] && trace.calls.map(\.1) == [true,false])
    precondition(trace.calls.allSatisfy { $0.2.contains(path.path) && $0.2.contains("КОНЕЦ") })
    precondition(trace.calls[1].2.contains("РАБОТА-ГОТОВА") && trace.calls[1].2.contains("Ты рецензент"))
    let outputs = reloaded.board.cards[0].activity.filter { $0.role != nil }
    precondition(outputs.map(\.role) == ["Работа","Рецензия"] && outputs[0].runID == outputs[1].runID)
    precondition(outputs.map(\.requestedModel) == ["sonnet","gpt-test"])
    precondition(outputs.map(\.requestedEffort) == [.high,.xhigh])
    let unreadStore = Workspace(directory:tmp,seed:false)
    let unreadCard = unreadStore.board.cards[0]
    precondition(unreadCard.unreadResultID == outputs.last?.id)
    precondition(unreadStore.board.projectStatus(for:project.id) == .unreadResult)
    precondition(unreadStore.board.projectStatus(for:otherProject.id) == nil)
    let secondResult = Activity(label:Engine.codex.rawValue,text:"Ещё один результат")
    var secondCard = Card(project:project.id,area:project.areas[0].id,title:"Вторая задача",stage:.review)
    secondCard.activity = [secondResult]
    secondCard.unreadResultID = secondResult.id
    secondCard.running = true
    precondition(unreadStore.change { $0.cards.append(secondCard) })
    precondition(unreadStore.board.projectStatus(for:project.id) == .running)
    unreadStore.edit(secondCard.id) { $0.running = false }
    unreadStore.markResultViewed(outputs[0].id,on:card.id)
    precondition(unreadStore.board.cards[0].unreadResultID == outputs.last?.id)
    unreadStore.markResultViewed(outputs[1].id,on:card.id)
    precondition(unreadStore.board.cards[0].updated == unreadCard.updated)
    precondition(unreadStore.board.projectStatus(for:project.id) == .unreadResult)
    unreadStore.markResultViewed(secondResult.id,on:secondCard.id)
    precondition(Workspace(directory:tmp,seed:false).board.projectStatus(for:project.id) == nil)
    print("PASS · запуск и непросмотренные результаты по проектам, приоритет запуска, сохранение просмотра")
    func tileCard(_ title:String,_ stage:Stage,unread:Bool = false,ticket:Bool = false) -> Card {
        var item = Card(project:project.id,area:project.areas[0].id,title:title,stage:stage)
        if ticket { item.source = "ticket:" + title }
        if unread {
            let result = Activity(label:Engine.codex.rawValue,text:"Результат")
            item.activity = [result]; item.unreadResultID = result.id
        }
        return item
    }
    let tileCards = [tileCard("Работа",.active),tileCard("Вопрос",.awaitingAnswer),
                     tileCard("Непросмотренный",.review,unread:true),tileCard("Просмотренный",.review),
                     tileCard("Тикет",.inbox,ticket:true)]
    let tileLoad = AgentLoad.of(tileCards) { $0.stage }
    precondition(tileLoad.total == 5 && tileLoad.tickets == 1)
    precondition(tileLoad.working == 1 && tileLoad.waiting == 1 && tileLoad.unread == 1 && tileLoad.attention == 2)
    precondition(AgentLoad.of([]) { $0.stage } == AgentLoad() && AgentLoad().attention == 0)
    // Непросмотренный результат вне проверки в сводку не идёт: столбцы доски считают его так же.
    precondition(AgentLoad.of([tileCard("Готово",.done,unread:true)]) { $0.stage }.unread == 0)
    // Этап берёт исполнитель: карточка «в работе» без запуска стоит в очереди, вопрос остаётся вопросом.
    let queuedLoad = AgentLoad.of(tileCards) { agents.stage(for:$0) }
    precondition(queuedLoad.working == 0 && queuedLoad.waiting == 1 && queuedLoad.unread == 1 && queuedLoad.total == 5)
    print("PASS · сводка агента считает работу, ожидание ответа и непросмотренные результаты")
    // Очередь столбца «На проверке». Открытая карточка держит своё место: щелчок снимал отметку,
    // и задача уезжала вниз столбца прямо под курсором владельца.
    func reviewCard(_ title:String,_ age:TimeInterval,unread:Bool = true) -> Card {
        var item = Card(project:project.id,area:project.areas[0].id,title:title,stage:.review)
        let result = Activity(date:Date(timeIntervalSinceNow:-age),label:Engine.codex.rawValue,text:"Результат")
        item.activity = [result]
        if unread { item.unreadResultID = result.id }
        return item
    }
    let fresh = reviewCard("Свежий",60), earlier = reviewCard("Давний",600), seen = reviewCard("Просмотренный",30,unread:false)
    precondition(Desk.reviewOrder([seen,earlier,fresh],anchors:[:]).map(\.title) == ["Свежий","Давний","Просмотренный"])
    var opened = fresh
    opened.unreadResultID = nil
    precondition(Desk.reviewDate(opened,anchors:[:]) == nil)
    let anchors = [fresh.id:Desk.reviewDate(fresh,anchors:[:])!]
    precondition(Desk.reviewOrder([seen,earlier,opened],anchors:anchors).map(\.title) == ["Свежий","Давний","Просмотренный"])
    precondition(Desk.reviewOrder([seen,earlier,opened],anchors:[:]).map(\.title) == ["Давний","Просмотренный","Свежий"])
    print("PASS · столбец проверки сортирует непросмотренные результаты по дате и держит место открытой карточки")
    print("PASS · выбор модели чата для двух CLI и сохранение модели каждого ответа")
    print("PASS · большие постановки, независимая копия файла, два исполнителя, доступ на чтение рецензенту, отдельные результаты")


    var transcript = DictationTranscript()
    func phrase(_ from: Int64,_ to: Int64) -> CMTimeRange {
        CMTimeRange(start:CMTime(value:from,timescale:100),end:CMTime(value:to,timescale:100))
    }
    precondition(transcript.update("Первая",in:phrase(0,50),final:false) == "Первая")
    precondition(transcript.update("Первая фраза.",in:phrase(0,140),final:true) == "Первая фраза.")
    precondition(transcript.update("После паузы",in:phrase(440,510),final:false) == "Первая фраза. После паузы")
    precondition(transcript.update("После паузы вторая фраза.",in:phrase(440,610),final:true) == "Первая фраза. После паузы вторая фраза.")
    func apply(_ speech:String,to text:String,at selection:NSRange,using insertion:inout DictationInsertion) -> String {
        guard let edit = insertion.update(speech,text:text,selection:selection) else { return text }
        return (text as NSString).replacingCharacters(in:edit.range,with:edit.text)
    }
    let draft = "📦 Вводная\nДополнение."
    let middle = NSRange(location:("📦 Вводная\n" as NSString).length,length:0)
    var insertion = DictationInsertion(text:draft,selection:middle)
    let preview = apply("Первая",to:draft,at:middle,using:&insertion)
    precondition(preview == "📦 Вводная\nПервая Дополнение.")
    let previewCaret = NSRange(location:("📦 Вводная\nПервая " as NSString).length,length:0)
    let final = apply("Первая фраза. После паузы.",to:preview,at:previewCaret,using:&insertion)
    precondition(final == "📦 Вводная\nПервая фраза. После паузы. Дополнение.")
    let edited = "📦 Вводная\nРучная правка. Дополнение."
    let newCaret = NSRange(location:("📦 Вводная\nРучная правка. " as NSString).length,length:0)
    precondition(apply("Первая фраза. После паузы.",to:edited,at:newCaret,using:&insertion) == edited)
    precondition(apply("Первая фраза. После паузы. Ещё фраза.",to:edited,at:newCaret,using:&insertion) ==
                 "📦 Вводная\nРучная правка. Ещё фраза. Дополнение.")
    let selection = (draft as NSString).range(of:"Вводная")
    var replacing = DictationInsertion(text:draft,selection:selection)
    precondition(apply("",to:draft,at:selection,using:&replacing) == draft)
    precondition(apply("Другой текст",to:draft,at:selection,using:&replacing) == "📦 Другой текст\nДополнение.")
    print("PASS · диктовка в позиции курсора, паузы, замена выделения и сохранение ручных правок")
}

@MainActor
private func checkReplyImages(in folder: URL, source: URL, profile: UserProfile) throws {
    let project = folder.appendingPathComponent("image-project",isDirectory:true)
    let build = project.appendingPathComponent("Build",isDirectory:true)
    try FileManager.default.createDirectory(at:build,withIntermediateDirectories:true)
    for name in ["вид доски.png","fence.png"] {
        try FileManager.default.copyItem(at:source,to:build.appendingPathComponent(name))
    }
    let original = build.appendingPathComponent("desk-agents.png")
    let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:2400,pixelsHigh:24,bitsPerSample:8,samplesPerPixel:4,
                                  hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    bitmap.setColor(NSColor(deviceRed:1,green:0,blue:0,alpha:1),atX:0,y:0)
    try bitmap.representation(using:.png,properties:[:])!.write(to:original)
    try FileManager.default.createSymbolicLink(at:build.appendingPathComponent("outside.png"),withDestinationURL:source)
    let oldReply = "**Снимок Preview.** Build/desk-agents.png отрисован."
    precondition(AgentReplyImages.previews(in:MarkdownBlock.parse(oldReply),folder:project.path).count == 1)
    let answer = """
    \(oldReply)

    ![Тот же снимок](Build/desk-agents.png)

    ![Другой снимок](<\(build.path)/вид доски.png>)

    `Build/outside.png` и [внешняя картинка](https://example.com/Build/desk-agents.png)

    ```text
    Build/fence.png
    ```
    """
    let entry = Activity(label:"Codex",text:answer).markdownSection(area:nil,profile:profile,projectFolder:project.path)
    let user = Activity(label:"Поручение",text:"Build/desk-agents.png").markdownSection(area:nil,profile:profile,projectFolder:project.path)
    let (rendered,decorations,_) = MarkdownDocument.render([entry,user],width:320)
    var previews: [AgentReplyImages.Preview] = []
    rendered.enumerateAttribute(.attachment,in:NSRange(location:0,length:rendered.length)) { value,range,_ in
        guard let attachment = value as? NSTextAttachment else { return }
        let cell = attachment.attachmentCell as! AgentReplyImageCell
        previews.append(cell.preview!)
        precondition(range.length == 1 && NSIntersectionRange(range,decorations[0].characters).length == 1)
    }
    precondition(previews.map(\.file.lastPathComponent) == ["desk-agents.png","вид доски.png"] && decorations[0].copyText == answer)
    precondition(previews[0].image.size.width == 1800 && previews[0].fullSizeImage()?.size == NSSize(width:2400,height:24))
    try FileManager.default.removeItem(at:original)
    try FileManager.default.createSymbolicLink(at:original,withDestinationURL:source)
    precondition(previews[0].fullSizeImage() == nil)
    let codexHome = folder.appendingPathComponent("codex",isDirectory:true)
    let generated = codexHome.appendingPathComponent("generated_images/session",isDirectory:true)
    try FileManager.default.createDirectory(at:generated,withIntermediateDirectories:true)
    let mockup = generated.appendingPathComponent("exec-mockup.png")
    try FileManager.default.copyItem(at:source,to:mockup)
    let escape = generated.appendingPathComponent("escape.png")
    try FileManager.default.createSymbolicLink(at:escape,withDestinationURL:source)
    let designAnswer = """
    [Подборка макетов](<\(mockup.path)>)

    ![Подборка макетов](<\(mockup.path)>)

    ![Внешний файл](<\(source.path)>)

    ![Символическая ссылка наружу](<\(escape.path)>)
    """
    let designs = AgentReplyImages.previews(in:MarkdownBlock.parse(designAnswer),folder:project.path,codexHome:codexHome)
    precondition(designs.map(\.file.lastPathComponent) == ["exec-mockup.png"])
    precondition(designs[0].fullSizeImage()?.size == NSSize(width:2,height:2))
    print("PASS · изображения из проекта и каталога Codex, без дубликатов и выхода за границы этих папок")
}

private func checkReplyFileReferences(in directory: URL,profile: UserProfile) throws {
    let project = directory.appendingPathComponent("Проект с пробелом",isDirectory:true).resolvingSymlinksInPath()
    let sources = project.appendingPathComponent("Sources",isDirectory:true)
    try FileManager.default.createDirectory(at:sources,withIntermediateDirectories:true)
    let source = sources.appendingPathComponent("Runs.swift")
    let notes = project.appendingPathComponent("Заметки к задаче.md")
    let outside = directory.appendingPathComponent("outside.txt").resolvingSymlinksInPath()
    for file in [source,notes,outside] { try Data().write(to:file) }
    try FileManager.default.createSymbolicLink(at:project.appendingPathComponent("outside.txt"),withDestinationURL:outside)
    let body = """
    См. Sources/Runs.swift:1058 и **Sources/Runs.swift:17**.

    [Заметки](<\(notes.path):42>) и [беглая проверка](Sources/Runs.swift:9)

    `Sources/Runs.swift:65:2`, Sources/Missing.swift:5 и ./outside.txt:1.

    [Файл вне проекта](<\(outside.path)>), [сайт](https://example.com/guide) и example.org.

    ```text
    Sources/Runs.swift:201
    ```
    """
    let section = Activity(label:"Codex",text:body).markdownSection(area:nil,profile:profile,projectFolder:project.path)
    let (rendered,_,_) = MarkdownDocument.render([section])
    let string = rendered.string as NSString
    func attributes(of value: String) -> [NSAttributedString.Key:Any] {
        let range = string.range(of:value)
        precondition(range.location != NSNotFound,value)
        return rendered.attributes(at:range.location,effectiveRange:nil)
    }
    for value in ["Sources/Runs.swift:1058","Sources/Runs.swift:17","беглая проверка","Sources/Runs.swift:65:2"] {
        precondition(attributes(of:value)[.link] as? URL == source.resolvingSymlinksInPath(),value)
    }
    precondition(attributes(of:"Заметки")[.link] as? URL == notes.resolvingSymlinksInPath())
    precondition(attributes(of:"сайт")[.link] as? URL == URL(string:"https://example.com/guide"))
    for value in ["Sources/Missing.swift:5","./outside.txt:1","Файл вне проекта"] {
        let attrs = attributes(of:value)
        precondition(attrs[.link] == nil && attrs[.foregroundColor] as? NSColor == NSColor(Color.pine),value)
    }
    for value in ["example.org","Sources/Runs.swift:201"] {
        let attrs = attributes(of:value)
        precondition(attrs[.link] == nil && attrs[.foregroundColor] as? NSColor == NSColor(Color.ink),value)
    }
    let nextLine = NSMaxRange(string.range(of:"беглая проверка"))
    precondition(string.character(at:nextLine) == 10 && rendered.attribute(.link,at:nextLine,effectiveRange:nil) == nil)
    let user = Activity(label:"Поручение",text:"Sources/Runs.swift:1058")
        .markdownSection(area:nil,profile:profile,projectFolder:project.path)
    let (userMessage,_,_) = MarkdownDocument.render([user])
    let userReference = (userMessage.string as NSString).range(of:"Sources/Runs.swift:1058")
    precondition(userMessage.attribute(.link,at:userReference.location,effectiveRange:nil) == nil)
    print("PASS · ссылки на файлы проекта и цвет путей в ответах")
}

@MainActor
private func checkPreparedHandoff(in directory: URL) async throws {
    let command = "Подготовь ТЗ и передай разработчику"
    for phrase in [
        command,
        "Иван, пожалуйста, составь ТЗ по очереди, и передай его разработчику.",
        "Подготовь подробное техническое задание для агента разработки и передай задачу ему на реализацию"
    ] {
        precondition(PreparedHandoff.requested(phrase,sender:"Иван"),phrase)
    }
    for phrase in [
        "Объясни, как подготовить ТЗ и передать разработчику",
        "Подготовь ТЗ и передай разработчику?",
        "Подготовь ТЗ и передай разработчику только после моего согласования",
        "Подготовь ТЗ без передачи и передай разработчику",
        "«Подготовь ТЗ и передай разработчику»"
    ] {
        precondition(!PreparedHandoff.requested(phrase,sender:"Иван"),phrase)
    }

    let store = Workspace(directory:directory,seed:false)
    var project = Project(name:"Проект с архитектором",folder:directory.path)
    var architect = Area(name:"Архитектор",agent:"Иван",kind:.custom,team:.rounds)
    architect.setApprovalPolicy(.onRequest,for:.codex)
    project.areas.append(architect)
    let developer = project.areas[1]
    var source = Card(project:project.id,area:architect.id,title:"Очередь записи",draft:command)
    let sentFile = CardDocument(name:"Схема.txt",size:12)
    source.draftDocuments = [sentFile]
    let active = Card(project:project.id,area:developer.id,title:"Работа с файлами проекта")
    store.change { $0.projects = [project]; $0.cards = [source,active] }

    let releaseWriter = DispatchSemaphore(value:0)
    let agents = Agents { job,_,_,prompt,writing,_ in
        if writing {
            guard releaseWriter.wait(timeout:.now()+15) == .success else { throw BuroError("Запись не освободилась") }
            return "Проверка завершена"
        }
        precondition(job.access?.sandbox == .readOnly && job.access?.approvals == AgentApprovalPolicy.never)
        precondition(job.responseSchema == PreparedHandoff.Draft.schema)
        precondition(prompt.contains("сам передаст готовое ТЗ"))
        if prompt.contains("Проверка повторной передачи") {
            return #"{"state":"ready","text":"Обновлённое ТЗ и критерии приёмки"}"#
        }
        if prompt.contains("Выбираю вариант А") {
            return #"{"state":"ready","text":"Готовое ТЗ с вариантом А и критериями приёмки"}"#
        }
        return #"{"state":"question","text":"Какой вариант выбрать?"}"#
    }
    defer { releaseWriter.signal(); releaseWriter.signal() }
    agents.launch(active,command:"Измени файл",store:store)
    agents.launch(source,command:command,store:store,sendDraft:true)
    precondition(agents.stage(for:store.board.cards[0]) == .active)
    for _ in 0..<150 where agents.scheduled(source.id) { try await Task.sleep(for:.milliseconds(20)) }
    let database = try WorkspaceDatabase(directory:store.file.deletingLastPathComponent())
    let savedQuestion = try database.loadBoard()?.cards.first
    guard let savedQuestion else { throw BuroError("Сохранённый вопрос не найден") }
    precondition(savedQuestion.stage == .awaitingAnswer && savedQuestion.pendingHandoff?.recipient == developer.id)
    precondition(savedQuestion.activity.last?.role == "Вопрос" && store.board.cards.count == 2)
    let unsent = CardDocument(name:"Черновик.txt",size:7)
    store.edit(source.id) { $0.draftDocuments = [unsent] }
    agents.launch(savedQuestion,command:"Выбираю вариант А",store:store)
    for _ in 0..<150 where agents.scheduled(source.id) { try await Task.sleep(for:.milliseconds(20)) }
    let target = store.board.cards.last!
    precondition(target.handoffRoot == source.id && target.area == developer.id && target.stage == .inbox)
    precondition(target.detail == "Готовое ТЗ с вариантом А и критериями приёмки")
    precondition(target.documents?.map(\.id) == [sentFile.id] && store.board.cards[0].draftDocuments?.map(\.id) == [unsent.id])
    precondition(store.board.cards[0].pendingHandoff == nil && store.board.cards[0].activity.last?.peerCardID == target.id)
    precondition(!agents.scheduled(target.id) && agents.scheduled(active.id) && agents.approvals.isEmpty)
    releaseWriter.signal()
    for _ in 0..<150 where agents.busy { try await Task.sleep(for:.milliseconds(20)) }
    precondition(!agents.busy)

    agents.launch(target,command:"Проверь первую версию",store:store)
    agents.launch(source,command:"Составь ТЗ по теме Проверка повторной передачи и передай разработчику",store:store)
    for _ in 0..<150 where agents.scheduled(source.id) { try await Task.sleep(for:.milliseconds(20)) }
    precondition(store.board.cards.count == 3 && agents.scheduled(target.id))
    precondition(store.board.cards.last?.activity.last?.text.contains("Обновлённое ТЗ и критерии приёмки") == true)
    releaseWriter.signal()
    for _ in 0..<150 where agents.busy { try await Task.sleep(for:.milliseconds(20)) }
    precondition(!agents.busy)

    store.change { $0.projects[0].areas.append(Area(name:"Другая разработка",agent:"Юджин",kind:.development)) }
    agents.launch(source,command:command,store:store)
    precondition(!agents.busy && store.board.cards.count == 3 && store.error?.contains("несколько разработчиков") == true)
    print("PASS · ТЗ передано приложением без подтверждений во время записи, ответ на вопрос и повторная передача сохранены")
}


@MainActor
private func checkHandoff(in directory: URL) async throws {
    let store = Workspace(directory:directory,seed:false)
    var project = Project(name:"Проект",folder:directory.path)
    project.areas[1].agent = "Юджин"
    let mark = project.areas[0], dev = project.areas[1]
    let phrase = "Передай эту работу Юджиу для разработки"
    let request = HandoffRequest.from(phrase,candidates:[dev,project.areas[2]])!
    precondition(request.recipient == dev.id && HandoffRequest.from("Что передать Юджину?",candidates:[dev]) == nil)
    precondition(HandoffRequest.from("Марк, передай Юджину",candidates:[dev],sender:mark.agent)?.recipient == dev.id)
    let doc = CardDocument(name:"Акт.txt",size:12)
    var card = Card(project:project.id,area:mark.id,title:"Шаблоны",detail:"Исходная заявка",reference:"DEMO-3",source:"ticket:example",stage:.review)
    card.documents = [doc]; card.draft = phrase; card.activity = [Activity(label:"Codex",text:"Проверить шаблон 602")]
    store.change { $0.projects = [project]; $0.cards = [card] }
    let brief = HandoffRequest.brief(for:card,from:mark,command:phrase)
    let child = try store.handoff(sourceID:card.id,recipientID:dev.id,brief:brief,request:request)
    precondition(brief.contains("602") && brief.contains("Исходная заявка") && brief.contains(phrase))
    precondition(child.onWorkingBoard && !child.isSupportTicket && child.handoffRoot == card.id && child.area == dev.id)
    precondition(store.board.cards[0].stage == .review && store.board.cards[0].isSupportTicket && store.board.cards[0].draft.isEmpty)
    precondition(store.documentContext(child) == store.documentContext(card))
    precondition(child.allowsFileEdits(in:dev) && !card.allowsFileEdits(in:mark))
    let same = try store.handoff(sourceID:card.id,recipientID:dev.id,brief:brief,request:request)
    precondition(same.id == child.id && store.board.cards.count == 2 && store.board.cards[0].activity.count == 3)
    let newRequest = HandoffRequest(command:"",recipient:nil)
    let original = try store.handoff(sourceID:child.id,recipientID:mark.id,brief:"Готово, проверить ответ",request:newRequest)
    let prompt = try store.instructions(for:original,command:"Проверь",writing:false).1
    precondition(original.id == card.id && original.detail == card.detail && prompt.contains("Готово, проверить ответ"))
    precondition(Workspace(directory:directory,seed:false).board.cards.count == 2)

    var readOnly = child
    readOnly.fileEdits = false
    precondition(!readOnly.allowsFileEdits(in:dev))
    readOnly.fileEdits = nil; readOnly.team = .rounds
    precondition(!readOnly.allowsFileEdits(in:dev))
    precondition(dev.prompt(.rules).contains("внеси правки"))
    precondition(mark.prompt(.rules).contains("черновик ответа"))
    precondition(project.areas[2].prompt(.single).contains("маркетинговый"))
    let agents = Agents { _,_,_,request,canEdit,_ in
        guard canEdit, request.contains("Доступ запуска: можно менять файлы"),
              request.components(separatedBy:"Текущее поручение владельца:").last?.contains("Измени обработчик из утверждённой постановки.") == true else {
            throw BuroError("Исполнитель не получил запись или актуальное поручение")
        }
        return "Выполнено"
    }
    agents.launchHandoff(child,brief:"Измени обработчик из утверждённой постановки.",store:store)
    for _ in 0..<100 where agents.busy { try await Task.sleep(for:.milliseconds(20)) }
    precondition(store.board.cards.first(where:{ $0.id == child.id })?.activity.last?.text == "Выполнено")
    print("PASS · роль определяет промпт, ручной режим чтения сохраняется, передача запускает разработку с утверждённым поручением")
}

/// Кнопка «Создать и в работу»: карточка сразу уходит исполнителю с поручением его области.
@MainActor private func checkNewCardLaunch(in directory: URL) async throws {
    let store = Workspace(directory:directory,seed:false)
    let project = Project(name:"Запуск",folder:directory.path)
    let dev = project.areas[1]
    store.change { $0.projects = [project] }
    let card = Card(project:project.id,area:dev.id,title:"Сразу в работу",detail:"Правка формы новой задачи")
    try await store.saveAttachments([],for:card,to:.newCard)
    precondition(store.board.cards[0].stage == .inbox && store.board.cards[0].running != true)
    let agents = Agents { _,_,_,request,canEdit,_ in
        guard canEdit, request.contains("Правка формы новой задачи"),
              request.components(separatedBy:"Текущее поручение владельца:").last?.contains(dev.prompt(.single)) == true else {
            throw BuroError("Запуск новой карточки получил не то поручение")
        }
        return "Готово"
    }
    agents.launchNewCard(card,store:store)
    guard agents.scheduled(card.id) else { throw BuroError("Отправка в работу не запустила исполнителя") }
    precondition(store.board.cards[0].stage == .active && store.board.cards[0].running == true)
    precondition(store.board.cards[0].activity.first?.label == "Поручение")
    precondition(store.board.cards[0].activity.first?.text == dev.prompt(.single))
    for _ in 0..<300 where agents.busy { try await Task.sleep(for:.milliseconds(10)) }
    precondition(store.board.cards[0].activity.last?.text == "Готово")
    precondition(Workspace(directory:directory,seed:false).board.cards.count == 1)
    print("PASS · «Создать и в работу» сразу запускает исполнителя с поручением его области")
}

@MainActor private func checkAgentPreferencesAndAttachments(in directory:URL,image:URL) async throws {
    let store = Workspace(directory:directory,seed:false)
    var project = Project(name:"Доска",folder:directory.path)
    project.areas[0].setTint(Color(.sRGB,red:1,green:0,blue:0.5))
    project.areas[0][defaultsFor:.codex] = AgentModelDefaults(model:"codex-for-mark",effort:.high)
    project.areas[0][defaultsFor:.claude] = AgentModelDefaults(model:"sonnet",effort:.medium)
    let mark = project.areas[0], dev = project.areas[1]
    let card = Card(project:project.id,area:mark.id,title:"Сверка")
    store.change { $0.projects = [project] }
    let png = try Data(contentsOf:image)
    try await store.saveAttachments([AttachmentInput(name:"До.png",data:png)],for:card,to:.newCard)
    precondition(store.moveAgent(dev.id,to:mark.id,in:project.id))
    let old = Workspace(directory:directory,seed:false)
    precondition(old.board.projects[0].orderedAreas.map(\.id) == [dev.id,mark.id,project.areas[2].id])
    precondition(old.area(for:card)?.id == mark.id && old.area(for:card)?.tileRGB == 0xff0080)
    var overrides = card
    overrides.setModel("other",for:.codex,area:mark)
    overrides.chooseEffort(.automatic,for:.codex)
    precondition(overrides.model(for:.codex,area:mark) == "other" && overrides.effort(for:.codex,area:mark) == nil)
    overrides.chooseEffort(.inherit,for:.codex)
    overrides.setModel(nil,for:.codex,area:mark)
    precondition(overrides.model(for:.codex,area:mark) == "codex-for-mark" && overrides.effort(for:.codex,area:mark) == .high)
    let auto = Agents { job,_,_,prompt,_,_ in
        precondition(job.requestedModel == "codex-for-mark" && job.requestedEffort == .high)
        precondition(!prompt.contains("После.png") && job.images.count == 1)
        return "Первый ответ"
    }
    try await store.saveAttachments([AttachmentInput(name:"После.png",data:png)],for:card,to:.draft)
    guard let pending = Workspace(directory:directory,seed:false).board.cards.first?.draftDocuments?.first else { throw BuroError("Вложение черновика не сохранилось") }
    let saved = try Data(contentsOf:pending.url(in:store.documentDirectory(pending,for:card)))
    precondition(saved == png)
    auto.enqueue([card.id],store:store)
    for _ in 0..<300 where auto.busy { try await Task.sleep(for:.milliseconds(10)) }
    precondition(store.board.cards[0].draftDocuments?.count == 1)
    store.edit(card.id){ $0.team = .sequence }
    let manual = Agents { job,engine,_,prompt,_,_ in
        precondition(prompt.contains("После.png") && job.images.map(\.lastPathComponent) == ["После.png"])
        precondition(job.requestedModel == (engine == .codex ? "codex-for-mark" : "sonnet") && job.requestedEffort == (engine == .codex ? .high : .medium))
        let args = LocalCLI.args(engine,writing:false,images:job.images)
        precondition(args.contains("--image") == (engine == .codex))
        return "Готово"
    }
    manual.launch(card,command:"Посмотри скриншот",writing:false,store:store,sendDraft:true)
    for _ in 0..<300 where manual.busy { try await Task.sleep(for:.milliseconds(10)) }
    let sent = store.board.cards[0]
    precondition(sent.draftDocuments == nil && sent.documents?.count == 2)
    precondition(sent.activity.last { $0.label == "Поручение" }?.attachedFiles == ["После.png"])
    print("PASS · порядок, цвет, наследование параметров обоих CLI, вложения формы, черновика и сообщения")
}

// WCAG contrast of every text colour over the background it is actually drawn on.
private func components(_ color: Color) -> (r:Double,g:Double,b:Double,a:Double) {
    guard let value = NSColor(color).usingColorSpace(.sRGB) else { return (0,0,0,1) }
    return (Double(value.redComponent),Double(value.greenComponent),Double(value.blueComponent),Double(value.alphaComponent))
}
private func luminance(_ red:Double,_ green:Double,_ blue:Double) -> Double {
    func channel(_ value:Double) -> Double { value <= 0.03928 ? value/12.92 : pow((value+0.055)/1.055,2.4) }
    return 0.2126*channel(red)+0.7152*channel(green)+0.0722*channel(blue)
}
func contrast(_ front: Color,on back: Color) -> Double {
    let f = components(front), b = components(back)
    let flat = luminance(f.r*f.a+b.r*(1-f.a),f.g*f.a+b.g*(1-f.a),f.b*f.a+b.b*(1-f.a))
    let under = luminance(b.r,b.g,b.b)
    return (max(flat,under)+0.05)/(min(flat,under)+0.05)
}

@MainActor
func checkThemeContrast() {
    let chosen = ThemeManager.shared.theme
    defer { ThemeManager.shared.theme = chosen }
    for theme in AppTheme.allCases {
        ThemeManager.shared.theme = theme
        var pairs: [(String,Color,Color)] = [
            ("текст на фоне доски",.ink,.paper),
            ("текст на панели",.ink,.panel),
            ("текст в боковой панели",.ink,.sidebar),
            ("второстепенный текст на панели",.muted,.panel),
            ("второстепенный текст в боковой панели",.muted,.sidebar),
            ("подписи боковой панели",.faint,.sidebar),
            ("счётчик лимитов",.faint,.paper),
            ("акцент на фоне доски",.pine,.paper),
            ("надпись на кнопке",.paper,.pine),
            ("надпись на кнопке «в работу»",.white,.violet),
            ("текст в своём пузыре",.ink,.userBubble),
            ("текст в пузыре агента",.ink,.agentBubble),
            ("имя агента",.agentInk,.panel),
            ("заголовок секции",.agentName,.panel),
            ("отметка непросмотренного результата",.unreadResult,.panel),
            ("надпись на метке «Не просмотрено»",.paper,.unreadResult),
            ("заголовок вопроса",.questionEdge,.question),
            ("текст вопроса",.ink,.question),
            ("код в ответе",.ink,.code)]
        for stage in Stage.allCases { pairs.append(("этап «" + stage.rawValue + "»",stage.tint,.panel)) }
        for (label,front,back) in pairs {
            let value = contrast(front,on:back)
            precondition(value >= 4.5,theme.label + ": " + label + " — контраст " + String(format:"%.2f",value))
        }
        precondition(contrast(.rule,on:.sidebar) >= 1.3,theme.label + ": разделитель не виден")
    }
    print("PASS · контраст текста в трёх темах не ниже 4.5:1")
}

/// Вложения карточки: разбор типа файла, подписи галереи и переходы в окне просмотра.
@MainActor
private func checkDocumentViewer(in folder: URL) async throws {
    let fm = FileManager.default
    let files = folder.appendingPathComponent("files")
    try fm.createDirectory(at:files,withIntermediateDirectories:true)
    let png = files.appendingPathComponent("Схема склада.png")
    let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:6,pixelsHigh:4,bitsPerSample:8,samplesPerPixel:4,
                                  hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    bitmap.setColor(NSColor(deviceRed:0.2,green:0.6,blue:0.5,alpha:1),atX:0,y:0)
    try bitmap.representation(using:.png,properties:[:])!.write(to:png)
    let pdf = files.appendingPathComponent("Акт приёмки.pdf")
    let sheet = NSMutableData()
    var media = CGRect(x:0,y:0,width:200,height:120)
    let drawing = CGContext(consumer:CGDataConsumer(data:sheet as CFMutableData)!,mediaBox:&media,nil)!
    drawing.beginPDFPage(nil)
    drawing.setFillColor(CGColor(red:0.2,green:0.5,blue:0.4,alpha:1))
    drawing.fill(CGRect(x:10,y:10,width:80,height:50))
    drawing.endPDFPage()
    drawing.closePDF()
    try (sheet as Data).write(to:pdf)
    let note = files.appendingPathComponent("Переписка склада.txt")
    try Data("Строка переписки".utf8).write(to:note)

    let store = Workspace(directory:folder.appendingPathComponent("workspace"),seed:false)
    let project = Project(name:"Документы",folder:folder.path)
    precondition(store.change { $0.projects = [project] })
    let card = Card(project:project.id,area:project.areas[0].id,title:"Вложения задачи")
    try await store.saveDocuments([png,pdf,note],for:card,creating:true)
    let saved = store.board.cards[0]
    let items = store.viewerItems(saved.documents,for:saved)
    precondition(items.map(\.name) == ["Схема склада.png","Акт приёмки.pdf","Переписка склада.txt"])
    precondition(items.map(\.kind) == [.image,.pdf,.other])
    precondition(items.map(\.id) == (saved.documents ?? []).map(\.id))
    precondition(items.allSatisfy { $0.exists && $0.size > 0 && !$0.sizeLabel.isEmpty })
    precondition(store.viewerItems(nil,for:saved).isEmpty)
    precondition(DocumentViewerItem.image(items[0].url,maxPixels:64) != nil)
    precondition(DocumentViewerItem.image(items[2].url,maxPixels:64) == nil)
    precondition(PDFDocument(url:items[1].url)?.pageCount == 1)
    precondition(DocumentViewerItem.sizeLabel(0).isEmpty && DocumentViewerItem.sizeLabel(2048).contains("2"))
    let gone = DocumentViewerItem(name:"Удалённый.png",url:files.appendingPathComponent("Удалённый.png"),size:12)
    precondition(gone.kind == .image && !gone.exists)
    // Миниатюра в полосе черновика и в окне «Новая задача»: PDF берётся страницей, текст остаётся с иконкой типа.
    precondition(AttachmentIcon.preview(.file(items[0].url)) != nil)
    precondition(AttachmentIcon.preview(.file(items[1].url)) != nil)
    let pasted = try Data(contentsOf:items[1].url)
    precondition(AttachmentIcon.preview(.bytes(pasted)) != nil)
    precondition(AttachmentIcon.preview(.file(items[2].url)) == nil)
    precondition(AttachmentIcon.preview(.file(gone.url)) == nil)

    let model = DocumentViewerModel(items:items,startAt:items[1].id)
    precondition(model.index == 1 && model.current?.name == "Акт приёмки.pdf")
    precondition(model.position == "2 из 3" && model.title == "Акт приёмки.pdf · 2 из 3")
    precondition(model.canStepBack && model.canStepForward)
    precondition(model.step(1) && model.index == 2 && !model.canStepForward)
    precondition(!model.step(1) && model.index == 2)
    precondition(model.step(-2) && model.index == 0 && !model.canStepBack)
    precondition(!model.step(-1) && model.index == 0 && !model.step(0))
    precondition(DocumentViewerModel(items:items,startAt:nil).index == 0)
    let single = DocumentViewerModel(items:[items[0]],startAt:nil)
    precondition(single.position.isEmpty && single.title == items[0].name)
    model.replace(items:[items[2],items[0]],startAt:nil)
    precondition(model.current?.id == items[0].id && model.index == 1)
    model.replace(items:[items[1]],startAt:nil)
    precondition(model.current?.id == items[1].id && model.index == 0)
    print("PASS · тип, размер и порядок вложений карточки с переходами в окне просмотра")
}

/// Расход токенов: разбор отчётов CLI, счётчик сеанса и задачи, запись в историю.
@MainActor private func checkTokenUsage(in directory: URL) async throws {
    let claudeResult = """
    {"type":"result","subtype":"success","is_error":false,"result":"Готово","usage":{"input_tokens":120,"cache_creation_input_tokens":400,"cache_read_input_tokens":2000,"output_tokens":300}}
    """
    var claude = AgentOutput()
    _ = claude.consume(Data(claudeResult.utf8),engine:.claude)
    guard let claudeTokens = claude.tokens else { throw BuroError("Claude Code: расход токенов не разобран") }
    precondition(claudeTokens.input == 2520 && claudeTokens.cachedInput == 2000 && claudeTokens.output == 300)
    precondition(claudeTokens.total == 2820 && claude.answer == "Готово")
    // Когда ход прошёл по двум моделям, расход берётся из «modelUsage» и складывается.
    let twoModels = """
    {"type":"result","subtype":"success","result":"Готово","usage":{"input_tokens":10,"output_tokens":5},
     "modelUsage":{"sonnet":{"inputTokens":100,"outputTokens":50,"cacheReadInputTokens":200,"cacheCreationInputTokens":0,"costUSD":0.01},
                   "haiku":{"inputTokens":40,"outputTokens":10,"cacheReadInputTokens":0,"cacheCreationInputTokens":0,"costUSD":0.001}}}
    """
    var mixed = AgentOutput()
    _ = mixed.consume(Data(twoModels.utf8),engine:.claude)
    precondition(mixed.tokens?.input == 340 && mixed.tokens?.output == 60 && mixed.tokens?.total == 400)
    precondition(mixed.tokensByModel["sonnet"]?.total == 350 && mixed.tokensByModel["haiku"]?.total == 50)

    let thinking = #"{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"thinking_delta","thinking":"private"}}}"#
    let reading = #"{"type":"assistant","message":{"model":"claude-sonnet","content":[{"type":"tool_use","name":"Read","input":{"file_path":"/tmp/Facts.swift"}}]}}"#
    precondition(mixed.consume(Data(thinking.utf8),engine:.claude) == L("Анализирует запрос"))
    precondition(mixed.consume(Data(reading.utf8),engine:.claude) == L("Читает файлы") + " · Facts.swift")
    precondition(mixed.model == "claude-sonnet")

    let codexTurn = """
    {"type":"turn.completed","usage":{"input_tokens":5000,"cached_input_tokens":4500,"output_tokens":900,"total_tokens":5900}}
    """
    var codex = AgentOutput()
    _ = codex.consume(Data(codexTurn.utf8),engine:.codex)
    guard let codexTokens = codex.tokens else { throw BuroError("Codex: расход токенов не разобран") }
    // Кешированный ввод у Codex уже входит в input_tokens, итог берём из отчёта CLI.
    precondition(codexTokens.input == 5000 && codexTokens.cachedInput == 4500 && codexTokens.total == 5900)
    let codexSummary = #"{"type":"item.completed","item":{"type":"reasoning","text":"Сверяю отчёт CLI с локальной записью."}}"#
    precondition(codex.consume(Data(codexSummary.utf8),engine:.codex) == "Сверяю отчёт CLI с локальной записью.")
    precondition(TokenUsage(codex:["input_tokens":0,"output_tokens":0]) == nil)
    precondition(TokenUsage(claude:["usage":1]) == nil && TokenUsage(codex:nil) == nil)
    // App Server присылает те же поля в camelCase внутри итога по ветке.
    guard let appServer = TokenUsage(codex:["inputTokens":10,"cachedInputTokens":4,"outputTokens":6,"totalTokens":16]) else {
        throw BuroError("App Server: расход токенов не разобран")
    }
    precondition(appServer.total == 16 && appServer.cachedInput == 4)

    precondition(TokenCount.text(0) == "0" && TokenCount.text(999) == "999")
    precondition(TokenCount.text(1500) == "1,5k" && TokenCount.text(12345) == "12k")
    precondition(TokenCount.text(2_500_000) == "2,5M")
    precondition(TokenCount.pair(session:1500,total:12345) == "1,5k / 12k")
    precondition(TokenCount.spoken(session:1500,total:12345).contains(TokenCount.exact(12345)))

    precondition(RunDuration.brief(45) == "45 с" && RunDuration.brief(90) == "1 мин")
    precondition(RunDuration.brief(3600) == "1 ч" && RunDuration.brief(4530) == "1 ч 15 мин")
    precondition(RunDuration.minutes(90) == 1.5 && RunDuration.minutes(-10) == 0)

    let first = UUID(), second = UUID()
    var card = Card(project:UUID(),area:UUID(),title:"Счётчик")
    card.activity = [
        Activity(label:"Поручение",text:"Сделай"),
        Activity(label:"Codex",text:"Шаг",runID:first,tokens:TokenUsage(input:1000,output:200),seconds:30),
        Activity(label:"Claude Code",text:"Шаг",runID:first,tokens:TokenUsage(input:500,output:100),seconds:20),
        Activity(label:"Codex",text:"Итог",runID:second,tokens:TokenUsage(input:2000,output:400),seconds:120)
    ]
    precondition(card.measuredTime == 170 && card.workedTime(in:first) == 50)
    precondition(card.workedTime(in:second) == 120)
    precondition(card.tokenTotal.total == 4200 && card.tokens(in:first).total == 1800)
    precondition(card.lastMeasuredRun == second)
    let readout = card.tokenReadout()
    precondition(readout.session.total == 2400 && readout.total.total == 4200)
    precondition(card.tokenReadout(run:first).session.total == 1800)
    var empty = card
    empty.activity = [Activity(label:"Поручение",text:"Сделай")]
    precondition(empty.tokenTotal.isEmpty && empty.tokenReadout().session.isEmpty)
    card.activity[3].role = "Итог"
    let legacy = card.displayedTokenBreakdown(run:nil)
    precondition(legacy.session.unattributed.total == 2400 && legacy.total.total.total == 4200)
    precondition(legacy.total[.codex].total == 1200 && legacy.total[.claude].total == 600)

    // Замер сохраняется в истории и переживает перезапуск приложения.
    let store = Workspace(directory:directory,seed:false)
    let project = Project(name:"Токены",folder:directory.path)
    let dev = project.areas[1]
    store.change { $0.projects = [project] }
    let task = Card(project:project.id,area:dev.id,title:"Запуск с замером",detail:"Проверка счётчика")
    try await store.saveAttachments([],for:task,to:.newCard)
    let agents = Agents { job,_,_,_,_,_ in
        // Запуск держится дольше порога замера: иначе отрезок времени округлять не во что.
        Thread.sleep(forTimeInterval:0.2)
        job.reportUsage(TokenUsage(input:3000,cachedInput:1200,output:700,total:3700))
        return "Готово"
    }
    agents.launch(task,command:"Посчитай расход",writing:false,store:store)
    for _ in 0..<300 where agents.busy { try await Task.sleep(for:.milliseconds(10)) }
    guard let saved = store.board.cards.first(where:{ $0.id == task.id }),
          let answer = saved.activity.last(where:{ $0.label == Engine.codex.rawValue }) else {
        throw BuroError("Ответ исполнителя не сохранён")
    }
    precondition(answer.tokens?.total == 3700 && answer.tokens?.cachedInput == 1200)
    precondition(saved.tokenReadout().session.total == 3700 && saved.tokenTotal.total == 3700)
    // Время запуска разнесено по записям истории и совпадает с общим временем задачи.
    guard let measured = answer.seconds else { throw BuroError("Время ответа не записано") }
    precondition(measured >= 0.2 && abs(saved.measuredTime - saved.workedTime) < 0.01)
    guard let run = answer.runID else { throw BuroError("Запись ответа без запуска") }
    precondition(saved.workedTime(in:run) == saved.measuredTime)
    let reread = Workspace(directory:directory,seed:false).board.cards.first
    precondition(reread?.tokenTotal.total == 3700 && (reread?.measuredTime ?? 0) >= 0.2)

    var joint = Card(project:project.id,area:dev.id,title:"Два исполнителя")
    joint.team = .rounds
    joint.rounds = 1
    try await store.saveAttachments([],for:joint,to:.newCard)
    let team = Agents { job,engine,_,_,_,progress in
        job.recordUsage(model:engine == .codex ? "codex-test" : "claude-test",
                        tokens:TokenUsage(input:engine == .codex ? 100 : 200))
        progress(AgentActivityStage.analysis)
        Thread.sleep(forTimeInterval:0.2)
        return engine == .codex ? "Разбор" : #"{"agreement":true,"answer":"Готово","difference":""}"#
    }
    team.launch(joint,command:"Согласуйте результат",writing:false,store:store)
    var sawSecondWorker = false
    for _ in 0..<300 where team.busy {
        if let block = team.conversationActivity(for:joint),
           block.workers.contains(where:{ $0.engine == .claude }) {
            sawSecondWorker = true
            precondition(team.tokenBreakdown(for:joint).session[.codex].total == 100)
        }
        try await Task.sleep(for:.milliseconds(10))
    }
    precondition(sawSecondWorker)
    guard let jointSaved = Workspace(directory:directory,seed:false).board.cards.first(where:{ $0.id == joint.id }) else {
        throw BuroError("Совместный запуск не сохранён")
    }
    let split = jointSaved.displayedTokenBreakdown(run:nil)
    precondition(split.session[.codex].total == 100 && split.session[.claude].total == 200)
    precondition(split.session.total.total == 300 && split.session.unattributed.isEmpty)
    precondition(team.conversationActivity(for:jointSaved) == nil)
    let report = UsageStatistics(board:store.statisticsBoard()).records.filter { $0.card == joint.id }
    precondition(report.first(where:{ $0.engine == .codex })?.model == "codex-test")
    precondition(report.first(where:{ $0.engine == .claude })?.model == "claude-test")
    precondition(report.map(\.usage.total).reduce(0,+) == 300)
    print("PASS · расход токенов и отработанное время записаны в историю и показаны по сеансу и задаче")
}

/// Раздел статистики: графики по дням и часам, срез по проектам, лидеры расхода и фильтры списка.
@MainActor private func checkUsageStatistics() throws {
    var calendar = Calendar(identifier:.gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT:0)!
    let day = { (year: Int, month: Int, dayOfMonth: Int, hour: Int) -> Date in
        calendar.date(from:DateComponents(year:year,month:month,day:dayOfMonth,hour:hour))!
    }
    var board = Board()
    let codexProject = Project(name:"Первый",folder:"/tmp/one")
    let otherProject = Project(name:"Второй",folder:"/tmp/two")
    board.projects = [codexProject,otherProject]
    let runOne = UUID(), runTwo = UUID(), runThree = UUID()
    var heavy = Card(project:codexProject.id,area:codexProject.areas[1].id,title:"Дорогая задача")
    heavy.activity = [
        Activity(date:day(2026,11,10,9),label:"Codex",text:"Шаг",runID:runOne,reportedModel:"gpt-5",
                 tokens:TokenUsage(input:8000,output:1000),seconds:600),
        Activity(date:day(2026,11,10,21),label:"Codex",text:"Итог",runID:runTwo,reportedModel:"gpt-5",
                 tokens:TokenUsage(input:4000,output:500),seconds:300)
    ]
    var light = Card(project:codexProject.id,area:codexProject.areas[1].id,title:"Дешёвая задача")
    light.activity = [
        Activity(date:day(2026,11,12,9),label:"Claude Code",text:"Итог",runID:runThree,
                 reportedModel:"sonnet",tokens:TokenUsage(input:900,output:100),seconds:3600),
        // Замер без отчёта о токенах: CLI промолчал, но отработанное время в статистику попадает.
        Activity(date:day(2026,11,12,10),label:"Codex",text:"Шаг",runID:runThree,seconds:60)
    ]
    var other = Card(project:otherProject.id,area:otherProject.areas[1].id,title:"Чужой проект")
    other.activity = [Activity(date:day(2026,11,11,15),label:"Codex",text:"Итог",runID:UUID(),
                               reportedModel:"gpt-5-mini",tokens:TokenUsage(input:100,output:50),seconds:7200)]
    board.cards = [heavy,light,other]

    let all = UsageStatistics(board:board)
    precondition(all.records.count == 5 && all.total.total == 14650 && all.sessions == 4)
    precondition(all.totalSeconds == 11760)
    precondition(all.models == ["gpt-5","gpt-5-mini","sonnet"])
    let leaders = all.tasks
    precondition(leaders.map(\.title) == ["Дорогая задача","Дешёвая задача","Чужой проект"])
    precondition(leaders[0].usage.total == 13500 && leaders[0].sessions == 2 && leaders[0].answers == 2)
    precondition(leaders[0].seconds == 900 && leaders[1].seconds == 3660 && leaders[1].answers == 2)
    precondition(leaders[0].engines == [.codex] && leaders[0].models == ["gpt-5"])
    precondition(leaders[0].projectName == "Первый" && leaders[1].agent == codexProject.areas[1].agent)
    // По времени порядок задач другой: дешёвая по токенам работа может идти часами.
    precondition(all.tasks(by:.time).map(\.title) == ["Чужой проект","Дешёвая задача","Дорогая задача"])
    precondition(leaders[0].text(.tokens) == TokenCount.exact(13500) && leaders[0].text(.time) == "15 мин")

    let days = all.byDay(calendar:calendar)
    precondition(days.count == 3 && days.map(\.usage.total) == [13500,150,1000])
    precondition(days.map(\.seconds) == [900,7200,3660])
    precondition(days[0].value(.tokens) == 13500 && days[0].value(.time) == 15)
    let hours = all.byHour(calendar:calendar)
    precondition(hours.count == 24 && hours[9].usage.total == 10000 && hours[21].usage.total == 4500)
    precondition(hours[15].usage.total == 150 && hours[0].usage.isEmpty && hours[0].isEmpty)
    precondition(hours[9].seconds == 4200 && hours[15].seconds == 7200)
    precondition(hours[10].usage.isEmpty && hours[10].seconds == 60 && !hours[10].isEmpty)

    // Срез по проектам: вся программа видна по проектам, порядок зависит от выбранной меры.
    let byTokens = all.byProject(by:.tokens)
    precondition(byTokens.map(\.name) == ["Первый","Второй"])
    precondition(byTokens[0].usage.total == 14500 && byTokens[0].seconds == 4560)
    precondition(byTokens[0].tasks == 2 && byTokens[0].sessions == 3)
    precondition(byTokens[1].id == otherProject.id && byTokens[1].tasks == 1)
    precondition(all.byProject(by:.time).map(\.name) == ["Второй","Первый"])

    var filter = UsageFilter()
    filter.period = .all
    filter.project = otherProject.id
    let scoped = all.filtered(by:filter,calendar:calendar)
    precondition(scoped.total.total == 150 && scoped.totalSeconds == 7200 && scoped.tasks.count == 1)
    precondition(scoped.byProject().count == 1)
    filter.project = nil
    filter.engine = .claude
    let claudeOnly = all.filtered(by:filter,calendar:calendar)
    precondition(claudeOnly.tasks.map(\.title) == ["Дешёвая задача"] && claudeOnly.total.total == 1000)
    precondition(claudeOnly.totalSeconds == 3600)
    filter.engine = nil
    filter.model = "gpt-5"
    precondition(all.filtered(by:filter,calendar:calendar).total.total == 13500)
    filter.model = nil
    filter.period = .custom
    filter.from = day(2026,11,11,0)
    filter.to = day(2026,11,11,0)
    let oneDay = all.filtered(by:filter,calendar:calendar)
    precondition(oneDay.records.count == 1 && oneDay.tasks.map(\.title) == ["Чужой проект"])
    filter.period = .week
    let week = all.filtered(by:filter,now:day(2026,11,12,23),calendar:calendar)
    precondition(week.records.count == 5)
    precondition(all.filtered(by:filter,now:day(2026,11,30,12),calendar:calendar).records.isEmpty)
    precondition(UsageFilter().summary().contains("30 дней") && UsageFilter().summary().contains("все проекты"))
    precondition(filter.summary().contains("7 дней"))
    filter.project = otherProject.id
    precondition(filter.summary(project:otherProject.name).contains("Второй"))
    precondition(UsageMetric.tokens.axis == "токены" && UsageMetric.time.axis == "минуты")
    precondition(UsageMetric.time.text(tokens:1500,seconds:90) == "1 мин")
    precondition(UsageMetric.tokens.value(tokens:1500,seconds:90) == 1500 && UsageMetric.time.value(tokens:1500,seconds:90) == 1.5)
    print("PASS · статистика считает токены и время по дням, часам, проектам и задачам и отвечает на фильтры")
}
