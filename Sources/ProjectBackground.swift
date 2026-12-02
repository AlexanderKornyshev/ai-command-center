import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// Фон доски отдельного проекта: готовый вариант каталога или личное изображение владельца.
struct ProjectBackdrop: Codable, Equatable {
    /// Идентификатор варианта из каталога.
    var preset: String?
    /// Имя файла копии личного изображения в папке «Backgrounds».
    var image: String?
    /// Насколько изображение приглушено под текстом доски.
    var veil: Double?

    static let defaultVeil = 0.38
    /// Вычисляемое свойство, а не константа: подписи зависят от выбранного языка.
    static var veils: [(title: String, value: Double)] { [(L("Ярко"),0.12), (L("Средне"),0.38), (L("Тихо"),0.62)] }

    var isEmpty: Bool { preset == nil && image == nil }
    var title: String {
        if image != nil { return L("Личное изображение") }
        if let preset, let found = BackdropPreset.catalogue[preset] { return found.theme.label + " · " + found.title }
        return L("Стандартный фон")
    }
}

/// Рисунок поверх заливки варианта. Десять узоров дают десять разных вариантов в каждой теме.
enum BackdropPattern: String {
    case plain, grid, columns, diagonal, hatch, dots, rings, arcs, waves, mesh

    fileprivate func draw(in context: inout GraphicsContext, size: CGSize, ink: Color, weight: Double) {
        guard self != .plain, size.width > 1, size.height > 1 else { return }
        // Шаг узора растёт вместе с доской, поэтому мелкая плитка каталога и фон во всё окно выглядят одинаково.
        let step = max(18,min(size.width,size.height)/13)
        var path = Path()
        switch self {
        case .plain: return
        case .grid, .columns:
            for x in stride(from:0,through:size.width,by:self == .grid ? step : step*1.6) {
                path.move(to:CGPoint(x:x,y:0)); path.addLine(to:CGPoint(x:x,y:size.height))
            }
            if self == .grid {
                for y in stride(from:0,through:size.height,by:step) {
                    path.move(to:CGPoint(x:0,y:y)); path.addLine(to:CGPoint(x:size.width,y:y))
                }
            }
        case .diagonal, .hatch:
            let span = size.width + size.height
            for offset in stride(from:-size.height,through:size.width,by:step) {
                path.move(to:CGPoint(x:offset,y:0)); path.addLine(to:CGPoint(x:offset+size.height,y:size.height))
            }
            if self == .hatch {
                for offset in stride(from:0,through:span,by:step) {
                    path.move(to:CGPoint(x:offset,y:0)); path.addLine(to:CGPoint(x:offset-size.height,y:size.height))
                }
            }
        case .dots:
            let radius = max(1,step/14)
            for x in stride(from:step/2,through:size.width,by:step) {
                for y in stride(from:step/2,through:size.height,by:step) {
                    path.addEllipse(in:CGRect(x:x-radius,y:y-radius,width:radius*2,height:radius*2))
                }
            }
            context.fill(path,with:.color(ink.opacity(weight*1.7)))
            return
        case .rings, .arcs:
            let centre = self == .rings ? CGPoint(x:size.width*0.78,y:size.height*0.2) : CGPoint(x:size.width*0.12,y:size.height*0.92)
            let limit = max(size.width,size.height)*1.3
            for radius in stride(from:step,through:limit,by:step*1.5) {
                path.addEllipse(in:CGRect(x:centre.x-radius,y:centre.y-radius,width:radius*2,height:radius*2))
            }
        case .waves:
            for y in stride(from:step/2,through:size.height+step,by:step*1.3) {
                path.move(to:CGPoint(x:0,y:y))
                var x: CGFloat = 0
                var up = true
                while x < size.width {
                    let next = min(x+step*1.6,size.width)
                    path.addQuadCurve(to:CGPoint(x:next,y:y),control:CGPoint(x:(x+next)/2,y:y + (up ? -step/2 : step/2)))
                    x = next
                    up.toggle()
                }
            }
        case .mesh:
            let arm = step/5
            for x in stride(from:step/2,through:size.width,by:step) {
                for y in stride(from:step/2,through:size.height,by:step) {
                    path.move(to:CGPoint(x:x-arm,y:y)); path.addLine(to:CGPoint(x:x+arm,y:y))
                    path.move(to:CGPoint(x:x,y:y-arm)); path.addLine(to:CGPoint(x:x,y:y+arm))
                }
            }
        }
        context.stroke(path,with:.color(ink.opacity(weight)),lineWidth:max(0.6,step/44))
    }
}

