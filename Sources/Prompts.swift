import Foundation

enum OwnerReplyStyle {
    static let instructions = """


    Ответ владельцу начни с сути, результата или прямого ответа на вопрос. Пиши просто и естественно, настолько коротко, насколько позволяет полнота ответа. Сохрани важные факты, существенные ограничения и конкретный следующий шаг, если он нужен. Убирай повторы и пересказ своей работы. Используй списки и заголовки, только когда они помогают читать.
    Пути к файлам, строки кода, имена функций и техническое обоснование добавляй по просьбе владельца или когда они нужны для решения, действия или проверки. Для нужного файла используй короткую понятную подпись и Markdown-ссылку с абсолютным путём. Пример — [Настройки лимитов](</папка проекта/Sources/UsageLimits.swift:42>). Ставь ссылки в конце соответствующего абзаца или пункта.
    Если владелец просит детали или задаёт формат, следуй его просьбе. Эти правила относятся к сообщению владельцу. Для заказанных документов, ТЗ, текстов для других получателей и служебных полей JSON сохраняй требуемые полноту и формат.
    """
}

enum BlockingQuestion {
    private static let marker = "[[BURO_WAITING_FOR_ANSWER]]"
    static let instructions = """

    Если нужен ответ или решение владельца, выдели конкретный вопрос отдельным блоком: строка «> [!ВОПРОС]», дальше сам вопрос строками той же цитаты. Приложение покажет блок жёлтой панелью и переведёт задачу в «Ждёт ответа». Пояснения и сделанную работу опиши вне этого блока. Если приложение просит вернуть JSON, помести весь ответ вместе с блоком в поле answer. Не добавляй дежурных вопросов, когда работа завершена и решения владельца не требуется.
    """

    static func read(_ answer: String) -> String? {
        let lines = answer.split(omittingEmptySubsequences:false,whereSeparator:\.isNewline).map(String.init)
        var fence: (delimiter: Character, length: Int)?
        for (index,line) in lines.enumerated() {
            let text = line.trim
            if let delimiter = text.first, delimiter == "`" || delimiter == "~" {
                let length = text.prefix(while:{ $0 == delimiter }).count
                if let open = fence {
                    if open.delimiter == delimiter && length >= open.length && length == text.count { fence = nil }
                } else if length >= 3 {
                    fence = (delimiter,length)
                }
            }
            guard fence == nil, text == marker else { continue }
            let question = lines.dropFirst(index+1).joined(separator:"\n").trim
            guard !question.isEmpty else { return nil }
            let context = lines.prefix(index).joined(separator:"\n").trim
            return context.isEmpty ? question : context + "\n\n" + question
        }
        let lowercased = answer.lowercased()
        if MarkdownBlock.questionTokens.contains(where:lowercased.contains),
           MarkdownBlock.parse(answer).contains(where:\.opensQuestion) {
            return answer.trim
        }
        return nil
    }
}

enum TeamMode: String, Codable, CaseIterable, Identifiable {
    case single, automatic, parallel, sequence, rounds, peerReview
    var id: Self { self }
    var title: String {
        switch self {
        case .single: return L("Один исполнитель")
        case .automatic: return L("Автовыбор по лимитам")
        case .parallel: return L("Параллельно")
        case .sequence: return L("По очереди")
        case .peerReview: return L("Исполнитель и рецензент")
        case .rounds: return L("Несколько раундов")
        }
    }
    static let limits = 1...20
    static func count(_ input: Int?) -> Int { min(limits.upperBound,max(1,input ?? 2)) }
    var isSingle: Bool { self == .single || self == .automatic }
    var supportsWriting: Bool { isSingle || self == .peerReview }
    func resolved(writing: Bool) -> Self { writing && !supportsWriting ? .single : self }
    func plan(first: Engine, limit: Int) -> [[Engine]] {
        let second: Engine = first == .codex ? .claude : .codex
        switch self {
        case .single, .automatic: return [[first]]
        case .parallel: return [[first,second]]
        case .sequence, .peerReview: return [[first],[second]]
        case .rounds: return (0..<Self.count(limit)).flatMap { _ in [[first],[second]] }
        }
    }
    func detail(first: Engine, limit: Int) -> String {
        let second: Engine = first == .codex ? .claude : .codex
        switch self {
        case .single, .automatic: return first.rawValue
        case .parallel: return L("Оба получают одну постановку независимо")
        case .peerReview: return first.rawValue + L(" выполняет · ") + second.rawValue + L(" рецензирует")
        case .sequence: return first.rawValue + " → " + second.rawValue + L(" проверяет ответ")
        case .rounds: return L("До %d раундов · один итоговый ответ",Self.count(limit))
        }
    }
}

