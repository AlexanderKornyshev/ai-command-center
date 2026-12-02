import AppKit
import SwiftUI
import UniformTypeIdentifiers

// Select the property wrapper when building with Command Line Tools.
typealias ViewState<Value> = SwiftUI.State<Value>

enum AppTheme: String, CaseIterable, Identifiable {
    case dark, light, beige
    var id: String { rawValue }
    var label: String {
        switch self {
        case .dark: return L("Тёмная")
        case .light: return L("Светлая")
        case .beige: return L("Бежевая")
        }
    }
    var colorScheme: ColorScheme { self == .dark ? .dark : .light }
    var appearance: NSAppearance? { NSAppearance(named:self == .dark ? .darkAqua : .aqua) }
}

final class ThemeManager: ObservableObject {
    static let shared = ThemeManager()
    private static let key = "appTheme"
    @Published var theme: AppTheme {
        didSet {
            UserDefaults.standard.set(theme.rawValue,forKey:Self.key)
            applyAppearance()
        }
    }
    private init() {
        theme = AppTheme(rawValue:UserDefaults.standard.string(forKey:Self.key) ?? "") ?? .dark
    }
    func applyAppearance() { MainActor.assumeIsolated { NSApp?.appearance = theme.appearance } }
}

private struct Palette {
    let paper, sidebar, panel, ink, pine, sage, muted: Color
    let hairline, unreadResult: Color
    // Заливка кнопки «Создать и в работу».
    let violet: Color
    // Labels and separators drawn straight over a background, plus the fill behind code.
    let faint, rule, code: Color
    let question, questionEdge: Color
    let userBubble, agentBubble, agentName, agentInk: Color
}
private let palettes: [AppTheme:Palette] = [
    .dark: Palette(
        paper:Color(red:0.035,green:0.052,blue:0.083),
        sidebar:Color(red:0.047,green:0.071,blue:0.113),
        panel:Color(red:0.082,green:0.115,blue:0.166),
        ink:Color(red:0.92,green:0.96,blue:0.99),
        pine:Color(red:0.30,green:0.89,blue:0.94),
        sage:Color(red:0.12,green:0.35,blue:0.40),
        muted:Color(red:0.64,green:0.72,blue:0.81),
        hairline:Color(red:0.35,green:0.53,blue:0.66).opacity(0.32),
        unreadResult:Color(red:0.80,green:0.66,blue:1),
        violet:Color(red:0.46,green:0.33,blue:0.90),
        faint:Color.white.opacity(0.70),
        rule:Color.white.opacity(0.20),
        code:Color(red:0.035,green:0.052,blue:0.083),
        question:Color(red:0.20,green:0.17,blue:0.07),
        questionEdge:Color(red:0.95,green:0.78,blue:0.33),
        userBubble:Color(red:0.075,green:0.17,blue:0.20),
        agentBubble:Color(red:0.105,green:0.12,blue:0.19),
        agentName:Color(red:0.78,green:0.72,blue:1),
        agentInk:Color(red:0.72,green:0.65,blue:1)),
    .light: Palette(
        paper:Color(red:0.975,green:0.980,blue:0.990),
        sidebar:Color(red:0.895,green:0.915,blue:0.945),
        panel:Color(red:1,green:1,blue:1),
        ink:Color(red:0.07,green:0.09,blue:0.13),
        pine:Color(red:0,green:0.42,blue:0.48),
        sage:Color(red:0.78,green:0.89,blue:0.91),
        muted:Color(red:0.33,green:0.39,blue:0.45),
        hairline:Color(red:0.24,green:0.30,blue:0.38).opacity(0.38),
        unreadResult:Color(red:0.44,green:0.26,blue:0.72),
        violet:Color(red:0.42,green:0.24,blue:0.74),
        faint:Color(red:0.30,green:0.35,blue:0.42),
        rule:Color(red:0.07,green:0.09,blue:0.13).opacity(0.22),
        code:Color(red:0.930,green:0.945,blue:0.965),
        question:Color(red:1,green:0.96,blue:0.80),
        questionEdge:Color(red:0.58,green:0.40,blue:0.02),
        userBubble:Color(red:0.80,green:0.91,blue:0.94),
        agentBubble:Color(red:0.88,green:0.86,blue:0.98),
        agentName:Color(red:0.33,green:0.25,blue:0.68),
        agentInk:Color(red:0.28,green:0.21,blue:0.60)),
    .beige: Palette(
        paper:Color(red:0.955,green:0.920,blue:0.855),
        sidebar:Color(red:0.890,green:0.840,blue:0.745),
        panel:Color(red:0.990,green:0.970,blue:0.935),
        ink:Color(red:0.16,green:0.12,blue:0.07),
        pine:Color(red:0.46,green:0.27,blue:0.05),
        sage:Color(red:0.84,green:0.77,blue:0.63),
        muted:Color(red:0.38,green:0.32,blue:0.24),
        hairline:Color(red:0.32,green:0.25,blue:0.15).opacity(0.38),
        unreadResult:Color(red:0.42,green:0.24,blue:0.68),
        violet:Color(red:0.40,green:0.22,blue:0.70),
        faint:Color(red:0.36,green:0.30,blue:0.22),
        rule:Color(red:0.16,green:0.12,blue:0.07).opacity(0.26),
        code:Color(red:0.930,green:0.895,blue:0.820),
        question:Color(red:0.99,green:0.94,blue:0.76),
        questionEdge:Color(red:0.52,green:0.34,blue:0.02),
        userBubble:Color(red:0.88,green:0.82,blue:0.68),
        agentBubble:Color(red:0.91,green:0.87,blue:0.79),
        agentName:Color(red:0.40,green:0.26,blue:0.09),
        agentInk:Color(red:0.34,green:0.22,blue:0.06))
]
extension Color {
    fileprivate static var palette: Palette { palettes[ThemeManager.shared.theme] ?? palettes[.dark]! }
    static var paper: Color { palette.paper }
    static var sidebar: Color { palette.sidebar }
    static var panel: Color { palette.panel }
    static var ink: Color { palette.ink }
    static var pine: Color { palette.pine }
    static var sage: Color { palette.sage }
    static var muted: Color { palette.muted }
    static var hairline: Color { palette.hairline }
    static var unreadResult: Color { palette.unreadResult }
    static var violet: Color { palette.violet }
    static var faint: Color { palette.faint }
    static var rule: Color { palette.rule }
    static var code: Color { palette.code }
    static var question: Color { palette.question }
    static var questionEdge: Color { palette.questionEdge }
    static var userBubble: Color { palette.userBubble }
    static var agentBubble: Color { palette.agentBubble }
    static var agentName: Color { palette.agentName }
    static var agentInk: Color { palette.agentInk }
}
extension RoleKind {
    var tint: Color {
        switch self { case .support: return Color(red:0.28,green:0.89,blue:0.90); case .development: return Color(red:0.68,green:0.59,blue:1); case .marketing: return Color(red:1,green:0.62,blue:0.41); case .custom: return Color(red:0.47,green:0.75,blue:1) }
    }
}
extension Color {
    fileprivate var parts: (r: Double, g: Double, b: Double)? {
        guard let value = NSColor(self).usingColorSpace(.sRGB) else { return nil }
        return (Double(value.redComponent),Double(value.greenComponent),Double(value.blueComponent))
    }
    private static func linear(_ value: Double) -> Double { value <= 0.04045 ? value/12.92 : pow((value + 0.055)/1.055,2.4) }
    private static func gamma(_ value: Double) -> Double { value <= 0.0031308 ? value*12.92 : 1.055*pow(value,1/2.4) - 0.055 }
    private static func luminance(_ parts: (r: Double, g: Double, b: Double)) -> Double {
        0.2126*linear(parts.r) + 0.7152*linear(parts.g) + 0.0722*linear(parts.b)
    }
    /// Смешивает цвет с фоном: 0 — чистый фон, 1 — чистый цвет. Результат непрозрачный, иначе через заливку просвечивает подложка доски.
    func blend(_ fraction: Double, with base: Color) -> Color {
        guard let top = parts, let back = base.parts else { return self }
        let share = min(1,max(0,fraction))
        func mix(_ a: Double,_ b: Double) -> Double { b + (a - b)*share }
        return Color(.sRGB,red:mix(top.r,back.r),green:mix(top.g,back.g),blue:mix(top.b,back.b))
    }
    /// Цвет агента для плотной заливки под текстом темы. Насыщенность поднята: в тёмной теме яркость
    /// заливки ограничена читаемостью, и плотность цвета даёт именно насыщенность. Яркость сдвигается
    /// ровно настолько, чтобы контраст с `Color.ink` остался не ниже 4.6:1; оттенок сохраняется.
    var legibleFill: Color {
        guard let own = parts, let text = Color.ink.parts else { return self }
        var channels = [own.r,own.g,own.b]
        let top = channels.max() ?? 0, saturation = top > 0 ? (top - (channels.min() ?? 0))/top : 0
        if saturation > 0 {
            let scale = min(1,saturation*1.2 + 0.08)/saturation
            channels = channels.map { min(1,max(0,top - (top - $0)*scale)) }
        }
        var light = channels.map(Self.linear)
        let mine = Self.luminance((channels[0],channels[1],channels[2])), ink = Self.luminance(text)
        if ink > 0.5 {
            // Светлый текст темы: заливка не светлее предела.
            let limit = (ink + 0.05)/4.6 - 0.05
            if mine > limit, mine > 0 { light = light.map { $0*limit/mine } }
        } else {
            // Тёмный текст: наоборот, заливка не темнее предела.
            let limit = (ink + 0.05)*4.6 - 0.05
            if mine < limit, mine < 1 {
                let share = (limit - mine)/(1 - mine)
                light = light.map { $0 + (1 - $0)*share }
            }
        }
        return Color(.sRGB,red:Self.gamma(light[0]),green:Self.gamma(light[1]),blue:Self.gamma(light[2]))
    }
    /// Второстепенный текст поверх заливки агента: обычный `muted` на цветной подложке контраст не держит.
    /// Доля `muted` подобрана по худшему случаю — насыщенный красный цвет агента на выбранной карточке
    /// в светлой теме: при 0.28 контраст 4.63:1, при прежних 0.45 падал до 3.85:1.
    static var mutedOnTint: Color { muted.blend(0.28,with:ink) }
    /// Градиент цвета агента: плотная заливка сверху слева с переходом в фон панели.
    /// `strength` масштабирует плотность: 1 — плитка агента, меньше — карточки задач и полоса в боковой панели.
    static func agentGradient(_ tint: Color, strength: Double = 1, base: Color = .panel) -> LinearGradient {
        let fill = tint.legibleFill
        return LinearGradient(colors:[fill.blend(strength,with:base),fill.blend(0.42*strength,with:base),fill.blend(0.12*strength,with:base)],
                              startPoint:.topLeading,endPoint:.bottomTrailing)
    }
}
extension Area {
    var tint: Color {
        guard let rgb = tileRGB else { return kind.tint }
        return Color(.sRGB,red:Double(rgb >> 16 & 255)/255,green:Double(rgb >> 8 & 255)/255,blue:Double(rgb & 255)/255)
    }
    /// Заливка цветом агента: плитка на доске, карточки его задач и строка каталога в боковой панели.
    func gradient(_ strength: Double = 1, base: Color = .panel) -> LinearGradient { Color.agentGradient(tint,strength:strength,base:base) }
    /// Плотный цвет агента для подписей поверх его заливки.
    var fill: Color { tint.legibleFill }
    mutating func setTint(_ color: Color) {
        guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return }
        func byte(_ fraction:CGFloat) -> Int { Int((min(1,max(0,fraction))*255).rounded()) }
        tileRGB = byte(rgb.redComponent) << 16 | byte(rgb.greenComponent) << 8 | byte(rgb.blueComponent)
    }
}
struct AgentDrag: Codable, Transferable {
    let project: UUID
    let area: UUID
    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType:UTType(exportedAs:"app.aicommandcenter.desktop.agent"))
    }
}
struct CatalogueAgentDrag: Codable, Transferable {
    let id: UUID
    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType:UTType(exportedAs:"app.aicommandcenter.desktop.catalogue-agent"))
    }
}
extension Project {
    var orderedAreas: [Area] {
        let order = areaOrder ?? []
        return order.compactMap { id in areas.first { $0.id == id } } + areas.filter { !order.contains($0.id) }
    }
}
extension Workspace {
    @discardableResult func moveAgent(_ id:UUID, to target:UUID, in projectID:UUID) -> Bool {
        guard let index = board.projects.firstIndex(where:{ $0.id == projectID }), id != target else { return false }
        var order = board.projects[index].orderedAreas.map(\.id)
        guard let from = order.firstIndex(of:id), let to = order.firstIndex(of:target) else { return false }
        order.remove(at:from)
        order.insert(id,at:to)
        return change { $0.projects[index].areaOrder = order }
    }
}
extension Stage {
    var tint: Color {
        // On a light background the pale variants of the dark theme stop being readable.
        let dark = ThemeManager.shared.theme == .dark
        switch self {
        case .inbox: return Color.muted
        case .queued: return dark ? Color(red:0.59,green:0.72,blue:0.87) : Color(red:0.20,green:0.36,blue:0.56)
        case .active: return Color.pine
        case .awaitingAnswer: return dark ? Color.orange : Color(red:0.58,green:0.28,blue:0.01)
        case .review: return dark ? Color(red:1,green:0.72,blue:0.38) : Color(red:0.56,green:0.31,blue:0.01)
        case .done: return dark ? Color(red:0.41,green:0.88,blue:0.66) : Color(red:0.03,green:0.44,blue:0.29)
        }
    }
    var icon: String {
        switch self {
        case .inbox: return "tray"
        case .queued: return "clock"
        case .active: return "waveform"
        case .awaitingAnswer: return "questionmark.bubble"
        case .review: return "eye"
        case .done: return "checkmark.circle"
        }
    }
}
struct SolidButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size:12,weight:.semibold)).foregroundStyle(Color.paper).padding(.horizontal,13).padding(.vertical,9).background(Color.pine.opacity(configuration.isPressed ? 0.78 : 1),in:RoundedRectangle(cornerRadius:8)).opacity(enabled ? 1 : 0.45)
    }
}
/// Фиолетовая кнопка запуска: та же форма, что у основной, но другой смысл действия.
struct VioletButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size:12,weight:.semibold)).foregroundStyle(.white).padding(.horizontal,13).padding(.vertical,9).background(Color.violet.opacity(configuration.isPressed ? 0.78 : 1),in:RoundedRectangle(cornerRadius:8)).opacity(enabled ? 1 : 0.45)
    }
}
struct SoftButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size:12,weight:.medium)).foregroundStyle(Color.ink).padding(.horizontal,10).padding(.vertical,8).background(Color.panel.opacity(configuration.isPressed ? 0.6 : 1),in:RoundedRectangle(cornerRadius:8)).overlay(RoundedRectangle(cornerRadius:8).stroke(Color.hairline)).opacity(enabled ? 1 : 0.5)
    }
}
struct Mark: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius:10).fill(Color.pine.opacity(0.10))
            Image(systemName:"scope").font(.system(size:25,weight:.semibold)).foregroundStyle(Color.pine)

        }.frame(width:38,height:38)
    }
}
struct Portrait: View {
    let key: String
    let size: CGFloat
    static let options: [(key: String, name: String)] = [
        ("support","Марк"), ("development","Инженер"), ("marketing","Маркетолог"),
        ("pilot","Пилот"), ("orion","Орион"), ("iris","Ирис"), ("vector","Вектор"),
        ("vera","Вера"), ("atlas","Атлас"), ("nora","Нора"), ("flint","Флинт"),
        ("mica","Мика"), ("jun","Джун"), ("saffron","Шафран"), ("fjord","Фьорд"),
        ("ada","Ада"), ("copper","Купер"), ("rio","Рио")
    ]
    static let keys = options.map(\.key)
    private static let images: [String:NSImage] = Dictionary(uniqueKeysWithValues:keys.compactMap { key in
        guard let url = Bundle.main.url(forResource:key,withExtension:"jpg",subdirectory:"Portraits"),
              let image = NSImage(contentsOf:url) else { return nil }
        return (key,image)
    })
    static func image(for key: String) -> NSImage? { images[key] }
    var body: some View {
        Group {
            if let image = Self.image(for:key) { Image(nsImage:image).resizable().scaledToFill() }
            else { Image(systemName:"person.crop.circle.fill").resizable().foregroundStyle(Color.muted) }
        }.frame(width:size,height:size).clipShape(Circle()).overlay(Circle().stroke(Color.faint,lineWidth:1)).accessibilityHidden(true)
    }
}
/// Сводка задач агента для карточки на доске: что он ведёт сейчас и что уже ждёт владельца.
struct AgentLoad: Equatable {
    var total = 0, tickets = 0, working = 0, waiting = 0, unread = 0
    /// Задачи, где ход за владельцем: заданный вопрос и непросмотренный результат на проверке.
    var attention: Int { waiting + unread }
    static func of(_ cards: [Card], stage: (Card) -> Stage) -> AgentLoad {
        var load = AgentLoad()
        for card in cards { load.include(card,stage:stage(card)) }
        return load
    }
    mutating func include(_ card: Card, stage: Stage) {
        total += 1
        if card.isSupportTicket { tickets += 1 }
        switch stage {
        case .active: working += 1
        case .awaitingAnswer: waiting += 1
        case .review where card.unreadResultID != nil: unread += 1
        default: break
        }
    }
}
struct AreaTile: View {
    let area: Area, load: AgentLoad, active: Bool
    var left: (() -> Void)?, right: (() -> Void)?
    var choose: () -> Void, settings: () -> Void, prompts: () -> Void, export: () -> Void, remove: () -> Void
    private var count: Int { load.total }
    private var tickets: Int { load.tickets }
    private func badge(_ title: String,_ icon: String,_ tint: Color,_ value: Int, compact: Bool) -> some View {
        Label(compact ? "\(value)" : title + " · \(value)",systemImage:icon)
            .font(.system(size:11,weight:.semibold)).monospacedDigit().lineLimit(1).fixedSize()
            .padding(.horizontal,7).padding(.vertical,3)
            .foregroundStyle(tint).background(tint.opacity(0.15),in:Capsule())
            .help(title + ": \(value)")
            .accessibilityLabel(title + ": \(value)")
    }
    /// Без Spacer: ViewThatFits должен мерить сами значки, иначе широкий вариант всегда «влезает» и обрезается.
    private func attention(compact: Bool) -> some View {
        HStack(spacing:6) {
            if load.waiting > 0 { badge(L("Ждут ответа"),Stage.awaitingAnswer.icon,Stage.awaitingAnswer.tint,load.waiting,compact:compact) }
            // Непросмотренные результаты помечены той же точкой и цветом, что и карточки задач на доске.
            if load.unread > 0 { badge(L("Не просмотрено"),"circle.fill",Color.unreadResult,load.unread,compact:compact) }
        }
    }
    /// Сводка для VoiceOver и подсказки: этапы перечислены в том же порядке, что и значки.
    private var summary: String {
        var parts = [L("задач: %d",count)]
        if area.kind == .support { parts.append(L("тикетов: %d",tickets)) }
        parts.append(load.working > 0 ? L("работает: %d",load.working) : L("нет запусков"))
        if load.waiting > 0 { parts.append(L("ждут ответа: %d",load.waiting)) }
        if load.unread > 0 { parts.append(L("не просмотрено: %d",load.unread)) }
        return parts.joined(separator:", ")
    }
    var body: some View {
        ZStack(alignment:.topTrailing) {
            Button(action:choose) {
                VStack(alignment:.leading,spacing:12) {
                    HStack {
                        Portrait(key:area.photo,size:49).padding(3).overlay(Circle().stroke(area.tint.opacity(active ? 1 : 0.65),lineWidth:1.2))
                        VStack(alignment:.leading,spacing:5) {
                            if active { Label(L("Выбран"),systemImage:"checkmark.circle.fill").fontWeight(.semibold) }
                            if load.working > 0 {
                                Label(L("Работает · ") + String(load.working),systemImage:"waveform").font(.system(size:12,weight:.semibold))
                                    .padding(.horizontal,8).padding(.vertical,4).foregroundStyle(Color.paper).background(Color.pine,in:Capsule())
                            }
                            // Поверх плотной заливки плитки цвет `muted` уже не читается, подпись идёт основным цветом текста.
                            else if load.attention == 0 { Text(L("Нет запусков")) }
                        }.font(.caption)
                        Spacer()
                    }
                    if load.attention > 0 {
                        ViewThatFits(in:.horizontal) {
                            attention(compact:false)
                            attention(compact:true)
                        }.frame(maxWidth:.infinity,alignment:.leading)
                    }
                    VStack(alignment:.leading,spacing:5) {
                        Text(area.name).font(.system(size:19,weight:.semibold)).lineLimit(1)
                        HStack {
                            Text(area.agent).lineLimit(1)
                            Spacer()
                            if area.kind == .support {
                                ViewThatFits(in:.horizontal) {
                                    Text(L("Тикеты %d · Задачи %d",tickets,count - tickets)).fixedSize()
                                    HStack(spacing:4) {
                                        Label("\(tickets)",systemImage:"ticket")
                                        Label("\(count - tickets)",systemImage:"list.bullet.rectangle")
                                    }
                                }.font(.caption).monospacedDigit()
                                    .help(L("Тикеты: %d · Внутренние задачи: %d",tickets,count - tickets))
                                    .accessibilityLabel(L("Тикеты: %d, внутренние задачи: %d",tickets,count - tickets))
                            } else { Image(systemName:"square.stack").font(.caption); Text("\(count)").monospacedDigit() }
                        }.font(.system(size:12))
                    }
                }.padding(15).frame(maxWidth:.infinity,alignment:.leading).background(area.gradient(),in:RoundedRectangle(cornerRadius:12))
                    .overlay(RoundedRectangle(cornerRadius:14).stroke(active ? area.tint : area.tint.opacity(0.55),lineWidth:active ? 2 : 1))
            }.buttonStyle(.plain)
                .accessibilityLabel(area.agent + " · " + area.name)
                .accessibilityValue(summary)
                .accessibilityIdentifier("agent-tile-" + area.id.uuidString)
            Menu {
                Button(L("Редактор промптов…"),action:prompts)
                Button(L("Настройки агента…"),action:settings)
                Button(L("Экспортировать…"),action:export)
                Divider()
                Button(L("Сдвинуть влево")){ left?() }.disabled(left == nil)
                Button(L("Сдвинуть вправо")){ right?() }.disabled(right == nil)
                Divider()
                Button(L("Удалить агента…"),role:.destructive,action:remove)
            } label: { Image(systemName:"ellipsis.circle").font(.title3) }.menuStyle(.borderlessButton).fixedSize().padding(9).help(L("Управление агентом"))

        }.foregroundStyle(Color.ink)
    }
}
struct TaskStarButton: View {
    let card: Card
    let toggle: () -> Void
    private var starred: Bool { card.starredAt != nil }
    private var actionLabel: String { starred ? L("Снять звёздочку") : L("Отметить звёздочкой") }