/// Готовый нейтральный вариант фона: заливка из двух тонов и узор.
struct BackdropPreset: Identifiable, Equatable {
    let id: String
    let title: String
    let theme: AppTheme
    let pattern: BackdropPattern
    let top: Int
    let bottom: Int

    private static func tone(_ hex: Int) -> Color {
        Color(.sRGB,red:Double(hex >> 16 & 255)/255,green:Double(hex >> 8 & 255)/255,blue:Double(hex & 255)/255)
    }
    var colors: [Color] { [Self.tone(top),Self.tone(bottom)] }
    /// На тёмной заливке узор рисуется светлым, на светлой и бежевой — тёмным.
    var ink: Color { theme == .dark ? .white : .black }
    var weight: Double { theme == .dark ? 0.065 : 0.055 }

    /// Вычисляемое свойство, а не константа: названия фонов зависят от выбранного языка.
    static var all: [BackdropPreset] { [
        BackdropPreset(id:"dark-slate",title:L("Сланец"),theme:.dark,pattern:.grid,top:0x0B1220,bottom:0x16202F),
        BackdropPreset(id:"dark-midnight",title:L("Полночь"),theme:.dark,pattern:.dots,top:0x060A17,bottom:0x121B35),
        BackdropPreset(id:"dark-graphite",title:L("Графит"),theme:.dark,pattern:.diagonal,top:0x0E0F12,bottom:0x1C1E24),
        BackdropPreset(id:"dark-pine",title:L("Хвоя"),theme:.dark,pattern:.hatch,top:0x06130F,bottom:0x0E2A22),
        BackdropPreset(id:"dark-indigo",title:L("Индиго"),theme:.dark,pattern:.rings,top:0x0A0E22,bottom:0x1A1A3C),
        BackdropPreset(id:"dark-basalt",title:L("Базальт"),theme:.dark,pattern:.plain,top:0x101214,bottom:0x23262B),
        BackdropPreset(id:"dark-coal",title:L("Уголь"),theme:.dark,pattern:.columns,top:0x08090B,bottom:0x15171A),
        BackdropPreset(id:"dark-sea",title:L("Море"),theme:.dark,pattern:.waves,top:0x04131A,bottom:0x0C2C38),
        BackdropPreset(id:"dark-smoke",title:L("Дым"),theme:.dark,pattern:.mesh,top:0x121418,bottom:0x272A31),
        BackdropPreset(id:"dark-plum",title:L("Слива"),theme:.dark,pattern:.arcs,top:0x140B1A,bottom:0x2A1733),
        BackdropPreset(id:"light-mist",title:L("Туман"),theme:.light,pattern:.grid,top:0xF4F6FA,bottom:0xDCE3EE),
        BackdropPreset(id:"light-ice",title:L("Лёд"),theme:.light,pattern:.dots,top:0xF2F8FC,bottom:0xD7E8F4),
        BackdropPreset(id:"light-paper",title:L("Бумага"),theme:.light,pattern:.plain,top:0xFBFAF7,bottom:0xECE9E2),
        BackdropPreset(id:"light-pearl",title:L("Жемчуг"),theme:.light,pattern:.diagonal,top:0xF7F6FB,bottom:0xE4E2F0),
        BackdropPreset(id:"light-mint",title:L("Мята"),theme:.light,pattern:.hatch,top:0xF1F8F4,bottom:0xDBEBE1),
        BackdropPreset(id:"light-sky",title:L("Небо"),theme:.light,pattern:.waves,top:0xEEF5FD,bottom:0xD5E6F8),
        BackdropPreset(id:"light-pebble",title:L("Галька"),theme:.light,pattern:.mesh,top:0xF5F5F3,bottom:0xE2E3E0),
        BackdropPreset(id:"light-powder",title:L("Пудра"),theme:.light,pattern:.rings,top:0xFBF4F6,bottom:0xEEE1E6),
        BackdropPreset(id:"light-silver",title:L("Серебро"),theme:.light,pattern:.columns,top:0xF6F7F8,bottom:0xE3E6E9),
        BackdropPreset(id:"light-linen",title:L("Полотно"),theme:.light,pattern:.arcs,top:0xFAF8F3,bottom:0xEBE6DB),
        BackdropPreset(id:"beige-sand",title:L("Песок"),theme:.beige,pattern:.grid,top:0xF6EEDF,bottom:0xE6D8C0),
        BackdropPreset(id:"beige-wheat",title:L("Пшеница"),theme:.beige,pattern:.dots,top:0xF7F0DC,bottom:0xE9DCBB),
        BackdropPreset(id:"beige-coffee",title:L("Кофе"),theme:.beige,pattern:.diagonal,top:0xEFE4D4,bottom:0xD9C6AE),
        BackdropPreset(id:"beige-caramel",title:L("Карамель"),theme:.beige,pattern:.hatch,top:0xF5E7D2,bottom:0xE3CBA8),
        BackdropPreset(id:"beige-clay",title:L("Глина"),theme:.beige,pattern:.rings,top:0xF1E6DA,bottom:0xDCC7B4),
        BackdropPreset(id:"beige-parchment",title:L("Пергамент"),theme:.beige,pattern:.plain,top:0xF9F3E6,bottom:0xEDE2CB),
        BackdropPreset(id:"beige-terracotta",title:L("Терракота"),theme:.beige,pattern:.waves,top:0xF3E3D7,bottom:0xDFC2AC),
        BackdropPreset(id:"beige-kraft",title:L("Крафт"),theme:.beige,pattern:.columns,top:0xEFE6D6,bottom:0xDBCBB0),
        BackdropPreset(id:"beige-straw",title:L("Солома"),theme:.beige,pattern:.mesh,top:0xF8F2DE,bottom:0xE8DCB6),
        BackdropPreset(id:"beige-cocoa",title:L("Какао"),theme:.beige,pattern:.arcs,top:0xECE0D2,bottom:0xD3BFA8)
    ] }
    static var catalogue: [String:BackdropPreset] { Dictionary(uniqueKeysWithValues:all.map { ($0.id,$0) }) }
    static func variants(for theme: AppTheme) -> [BackdropPreset] { all.filter { $0.theme == theme } }
}