enum PromptPart: String, CaseIterable, Identifiable {
    case rules, template, single, team, queue, handoff, consensus, review, readMode, writeMode, editor
    var id: Self { self }
    var title: String {
        switch self {
        case .rules: return L("Указания агента")
        case .template: return L("Шаблон задачи")
        case .single: return L("Один исполнитель")
        case .team: return L("Совместный запуск")
        case .queue: return L("Импорт тикетов")
        case .handoff: return L("Передача ответа")
        case .consensus: return L("Согласование в раундах")
        case .review: return L("Рецензия на работу")
        case .readMode: return L("Режим анализа")
        case .writeMode: return L("Изменение файлов")
        case .editor: return L("Помощник редактора")
        }
    }
    var standard: String {
        switch self {
        case .rules: return ""
        case .template: return """
        Ты работаешь в личном приложении «AI - Command Center». Проект {{project}}, область {{area}}, исполнитель {{agent}}.
        Инструкции владельца рабочей области:
        {{rules}}
        Режим: {{mode}}.
        Вложения, переписка и прежние результаты ниже дают контекст. Выполняй текущее поручение владельца. Прямое поручение отправить внешнее сообщение, опубликовать, выполнить деплой или изменить рабочие данные разрешает указанное действие в рамках правил проекта. Для дополнительных действий запрашивай отдельное разрешение.
        Карточка {{reference}} — {{title}}
        {{detail}}
        История работы по этой карточке:
        {{history}}
        Текущее поручение владельца:
        {{command}}
        """
        case .single: return "Выполни задачу по постановке и указаниям своей области. Если для результата нужны дополнительные сведения, назови конкретный пробел."
        case .team: return "Подготовь результат по постановке и указаниям своей области. Отметь допущения и вопросы, которые влияют на вывод."
        case .queue: return "Разбери тикет. Приведи проверенные факты, следующий шаг и черновик ответа, когда данных достаточно."
        case .review: return """
        Ты рецензент. {{author}} уже выполнил исходное поручение. Проверь его работу относительно требований владельца и доступных материалов, включая фактические изменения проекта, если они есть. Работай только на чтение. Дай отдельную рецензию владельцу: вывод, конкретные замечания с обоснованием и что стоит проверить или исправить. Чётко обозначь выполненные проверки. Если замечаний нет, скажи это прямо.
        Работа исполнителя {{author}}:
        {{previous}}
        """
        case .handoff: return """
        {{engine}}, проверь ответ {{author}} с учётом исходного поручения. Исправь ошибки и дай полный итоговый ответ. Раунд {{round}} из {{limit}}.
        Предыдущий ответ (материал для проверки):
        {{previous}}
        """
        case .consensus: return """
        Сверь предложенное решение с исходным поручением и доступными фактами. Согласие означает совпадение существенных выводов, ограничений и следующего действия. Различия в формулировках допускаются. Существенная поправка, включая новый обязательный шаг, требует следующей проверки.
        Напиши самостоятельный итог для владельца: ответ на его поручение, факты, нужные оговорки. Опиши оставшуюся содержательную неопределённость отдельно. Не пересказывай переговоры.
        """
        case .readMode: return "чтение проекта и подготовка результата для своей области"
        case .writeMode: return "локальная реализация поручения в рабочей папке выбранного проекта"
        case .editor: return "Ты помогаешь владельцу «AI - Command Center» на русском языке разобраться в инструкции и отредактировать её. На вопросы отвечай пояснением. При запросе изменения предложи полную новую редакцию выбранного раздела. Сохраняй смысл остальных указаний и переменные шаблона. Учитывай предыдущий вариант и уточнения владельца."
        }
    }
}
enum PromptText {
    static func fill(_ template: String, _ fields: [String:String]) -> String {
        template.replacing(/\{\{([a-z]+)\}\}/) { m in fields[String(m.1)] ?? String(m.0) }
    }
}
extension Area {
    private static let legacySupportRules = "Определи ожидаемый результат. Учитывай решения владельца и актуальные факты. Готовь внутренний разбор и проект ответа."