    var body: some View {
        Button(action:toggle) {
            Image(systemName:starred ? "star.fill" : "star")
                .font(.system(size:14,weight:.semibold))
                .foregroundStyle(starred ? Color.questionEdge : Color.mutedOnTint)
                .frame(width:24,height:24).contentShape(Rectangle())
        }.buttonStyle(.plain)
            .help(actionLabel)
            .accessibilityLabel(actionLabel + " · " + card.title)
    }
}


struct WorkTile: View {
    var card:Card, area:Area?, stage:Stage, running:String?, started:RunTimer?
    /// Текущий запуск: по нему счётчик токенов показывает сеанс, а не прошлый замер.
    var run:UUID?
    var selected:Bool
    let open: () -> Void
    let toggleStar: () -> Void
    private var unread: Bool { stage == .review && card.unreadResultID != nil }
    var body: some View {
        Button(action:open) {
            VStack(alignment:.leading,spacing:9) {
                HStack {
                    if !card.reference.isEmpty {
                        Text(card.reference).font(.system(size:11,weight:.semibold,design:.monospaced)).foregroundStyle(Color.pine)
                    }
                    if card.isSupportTicket, let status = card.ticketInfo?.displayedStatus {
                        Text(status).font(.system(size:12,weight:.medium)).foregroundStyle(Color.mutedOnTint).lineLimit(1)
                    }
                    Spacer()
                    Image(systemName:selected ? "bubble.left.fill" : "arrow.up.right").font(.system(size:10)).foregroundStyle(Color.mutedOnTint)
                }.padding(.trailing,28).frame(minHeight:24)
                if stage == .active {
                    Label(L("Работает сейчас"),systemImage:stage.icon)
                        .font(.caption2.weight(.semibold)).foregroundStyle(stage.tint)
                        .lineLimit(1).minimumScaleFactor(0.8)
                }
                if unread {
                    // Залитая метка вместо подписи цветом: на плитке с заливкой агента тонкая надпись терялась.
                    HStack(spacing:5) {
                        Circle().fill(Color.paper).frame(width:6,height:6)
                        Text(L("Не просмотрено")).font(.caption2.weight(.bold))
                    }.foregroundStyle(Color.paper).lineLimit(1).minimumScaleFactor(0.8)
                        .padding(.horizontal,8).padding(.vertical,4).background(Color.unreadResult,in:Capsule())
                }
                Text(card.title).font(.system(size:14,weight:.semibold)).lineLimit(4).multilineTextAlignment(.leading).fixedSize(horizontal:false,vertical:true)
                if card.isSupportTicket { TicketFacts(card:card,content:TicketContent(card),compact:true) }
                HStack(spacing:5) {
                    if let area { Portrait(key:area.photo,size:22) }
                    Text(area?.agent ?? card.engine.rawValue).lineLimit(1)
                }.font(.system(size:10,weight:.medium)).padding(.horizontal,7).padding(.vertical,4)
                    // На залитой карточке прежняя подложка подписи сливалась с фоном.
                    .background((area?.fill ?? Color.sage).blend(0.85,with:Color.panel),in:Capsule())
                if let status = running ?? (stage == .awaitingAnswer ? stage.rawValue : nil) {
                    Label(status,systemImage:stage.icon).font(.caption).foregroundStyle(stage.tint)
                        .lineLimit(stage == .queued ? 4 : 2).multilineTextAlignment(.leading).help(status)
                }
                if let started {
                    RunClock(timer:started,worked:card.workedTime,compact:true)
                        .font(.caption).foregroundStyle(stage.tint)
                } else {
                    // Завершённый замер остаётся на плитке: раньше время исчезало вместе со счётчиком запуска.
                    let spent = card.displayedTime(run:run)
                    if spent.total > 0 {
                        RunTime(session:spent.session,total:spent.total,compact:true)
                            .font(.caption).foregroundStyle(Color.mutedOnTint)
                    }
                }
                // Токены идут сразу за временем выполнения: сеанс и сумма по задаче.
                let usage = card.displayedTokenBreakdown(run:run)
                if !usage.total.total.isEmpty {
                    RunTokens(session:usage.session,total:usage.total,compact:true)
                        .font(.caption).foregroundStyle(started == nil ? Color.mutedOnTint : stage.tint)
                }
            }.padding(12).frame(maxWidth:.infinity,alignment:.leading)
                // Тот же градиент, что на плитке агента: по заливке сразу видно, чья это задача. Без агента остаётся прежний фон панели.
                // Плотность ниже, чем на плитке: по карточке идут мелкие подписи цветом `muted`, и под полной заливкой они теряются.
                .background {
                    let fill = area?.gradient(selected ? 0.70 : 0.45) ?? Color.agentGradient(.sage,strength:selected ? 0.6 : 0)
                    // У непросмотренного результата полоса слева и свечение по контуру: задача видна в столбце целиком, а не по надписи.
                    fill.overlay(alignment:.leading) { Rectangle().fill(unread ? Color.unreadResult : (area?.tint ?? Color.clear)).frame(width:unread ? 7 : 5) }
                        .clipShape(RoundedRectangle(cornerRadius:10))
                        .shadow(color:unread ? Color.unreadResult.opacity(0.5) : .clear,radius:unread ? 7 : 0)
                }
                .overlay {
                    if stage == .active {
                        RunningTaskBorder()
                    } else {
                        let awaiting = stage == .awaitingAnswer
                        let border: Color = if unread { .unreadResult }
                            else if awaiting { stage.tint }
                            else if selected { .pine }
                            else { area?.tint.opacity(0.55) ?? .hairline }
                        RoundedRectangle(cornerRadius:10)
                            .stroke(border,lineWidth:unread ? 3 : (selected || awaiting ? 2 : 1))
                            .allowsHitTesting(false)
                    }
                }
        }.buttonStyle(.plain).foregroundStyle(Color.ink)
            .accessibilityLabel(card.title).accessibilityIdentifier("task-" + card.id.uuidString)
            .accessibilityValue(unread ? L("%@, результат не просмотрен",stage.title) : (running ?? stage.title))
            .accessibilityAddTraits(selected ? .isSelected : [])
            .overlay(alignment:.topTrailing) {
                TaskStarButton(card:card,toggle:toggleStar)
                    .accessibilityIdentifier("task-tile-star-" + card.id.uuidString)
                    .padding([.top,.trailing],12)
            }
    }
}

@MainActor
func openClaudeLogin() {
    if let script = Bundle.main.url(forResource:"ClaudeLogin",withExtension:"command") { NSWorkspace.shared.open(script) }
}


struct DeskBackdrop: View {
    var body: some View {
        Canvas { context,size in
            var grid = Path()
            for x in stride(from:0,through:size.width,by:36) {
                grid.move(to:CGPoint(x:x,y:0)); grid.addLine(to:CGPoint(x:x,y:size.height))
            }
            for y in stride(from:0,through:size.height,by:36) {
                grid.move(to:CGPoint(x:0,y:y)); grid.addLine(to:CGPoint(x:size.width,y:y))
            }
            context.stroke(grid,with:.color(.cyan.opacity(0.048)),lineWidth:0.65)
        }.background(LinearGradient(colors:[Color.sidebar,Color.paper,Color.paper],startPoint:.topLeading,endPoint:.bottomTrailing)).allowsHitTesting(false).accessibilityHidden(true)
    }
}