/// Заливка и узор одного варианта каталога: годится и для плитки выбора, и для фона во всё окно.
struct BackdropPresetView: View {
    let preset: BackdropPreset
    var body: some View {
        Canvas { context,size in
            preset.pattern.draw(in:&context,size:size,ink:preset.ink,weight:preset.weight)
        }.background(LinearGradient(colors:preset.colors,startPoint:.topLeading,endPoint:.bottomTrailing))
    }
}

/// Копии личных изображений лежат рядом с рабочим пространством и читаются один раз за запуск.
enum ProjectBackgrounds {
    /// Больше 2600 точек по длинной стороне доске не нужно, а файл копии остаётся небольшим.
    static let maxSide = 2600
    private static var cache: [String:NSImage] = [:]

    static func directory(workspace: URL) -> URL {
        workspace.deletingLastPathComponent().appendingPathComponent("Backgrounds",isDirectory:true)
    }
    static func url(_ name: String, workspace: URL) -> URL {
        directory(workspace:workspace).appendingPathComponent(name)
    }
    static func image(_ name: String, workspace: URL) -> NSImage? {
        if let ready = cache[name] { return ready }
        guard let image = NSImage(contentsOf:url(name,workspace:workspace)) else { return nil }
        cache[name] = image
        return image
    }
    /// Уменьшает выбранный файл и сохраняет копию PNG под своим именем.
    static func save(_ source: URL, workspace: URL) throws -> String {
        let access = source.startAccessingSecurityScopedResource()
        defer { if access { source.stopAccessingSecurityScopedResource() } }
        let options: [CFString:Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways:true,
            kCGImageSourceCreateThumbnailWithTransform:true,
            kCGImageSourceThumbnailMaxPixelSize:maxSide
        ]
        guard let reader = CGImageSourceCreateWithURL(source as CFURL,nil),
              let image = CGImageSourceCreateThumbnailAtIndex(reader,0,options as CFDictionary),
              let png = NSBitmapImageRep(cgImage:image).representation(using:.png,properties:[:]),
              let ready = NSImage(data:png) else {
            throw BuroError(L("Этот файл не удалось открыть как изображение."))
        }
        let name = UUID().uuidString + ".png"
        let folder = directory(workspace:workspace)
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        try png.writeAtomically(to:folder.appendingPathComponent(name))
        cache[name] = ready
        return name
    }
    static func discard(_ name: String, workspace: URL) {
        cache[name] = nil
        try? FileManager.default.removeItem(at:url(name,workspace:workspace))
    }
}

