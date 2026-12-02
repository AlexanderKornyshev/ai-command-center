import AppKit
import Foundation
import SwiftUI

/// Доска, переписка и действия карточки для телефона. Проверки доступа и запуск остаются на Mac.
@MainActor final class MobileAPI {
    private let store: Workspace
    private let agents: Agents
    private let token: String
    private let assets: MobileAssets
    /// Порядок разделов на телефоне: сначала то, что ждёт владельца.
    static let stageOrder: [Stage] = [.awaitingAnswer,.active,.queued,.review,.inbox,.done]
    private static let stamp = ISO8601DateFormatter()
    private static let types = ["html":"text/html; charset=utf-8","js":"text/javascript; charset=utf-8",
                                "css":"text/css; charset=utf-8","webmanifest":"application/manifest+json; charset=utf-8",
                                "png":"image/png","jpg":"image/jpeg","svg":"image/svg+xml"]

    init(store: Workspace, agents: Agents, token: String, assets: MobileAssets = .standard) {
        self.store = store; self.agents = agents; self.token = token; self.assets = assets
    }

    func respond(to request: MobileRequest) -> MobileResponse {
        guard request.path.hasPrefix("/api/") else { return asset(request) }
        guard let credential = request.credential, MobilePairing.matches(credential,token) else {
            return .fault(401,"Нужен код доступа. Открой ссылку с Mac ещё раз.")
        }
        return respondAuthenticated(to:request)
    }

    func respondAuthenticated(to request: MobileRequest, remote: Bool = false) -> MobileResponse {
        let parts = request.path.split(separator:"/").dropFirst().map(String.init)
        if parts == ["board"], request.method == "GET" { return .json(board(remote:remote)) }
        guard request.path.hasPrefix("/api/"), parts.first == "cards", (2...3).contains(parts.count), let id = UUID(uuidString:parts[1]),
              let card = store.board.cards.first(where:{ $0.id == id }) else { return .fault(404,"Задача не найдена.") }
        switch (request.method,parts.count > 2 ? parts[2] : "") {
        case ("GET",""): return .json(detail(card))
        case ("POST","message"):
            let body = request.json
            let id = (body["requestID"] as? String).flatMap(UUID.init(uuidString:))
            guard !remote || id != nil else { return .fault(400,"Нужен идентификатор поручения.") }
            return send(card,text:body["text"] as? String ?? "",remoteID:remote ? id : nil)
        case ("POST","approval"): return approve(card,body:request.json)
        case ("POST","stop"):
            if remote {
                guard let run = request.json["runID"] as? String, let id = UUID(uuidString:run),
                      agents.runID(for:card.id) == id else { return .fault(409,"Этот запуск уже завершён.") }
            }
            agents.stop(card.id)
            return reply(card.id)
        case ("POST","viewed"):
            let seen = (request.json["resultID"] as? String).flatMap(UUID.init(uuidString:))
            if let result = remote ? seen : card.unreadResultID { store.markResultViewed(result,on:card.id) }
            return reply(card.id)
        default: return .fault(405,"Действие не поддерживается.")
        }
    }

    // MARK: Доска