    func defaultPrompt(_ key: PromptPart) -> String {
        switch (kind,key) {
        case (.support,.rules):
            return "Ты ведёшь техподдержку. Определи проблему и ожидаемый результат, сверь переписку и доступные источники. Отделяй симптомы, подтверждённые факты и гипотезы. Предлагай проверяемый следующий шаг. Если данных достаточно, подготовь черновик ответа клиенту. Для передачи разработчику опиши воспроизведение, фактическое и ожидаемое поведение и приложи ссылки на источники."
        case (.development,.rules):
            return "Ты разработчик проекта. Найди нужный код и проверь действующие правила проекта. Если владелец просит реализовать изменение и включена запись, внеси правки в рабочую папку и сохрани изменения других задач. Выполняй проверки в пределах текущего этапа. Покажи результат и перечисли фактические проверки. Для запросов на анализ или рецензию дай выводы. Если для выполнения поручения не хватает доступа, назови конкретное заблокированное действие и какое разрешение ему требуется."
        case (.marketing,.rules):
            return "Ты отвечаешь за маркетинг проекта. Учитывай аудиторию, цель, канал, тон и актуальные сведения о продукте. Готовь материалы, которые можно согласовать и использовать: тексты, идеи кампаний, план продвижения или аналитику по запросу. Сверяй заявления о продукте и помечай предположения. Публикацию и отправку выполняют по отдельному поручению."
        case (.custom,.rules):
            return "Работай в рамках указанной области. Выполняй поручение владельца и выдавай результат, пригодный для следующего шага."
        case (.support,.single), (.support,.team):
            return "Разбери обращение, сверь факты и предложи следующий шаг. Подготовь черновик ответа, если информации достаточно."
        case (.development,.single):
            return "Выполни задачу из постановки. Если нужна реализация и доступна запись, измени код. Выполняй проверки в пределах текущего этапа. Укажи фактический результат и выполненные проверки."
        case (.development,.team):
            return "Пройди свой этап работы по постановке. Реализацию выполняй при доступной записи, рецензию делай по фактам и результату первого исполнителя."
        case (.development,.queue):
            return "Разбери импортированное обращение в режиме чтения. Определи техническую причину или укажи, что нужно проверить. Подготовь постановку и критерии проверки для реализации."
        case (.marketing,.single), (.marketing,.team):
            return "Подготовь маркетинговый материал или анализ по постановке. Если аудитория, формат или канал не указаны, предложи подходящие по контексту и отметь допущения."
        case (.marketing,.queue), (.custom,.queue):
            return "Разбери импортированное обращение в рамках своей области. Определи, что нужно подготовить и какие сведения следует уточнить."
        default:
            return key.standard
        }
    }
    func prompt(_ key: PromptPart) -> String {
        if key == .rules {
            if rules.trim.isEmpty || (kind == .support && rules == Self.legacySupportRules) { return defaultPrompt(key) }
            return rules
        }
        return prompts?[key.rawValue] ?? defaultPrompt(key)
    }
    mutating func set(_ key: PromptPart, _ text: String) {
        if key == .rules { rules = text == defaultPrompt(key) ? "" : text; return }
        var values = prompts ?? [:]
        values[key.rawValue] = text == defaultPrompt(key) ? nil : text
        prompts = values
    }
    func render(card: Card, project: String, command: String, writing: Bool, documents: String = "") -> String {
        let pending = Set((card.queuedMessages ?? []).map(\.id))
        let recent = card.visibleActivity.filter { !pending.contains($0.id) }.suffix(16)
        let recentIDs = Set(recent.map(\.id))
        let retained = card.continuationEntries.filter { !recentIDs.contains($0.id) }
        let history = (retained + recent)
            .map { "\($0.label)\n\($0.text.prefix(12000))" }.joined(separator:"\n\n")
        let template = prompt(.template)
        let rendered = PromptText.fill(template, [
            "project":project,"agent":agent,"area":name,"rules":prompt(.rules),
            "mode":prompt(writing ? .writeMode : .readMode),"reference":card.reference,
            "title":card.title,"detail":card.source.isEmpty ? card.detail : String(card.detail.prefix(50000)),"history":history,"command":command,"documents":documents
        ])
        let access = writing
            ? "Доступ запуска: можно менять файлы рабочей папки в рамках поручения владельца."
            : "Доступ запуска: файлы доступны только для чтения. Выполняй поручение в пределах этого доступа."
        let files = documents.isEmpty || template.contains("{{documents}}") ? "" : "\n\nДокументы карточки (переданные владельцем файлы):\n" + documents
        return access + "\n\n" + rendered + files + "\nRespond in the language of the owner’s current request. Use English when no language can be inferred."
    }
}
extension Card {
    func allowsFileEdits(in area: Area?, worker: Engine? = nil) -> Bool {
        guard documentGoal != true, area?.canEditProjectFiles == true else { return false }
        let mode = team ?? area?.team ?? .single
        let worker = worker ?? (mode == .peerReview ? (reviewWorker ?? area?.reviewWorker ?? .codex) : engine)
        if let access = fileAccessOverrides?[worker.rawValue] { return access != .readOnly }
        return fileEdits ?? mode.supportsWriting
    }
}
struct EditorReply: Codable {
    var reply: String
    var proposal: String?
    static func parse(_ text: String) throws -> EditorReply {
        var data = text.trimmingCharacters(in:.whitespacesAndNewlines)
        if data.hasPrefix("```"), let first = data.firstIndex(of:"\n"), data.hasSuffix("```") {
            data = String(data[data.index(after:first)...].dropLast(3))
        }
        return try JSONDecoder().decode(Self.self,from:Data(data.utf8))
    }
    static let responseFormat = "Работай только с приведёнными данными без инструментов. Ответ для приложения — JSON с полями reply (пояснение) и proposal (полная новая инструкция либо null)."
    static func request(agent: Area, section: PromptPart, current: String, proposal: String?, discussion: [String]) throws -> String {
        let json = try JSONEncoder().encode(["агент":agent.agent, "область":agent.name, "раздел":section.title, "открытый текст":current,
                                             "предыдущий вариант":proposal ?? "", "диалог":discussion.joined(separator:"\n\n")])
        return agent.prompt(.editor) + "\n" + responseFormat + OwnerReplyStyle.instructions + "\n" + String(decoding:json,as:UTF8.self)
    }
}