/// Подложка доски: личное изображение, вариант каталога или прежний стандартный фон.
struct ProjectBackdropView: View {
    let backdrop: ProjectBackdrop?
    let workspace: URL
    var body: some View {
        Group {
            if let name = backdrop?.image, let image = ProjectBackgrounds.image(name,workspace:workspace) {
                Rectangle().fill(Color.paper)
                    .overlay { Image(nsImage:image).resizable().scaledToFill() }
                    .overlay(Color.paper.opacity(backdrop?.veil ?? ProjectBackdrop.defaultVeil))
                    .clipped()
            } else if let id = backdrop?.preset, let preset = BackdropPreset.catalogue[id] {
                BackdropPresetView(preset:preset)
            } else {
                DeskBackdrop()
            }
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}

extension Workspace {
    @discardableResult func setBackdrop(_ value: ProjectBackdrop?, for project: UUID) -> Bool {
        guard let index = board.projects.firstIndex(where:{ $0.id == project }) else { return false }
        let previous = board.projects[index].backdrop?.image
        let next = (value?.isEmpty ?? true) ? nil : value
        guard change({ $0.projects[index].backdrop = next }) else { return false }
        if let previous, previous != next?.image { ProjectBackgrounds.discard(previous,workspace:file) }
        return true
    }
    /// Копирует выбранный файл в хранилище и ставит его фоном проекта.
    @discardableResult func setBackdropImage(from source: URL, for project: UUID) throws -> Bool {
        guard let current = board.projects.first(where:{ $0.id == project }) else { return false }
        let name = try ProjectBackgrounds.save(source,workspace:file)
        guard setBackdrop(ProjectBackdrop(image:name,veil:current.backdrop?.veil),for:project) else {
            ProjectBackgrounds.discard(name,workspace:file)
            throw BuroError(error ?? L("Не удалось сохранить фон проекта."))
        }
        return true
    }
}

/// Выбор фона: проект, готовые варианты по темам, личное изображение и сброс.
struct ProjectBackgroundPicker: View {
    @ObservedObject var store: Workspace
    @ObservedObject private var theme = ThemeManager.shared
    @AppStorage("lastProject") private var lastProject = ""
    @ViewState private var chosen: UUID?
    @ViewState private var gallery: AppTheme?
    @ViewState private var choosing = false
    @ViewState private var issue = ""

    private var project: Project? {
        let wanted = chosen ?? UUID(uuidString:lastProject)
        return store.board.projects.first { $0.id == wanted } ?? store.board.projects.first
    }
    private var shown: AppTheme { gallery ?? theme.theme }

    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            Text(L("Своя подложка доски помогает сразу увидеть, в каком проекте идёт работа. Готовые варианты собраны под каждую тему оформления, а личное изображение можно выбрать любым файлом."))
                .font(.caption).foregroundStyle(Color.muted).fixedSize(horizontal:false,vertical:true)
            if let project {
                if store.board.projects.count > 1 {
                    Picker(L("Проект"),selection:Binding(get:{ project.id },set:{ chosen = $0 })) {
                        ForEach(store.board.projects) { Text($0.name).tag($0.id) }
                    }.pickerStyle(.menu).fixedSize()
                }
                current(project)
                Picker("",selection:Binding(get:{ shown },set:{ gallery = $0 })) {
                    ForEach(AppTheme.allCases) { option in Text(option.label).tag(option) }
                }.pickerStyle(.segmented).labelsHidden().frame(width:280)
                variants(project)
                HStack {
                    Button(project.backdrop?.image == nil ? L("Выбрать изображение…") : L("Заменить изображение…")) { choosing = true }
                        .buttonStyle(SoftButton())
                    if project.backdrop != nil {
                        Button(L("Сбросить фон")) { store.setBackdrop(nil,for:project.id); issue = "" }.buttonStyle(SoftButton())
                    }
                }
                if project.backdrop?.image != nil {
                    Picker(L("Насыщенность"),selection:Binding(get:{ project.backdrop?.veil ?? ProjectBackdrop.defaultVeil },set:{ veil in
                        var value = project.backdrop ?? ProjectBackdrop()
                        value.veil = veil
                        store.setBackdrop(value,for:project.id)
                    })) {
                        ForEach(ProjectBackdrop.veils,id:\.title) { option in Text(option.title).tag(option.value) }
                    }.pickerStyle(.segmented).frame(width:280)
                }
            } else {
                Text(L("Сначала добавь проект.")).font(.caption).foregroundStyle(Color.muted)
            }
            if !issue.isEmpty { Text(issue).font(.caption).foregroundStyle(.orange).fixedSize(horizontal:false,vertical:true) }
        }.fileImporter(isPresented:$choosing,allowedContentTypes:[.image]) { result in
            guard let id = project?.id else { return }
            do { try store.setBackdropImage(from:result.get(),for:id); issue = "" }
            catch { issue = error.localizedDescription }
        }
    }