    private func board(remote: Bool) -> [String:Any] {
        let cards = store.board.cards.filter(\.onWorkingBoard)
        return [
            "app":["name":"AI - Command Center","version":AppVersion.current?.version ?? "",
                   "build":AppVersion.current?.build ?? "","theme":ThemeManager.shared.theme.rawValue],
            "projects":store.board.projects.map {
                var project: [String:Any] = ["id":$0.id.uuidString,"name":$0.name,"pending":agents.pending(in:$0.id)]
                if !remote { project["folder"] = $0.folder }
                return project
            },
            "stages":Self.stageOrder.map { ["name":$0.title,"color":hex($0.tint)] },
            "waiting":cards.filter { agents.stage(for:$0) == .awaitingAnswer }.count,
            "pending":agents.pendingCount,
            "cards":cards.map(summary)
        ]
    }
    private func summary(_ card: Card) -> [String:Any] {
        let area = store.area(for:card)
        let last = card.visibleActivity.last { $0.isConversationEntry }
        // Телефон отсчитывает от «started» сам, а на паузе показывает замерший «run».
        let timer = agents.started[card.id]
        let now = Date()
        let elapsed = timer?.elapsed(at:now) ?? 0
        let paused = timer?.paused == true
        let ticking = timer != nil && !paused ? now.addingTimeInterval(-elapsed) : nil
        return [
            "id":card.id.uuidString,
            "project":card.project.uuidString,
            "title":card.title,
            "reference":card.reference,
            "stage":agents.stage(for:card).title,
            "waitingForAnswer":agents.stage(for:card) == .awaitingAnswer,
            "agent":area?.agent ?? "",
            "area":area?.name ?? "",
            "photo":area?.photo ?? "",
            "color":hex(area?.tint ?? Color.pine),
            "running":agents.progress[card.id] != nil,
            "progress":agents.progress[card.id] ?? "",
            "unread":card.unreadResultID != nil,
            "approvals":agents.approvals[card.id]?.count ?? 0,
            "starred":card.starredAt != nil,
            "preview":preview(last),
            "updated":Self.stamp.string(from:card.updated),
            "started":ticking.map(Self.stamp.string(from:)) ?? "",
            "paused":paused,
            "run":elapsed,
            "worked":card.workedTime + (paused ? elapsed : 0)
        ]
    }
    /// Короткая строка на плитке: без выделений, заголовков и жёлтого блока вопроса.
    private func preview(_ entry: Activity?) -> String {
        guard let entry else { return "" }
        var text = entry.text
        for pattern in [#"\[!\s*[^\]]+\]"#, #"(?m)^[>#\s]+"#, #"[*`]"#] {
            text = text.replacingOccurrences(of:pattern,with:"",options:.regularExpression)
        }
        text = text.replacingOccurrences(of:#"\s+"#,with:" ",options:.regularExpression).trim
        let author = entry.label == "Поручение" ? "Ты: " : ""
        return author + (text.count > 160 ? String(text.prefix(160)) + "…" : text)
    }

    // MARK: Карточка

    private func detail(_ card: Card) -> [String:Any] {
        let area = store.area(for:card)
        let mode = (card.team ?? area?.team ?? .single).resolved(writing:card.allowsFileEdits(in:area))
        let worker = mode == .peerReview ? (card.reviewWorker ?? area?.reviewWorker ?? .codex) : card.engine
        var payload = summary(card)
        payload["detail"] = card.detail
        payload["draft"] = card.draft
        payload["mode"] = mode.title
        payload["engine"] = worker.rawValue
        payload["model"] = ChatModels.title(card.model(for:worker,area:area),for:worker)
        payload["effort"] = card.effort(for:worker,area:area)?.title ?? "Авто"
        payload["speed"] = card.speed(for:worker,area:area)?.title ?? L("Обычная")
        payload["access"] = area.map { card.fileAccess(for:worker,writing:card.allowsFileEdits(in:$0,worker:worker)).title }
            ?? AgentFileAccess.readOnly.title
        payload["documents"] = (card.documents ?? []).map(\.name)
        payload["queued"] = (card.queuedMessages ?? []).map(\.text)
        payload["waitingAnswer"] = card.stage == .awaitingAnswer
        payload["runID"] = agents.runID(for:card.id)?.uuidString
        payload["resultID"] = card.unreadResultID?.uuidString
        payload["messages"] = card.visibleActivity.filter { $0.isConversationEntry }.map(message)
        payload["approvals"] = (agents.approvals[card.id] ?? []).map { request in
            ["token":request.token.uuidString,"engine":request.engine.rawValue,"title":request.title,
             "reason":request.reason ?? "","details":request.details]
        }
        if let issue = store.error { payload["issue"] = issue }
        return payload
    }
    private func message(_ entry: Activity) -> [String:Any] {
        let kind = entry.label == "Поручение" ? "user" : (Engine.allCases.contains { $0.rawValue == entry.label } ? "agent" : "system")
        let details = kind == "agent"
            ? [entry.role,entry.reportedModel ?? entry.requestedModel,entry.requestedEffort?.title,entry.requestedSpeed?.title,
               entry.speedApplied == false ? L("Скорость не включена") : nil].compactMap { $0 }.joined(separator:" · ")
            : ""
        return [
            "id":entry.id.uuidString,
            "kind":kind,
            "author":kind == "user" ? "Ты" : (kind == "agent" ? [entry.authorName,entry.label].compactMap { $0 }.joined(separator:" · ") : entry.label),
            "details":details,
            "photo":entry.authorPortrait ?? "",
            "question":entry.role == "Вопрос",
            "time":Self.stamp.string(from:entry.date),
            "text":entry.text,
            "files":entry.attachedFiles ?? []
        ]
    }

    // MARK: Действия

    private func send(_ card: Card, text: String, remoteID: UUID?) -> MobileResponse {
        let message = text.trim
        guard !message.isEmpty else { return .fault(400,"Введи текст поручения.") }
        if let remoteID, let queued = card.remoteMessages?[remoteID] {
            guard card.activity.contains(where:{ $0.id == remoteID && $0.text == message }) else {
                return .fault(409,"Этот идентификатор уже использован для другого поручения.")
            }
            return reply(card.id,queued:queued)
        }
        guard store.draftImports[card.id] == nil else { return .fault(409,"Приложение прикрепляет файлы к этой задаче.") }
        guard let current = store.board.cards.first(where:{ $0.id == card.id }) else { return .fault(404,"Задача не найдена.") }
        if agents.progress[card.id] != nil {
            guard agents.enqueueMessage(card.id,text:message,store:store,remoteID:remoteID) else {
                return .fault(409,store.error ?? "Сообщение не удалось поставить в очередь запуска.")
            }
            return reply(card.id,queued:true)
        }
        agents.launch(current,command:message,store:store,remoteID:remoteID)
        let accepted = remoteID.map { id in store.board.cards.first(where:{ $0.id == card.id })?.remoteMessages?[id] != nil }
        guard accepted ?? agents.scheduled(card.id) else { return .fault(409,store.error ?? "Запуск не начался. Проверь задачу на Mac.") }
        return reply(card.id)
    }
    private func approve(_ card: Card, body: [String:Any]) -> MobileResponse {
        guard let offered = body["token"] as? String, let allow = body["allow"] as? Bool else {
            return .fault(400,"Нужны код запроса и решение.")
        }
        guard let request = agents.approvals[card.id]?.first(where:{ $0.token.uuidString == offered }) else {
            return .fault(409,"Запрос уже решён.")
        }
        agents.answerApproval(request,for:card.id,allow:allow)
        if agents.approvals[card.id]?.contains(where:{ $0.token == request.token }) == true {
            return .fault(409,store.error ?? "Не удалось применить решение.")
        }
        return reply(card.id)
    }
    private func reply(_ id: UUID, queued: Bool = false) -> MobileResponse {
        guard let card = store.board.cards.first(where:{ $0.id == id }) else { return .fault(404,"Задача не найдена.") }
        return .json(["queued":queued,"card":detail(card)])
    }

    // MARK: Файлы приложения

    private func asset(_ request: MobileRequest) -> MobileResponse {
        guard request.method == "GET" else { return .fault(405,"Поддерживается только чтение.") }
        if request.path.hasPrefix("/portrait/") {
            let key = String(request.path.dropFirst("/portrait/".count))
            guard Portrait.keys.contains(key), let data = assets.read(key + ".jpg",from:assets.portraits) else {
                return .fault(404,"Портрет не найден.")
            }
            return .file(data,type:"image/jpeg")
        }
        let name = request.path == "/" ? "index.html" : (request.path == "/favicon.ico" ? "icon-192.png" : String(request.path.dropFirst()))
        guard let data = assets.read(name,from:assets.mobile) else { return .fault(404,"Файл не найден.") }
        let type = Self.types[URL(fileURLWithPath:name).pathExtension] ?? "application/octet-stream"
        return .file(data,type:type)
    }
    private func hex(_ color: Color) -> String {
        guard let srgb = NSColor(color).usingColorSpace(.sRGB) else { return "#8aa0b8" }
        func byte(_ value: CGFloat) -> Int { Int((min(1,max(0,value))*255).rounded()) }
        return String(format:"#%02x%02x%02x",byte(srgb.redComponent),byte(srgb.greenComponent),byte(srgb.blueComponent))
    }
}
