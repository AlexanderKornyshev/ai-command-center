import SwiftUI

struct RemovedCards: View {
    @ObservedObject var store: Workspace
    let open: (Card) -> Void
    @Environment(\.dismiss) private var dismiss
    @ViewState private var choices: [UUID:UUID] = [:]
    @ViewState private var items: [Card] = []
    @ViewState private var error = ""

    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Text(L("Корзина")).font(.headline)
                Spacer()
                Button(L("Закрыть")) { dismiss() }.keyboardShortcut(.cancelAction)
            }
            Text(L("На доске появится новая карточка с перепиской. Удаление прежней карточки на других устройствах сохранится."))
            if !error.isEmpty { Text(error).foregroundStyle(.orange) }
            if items.isEmpty { Text(L("Корзина пуста.")) }
            if store.board.projects.isEmpty { Text(L("Для восстановления сначала создайте проект.")) }
            List(items) { card in
                HStack {
                    Text(card.title).lineLimit(2)
                    Spacer()
                    Picker(L("Проект"),selection:Binding(get:{ choices[card.id] },set:{ choices[card.id] = $0 })) {
                        Text(L("Выберите проект")).tag(nil as UUID?)
                        ForEach(store.board.projects.filter { !$0.areas.isEmpty }) { Text($0.name).tag(Optional($0.id)) }
                    }.frame(width:235)
                    Button(L("Вернуть копию")) {
                        guard let project = choices[card.id] else { return }
                        do { open(try store.restoreCopy(card.id,into:project)) }
                        catch { self.error = error.localizedDescription }
                    }.disabled(choices[card.id] == nil)
                }.padding(.vertical,4)
            }
        }.padding(18).frame(minWidth:600,minHeight:380)
        .onAppear {
            do {
                items = try store.trashItems()
                for card in items where store.board.projects.contains(where:{ $0.id == card.project && !$0.areas.isEmpty }) {
                    choices[card.id] = card.project
                }
            } catch { self.error = error.localizedDescription }
        }
    }
}

struct HistoryRow: Identifiable {
    let card: Card
    let job: UbuntuJob
    let id: UUID
    let date: Date
    var project: String { job.preview?.params.codex_project ?? "" }
    func matches(_ text: String) -> Bool {
        text.trim.isEmpty || [job.id ?? "",project,job.proof?.commit ?? "",card.title].contains {
            $0.localizedCaseInsensitiveContains(text.trim)
        }
    }
    static func all(_ board: Board) -> [Self] {
        var entries: [HistoryRow] = []
        for card in board.cards {
            for event in card.activity {
                if let job = event.ubuntuReceipt {
                    entries.append(Self(card:card,job:job,id:event.id,date:event.date))
                }
            }
            if let job = card.ubuntuJob {
                entries.append(Self(card:card,job:job,id:card.id,date:card.updated))
            }
        }
        return entries.sorted { $0.date > $1.date }
    }
}

struct OpenCodeHistory: View {
    @ObservedObject var store: Workspace
    let open: (Card) -> Void
    @Environment(\.dismiss) private var dismiss
    @ViewState private var query = ""
    @ViewState private var entries: [HistoryRow] = []
    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Text(L("Задания OpenCode")).font(.headline)
                Spacer()
                Button(L("Обновить")) { entries = HistoryRow.all(store.statisticsBoard()) }
                Button(L("Закрыть")) { dismiss() }.keyboardShortcut(.cancelAction)
            }
            TextField(L("ID задания, проект, коммит или название"),text:$query)
            let found = entries.filter { $0.matches(query) }
            Text(L("Найдено %d из %d",found.count,entries.count)).font(.caption)
            List(found) { row in
                VStack(alignment:.leading,spacing:6) {
                    HStack {
                        Text(row.project + " · " + row.card.title).lineLimit(2)
                        Spacer()
                        Button(L("Открыть")) { open(row.card) }
                    }
                    Text(row.date.formatted() + " · " + (row.job.proof?.title ?? row.job.title)).font(.callout)
                    Text([row.job.id,row.job.proof?.commit].compactMap { $0 }.joined(separator:" · "))
                        .font(.caption.monospaced()).textSelection(.enabled)
                    if let reason = row.job.reason { Text(reason).foregroundStyle(.orange) }
                }.padding(.vertical,6)
            }
        }.padding(18).frame(minWidth:650,minHeight:470)
        .onAppear { entries = HistoryRow.all(store.statisticsBoard()) }
    }
}

struct TaskQuickStart: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Text(L("Как начать")).font(.title2)
                Spacer()
                Button(L("Закрыть")) { dismiss() }.keyboardShortcut(.cancelAction)
            }
            ScrollView {
                VStack(alignment:.leading,spacing:12) {
                    Text(L("1. Выберите проект слева и создайте задачу (⌘ N)."))
                    Text(L("2. Над меню «Другие режимы» укажите цель. В одной карточке можно менять режимы."))
                    Text(L("3. Напишите поручение. В чате нажмите ⌘ Return. В OpenCode проверьте задание и подтвердите запуск."))
                    Divider()
                    Text(L("Ответ — Codex или Claude Code с учётом лимитов."))
                    Text(L("Документ — Codex подготовит новую версию, Claude Code проверит её. Откройте «Результат» и сохраните нужный ответ в Word."))
                    Text(L("Код — OpenCode на Ubuntu. Для правок в отдельной ветке подтвердите публикацию. Проверенный коммит доступен в «Разработка → Изменения и история»."))
                    Text(L("Сайт — отправьте вопрос в ChatGPT или Claude и добавьте последний ответ из открытого разговора."))
                    Divider()
                    Text(L("Что дальше")).font(.headline)
                    ForEach(["ACCEPT","REPAIR","BLOCK"],id:\.self) { code in
                        Text(OpenCodeVerdict.title(code) + " · " + OpenCodeVerdict.hint(code))
                    }
                    Text(L("В фоне Центр уведомляет о результате, ошибке и запросе подтверждения. Нажмите на уведомление, чтобы открыть задачу."))
                    Text(L("«Задания OpenCode» показывает историю на этом Mac. В «Корзине» можно вернуть удалённую карточку копией."))
                }.frame(maxWidth:.infinity,alignment:.leading)
            }
        }.padding(20).frame(minWidth:560,minHeight:510)
    }
}