    private func current(_ project: Project) -> some View {
        HStack(spacing:11) {
            ProjectBackdropView(backdrop:project.backdrop,workspace:store.file)
                .frame(width:132,height:66).clipShape(RoundedRectangle(cornerRadius:8))
                .overlay(RoundedRectangle(cornerRadius:8).stroke(Color.hairline))
            VStack(alignment:.leading,spacing:3) {
                Text(project.name).font(.callout.weight(.semibold)).lineLimit(1)
                Text(project.backdrop?.title ?? ProjectBackdrop().title).font(.caption).foregroundStyle(Color.muted).lineLimit(2)
            }
            Spacer(minLength:0)
        }
    }

    private func variants(_ project: Project) -> some View {
        ScrollView {
            LazyVGrid(columns:[GridItem(.adaptive(minimum:150),spacing:10)],spacing:10) {
                ForEach(BackdropPreset.variants(for:shown)) { preset in
                    let picked = project.backdrop?.image == nil && project.backdrop?.preset == preset.id
                    Button { store.setBackdrop(ProjectBackdrop(preset:preset.id),for:project.id); issue = "" } label: {
                        HStack(spacing:8) {
                            BackdropPresetView(preset:preset).frame(width:54,height:34)
                                .clipShape(RoundedRectangle(cornerRadius:6))
                                .overlay(RoundedRectangle(cornerRadius:6).stroke(Color.hairline))
                            Text(preset.title).font(.caption).lineLimit(1)
                            Spacer(minLength:0)
                            if picked { Image(systemName:"checkmark.circle.fill").font(.caption).foregroundStyle(Color.pine) }
                        }.padding(5).contentShape(Rectangle())
                            .background(picked ? Color.pine.opacity(0.12) : .clear,in:RoundedRectangle(cornerRadius:8))
                            .overlay(RoundedRectangle(cornerRadius:8).stroke(picked ? Color.pine : Color.clear,lineWidth:1.5))
                    }.buttonStyle(.plain)
                        .accessibilityLabel(preset.title + " · " + preset.theme.label)
                        .accessibilityAddTraits(picked ? .isSelected : [])
                        .accessibilityIdentifier("backdrop-" + preset.id)
                }
            }.padding(.trailing,2)
        }.frame(height:222)
    }
}

/// Отдельное окно выбора фона: открывается из настроек и из меню проекта.
struct ProjectBackgroundPanel: View {
    @ObservedObject var store: Workspace
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment:.leading,spacing:16) {
            Text(L("Фон проекта")).font(.title2.bold())
            ProjectBackgroundPicker(store:store)
            HStack { Spacer(); Button(L("Готово")){ dismiss() }.buttonStyle(SolidButton()).keyboardShortcut(.defaultAction) }
        }.padding(24).frame(width:560).foregroundStyle(Color.ink).background(Color.paper)
    }
}

/// Строка в «Настройках → Мой профиль»: текущий фон проекта и переход к каталогу.
struct ProjectBackgroundSettings: View {
    @ObservedObject var store: Workspace
    @AppStorage("lastProject") private var lastProject = ""
    @ViewState private var editing = false

    private var project: Project? {
        store.board.projects.first { $0.id == UUID(uuidString:lastProject) } ?? store.board.projects.first
    }

    var body: some View {
        VStack(alignment:.leading,spacing:9) {
            Text(L("Фон проекта")).font(.headline)
            Text(L("У каждого проекта своя подложка доски: готовый вариант под тему оформления или личное изображение."))
                .font(.caption).foregroundStyle(Color.muted).fixedSize(horizontal:false,vertical:true)
            HStack(spacing:11) {
                if let project {
                    ProjectBackdropView(backdrop:project.backdrop,workspace:store.file)
                        .frame(width:104,height:56).clipShape(RoundedRectangle(cornerRadius:8))
                        .overlay(RoundedRectangle(cornerRadius:8).stroke(Color.hairline))
                    VStack(alignment:.leading,spacing:3) {
                        Text(project.name).font(.callout.weight(.medium)).lineLimit(1)
                        Text(project.backdrop?.title ?? ProjectBackdrop().title).font(.caption).foregroundStyle(Color.muted).lineLimit(2)
                    }
                } else {
                    Text(L("Сначала добавь проект.")).font(.caption).foregroundStyle(Color.muted)
                }
                Spacer(minLength:0)
            }
            Button(L("Настроить фон…")) { editing = true }.buttonStyle(SoftButton()).disabled(store.board.projects.isEmpty)
        }.sheet(isPresented:$editing) { ProjectBackgroundPanel(store:store) }
    }
}
