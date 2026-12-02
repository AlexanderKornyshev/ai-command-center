import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

final class UserProfile: ObservableObject {
    @Published private(set) var photo: NSImage?
    private let photoFile: URL

    init(directory: URL) {
        photoFile = directory.appendingPathComponent("user-avatar.png")
        photo = NSImage(contentsOf:photoFile)
        // The dictation dictionary and the ready messages live next to the photo: one list for every project on this Mac.
        DictationDictionary.shared.open(directory:directory)
        QuickReplies.shared.open(directory:directory)
    }

    func importPhoto(from url: URL) throws {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let options: [CFString:Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways:true,
            kCGImageSourceCreateThumbnailWithTransform:true,
            kCGImageSourceThumbnailMaxPixelSize:512
        ]
        guard let source = CGImageSourceCreateWithURL(url as CFURL,nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source,0,options as CFDictionary),
              let png = NSBitmapImageRep(cgImage:image).representation(using:.png,properties:[:]),
              let portrait = NSImage(data:png) else {
            throw BuroError(L("Этот файл не удалось открыть как фотографию."))
        }
        try png.writeAtomically(to:photoFile)
        photo = portrait
    }

    func removePhoto() throws {
        if FileManager.default.fileExists(atPath:photoFile.path) { try FileManager.default.removeItem(at:photoFile) }
        photo = nil
    }
}

struct ProfileSettings: View {
    @ObservedObject var profile: UserProfile
    /// Рабочее пространство нужно разделу «Фон проекта»; без него раздел не показывается.
    var store: Workspace?
    @ObservedObject private var theme = ThemeManager.shared
    @ObservedObject private var language = LanguageManager.shared
    @ViewState private var choosing = false
    @ViewState private var issue = ""

    var body: some View {
        VStack(alignment:.leading,spacing:18) {
            Text(L("Мой профиль")).font(.title2.bold())
            VStack(alignment:.leading,spacing:9) {
                Text(L("Язык интерфейса")).font(.headline)
                Picker("",selection:$language.language) {
                    ForEach(AppLanguage.allCases) { option in Text(option.title).tag(option) }
                }.labelsHidden().frame(width:260)
                Text(L("Непереведённые строки остаются на русском.")).font(.caption).foregroundStyle(Color.muted)
            }
            VStack(alignment:.leading,spacing:9) {
                Text(L("Оформление")).font(.headline)
                Picker("",selection:$theme.theme) {
                    ForEach(AppTheme.allCases) { option in Text(option.label).tag(option) }
                }.pickerStyle(.segmented).labelsHidden().frame(width:260)
            }
            HStack(alignment:.center,spacing:20) {
                Group {
                    if let photo = profile.photo { Image(nsImage:photo).resizable().scaledToFill() }
                    else { Image(systemName:"person.fill").font(.system(size:31)).foregroundStyle(Color.pine) }
                }.frame(width:70,height:70).background(Color.panel).clipShape(Circle())
                    .overlay(Circle().stroke(Color.hairline))
                VStack(alignment:.leading,spacing:9) {
                    Text(L("Фото в чате")).font(.headline)
                    HStack {
                        Button(profile.photo == nil ? L("Выбрать фото…") : L("Заменить фото…")) { choosing = true }
                            .buttonStyle(SolidButton())
                        if profile.photo != nil {
                            Button(L("Сбросить")) {
                                do { try profile.removePhoto(); issue = "" }
                                catch { issue = error.localizedDescription }
                            }.buttonStyle(SoftButton())
                        }
                    }
                }
            }
            if let store { ProjectBackgroundSettings(store:store) }
            DictationWords()
            QuickMessages()
            if !issue.isEmpty { Text(issue).foregroundStyle(.orange) }
        }.padding(24).frame(width:400,alignment:.leading)
            .foregroundStyle(Color.ink).background(Color.sidebar)
            .fileImporter(isPresented:$choosing,allowedContentTypes:[.image]) { result in
                do { try profile.importPhoto(from:result.get()); issue = "" }
                catch { issue = error.localizedDescription }
            }
    }
}

struct DictationWords: View {
    @ObservedObject private var dictionary = DictationDictionary.shared
    @ViewState private var editing: UUID?
    @ViewState private var adding = false
    @ViewState private var spelling = ""
    @ViewState private var variants = ""
    @ViewState private var issue = ""

    private var open: Bool { adding || editing != nil }

    var body: some View {
        VStack(alignment:.leading,spacing:9) {
            Text(L("Словарь диктовки")).font(.headline)
            Text(L("Правильное написание подставляется вместо распознанных вариантов. Варианты перечисляй через запятую. Новое правило работает со следующего включения микрофона."))
                .font(.caption).foregroundStyle(Color.muted).fixedSize(horizontal:false,vertical:true)
            if dictionary.terms.isEmpty && !open {
                Text(L("Пока пусто.")).font(.caption).foregroundStyle(Color.muted)
            }
            if !dictionary.terms.isEmpty {
                ScrollView {
                    VStack(alignment:.leading,spacing:7) {
                        ForEach(dictionary.terms) { term in row(term) }
                    }.frame(maxWidth:.infinity,alignment:.leading).padding(.trailing,2)
                }.frame(maxHeight:dictionary.terms.count > 4 ? 170 : .infinity).fixedSize(horizontal:false,vertical:dictionary.terms.count <= 4)
            }
            if open { form } else { add }
            if !issue.isEmpty { Text(issue).font(.caption).foregroundStyle(.orange).fixedSize(horizontal:false,vertical:true) }
        }
    }

    private func row(_ term: DictationTerm) -> some View {
        HStack(alignment:.top,spacing:8) {
            VStack(alignment:.leading,spacing:1) {
                Text(term.spelling)
                if !term.variants.isEmpty {
                    Text(term.variants.joined(separator:", ")).font(.caption).foregroundStyle(Color.muted)
                }
            }.frame(maxWidth:.infinity,alignment:.leading)
            Button(L("Изменить")) { begin(term) }.buttonStyle(SoftButton())
            Button(L("Удалить")) { remove(term) }.buttonStyle(SoftButton()).accessibilityLabel(L("Удалить ") + term.spelling)
        }.opacity(editing == nil || editing == term.id ? 1 : 0.45)
    }

    private var add: some View {
        Button(L("Добавить запись")) {
            spelling = ""; variants = ""; issue = ""; editing = nil; adding = true
        }.buttonStyle(SoftButton()).disabled(dictionary.terms.count >= DictationDictionary.limit)
    }

    private var form: some View {
        VStack(alignment:.leading,spacing:7) {
            TextField(L("Правильное написание"),text:$spelling)
            TextField(L("Варианты распознавания через запятую"),text:$variants)
            HStack {
                Button(L("Сохранить")) { save() }.buttonStyle(SolidButton())
                Button(L("Отмена")) { close() }.buttonStyle(SoftButton())
            }
        }
    }

    private func begin(_ term: DictationTerm) {
        adding = false
        editing = term.id
        spelling = term.spelling
        variants = term.variants.joined(separator:", ")
        issue = ""
    }

    private func close() { adding = false; editing = nil; spelling = ""; variants = ""; issue = "" }

    private func save() {
        do {
            try dictionary.save(spelling:spelling,variants:variants.split(separator:",").map(String.init),replacing:editing)
            close()
        } catch { issue = error.localizedDescription }
    }

    private func remove(_ term: DictationTerm) {
        do { try dictionary.remove(term.id); if editing == term.id { close() } else { issue = "" } }
        catch { issue = error.localizedDescription }
    }
}

struct QuickMessages: View {
    @ObservedObject private var replies = QuickReplies.shared
    @ViewState private var editing: UUID?
    @ViewState private var adding = false
    @ViewState private var text = ""
    @ViewState private var label = ""
    @ViewState private var issue = ""

    private var open: Bool { adding || editing != nil }

    var body: some View {
        VStack(alignment:.leading,spacing:9) {
            Text(L("Готовые сообщения")).font(.headline)
            Text(L("Кнопки под полем сообщения в карточке. Нажатие вставляет текст туда, где стоит курсор. Подпись можно оставить пустой — на кнопке будет начало фразы."))
                .font(.caption).foregroundStyle(Color.muted).fixedSize(horizontal:false,vertical:true)
            if replies.items.isEmpty && !open {
                Text(L("Пока пусто.")).font(.caption).foregroundStyle(Color.muted)
            }
            if !replies.items.isEmpty {
                ScrollView {
                    VStack(alignment:.leading,spacing:7) {
                        ForEach(replies.items) { reply in row(reply) }
                    }.frame(maxWidth:.infinity,alignment:.leading).padding(.trailing,2)
                }.frame(maxHeight:replies.items.count > 4 ? 170 : .infinity).fixedSize(horizontal:false,vertical:replies.items.count <= 4)
            }
            if open { form } else { add }
            if !issue.isEmpty { Text(issue).font(.caption).foregroundStyle(.orange).fixedSize(horizontal:false,vertical:true) }
        }
    }

    private func row(_ reply: QuickReply) -> some View {
        HStack(alignment:.top,spacing:8) {
            VStack(alignment:.leading,spacing:1) {
                Text(reply.title)
                if reply.title != reply.text {
                    Text(reply.text).font(.caption).foregroundStyle(Color.muted).lineLimit(2)
                }
            }.frame(maxWidth:.infinity,alignment:.leading)
            Button(L("Изменить")) { begin(reply) }.buttonStyle(SoftButton())
            Button(L("Удалить")) { remove(reply) }.buttonStyle(SoftButton()).accessibilityLabel(L("Удалить ") + reply.title)
        }.opacity(editing == nil || editing == reply.id ? 1 : 0.45)
    }

    private var add: some View {
        Button(L("Добавить сообщение")) {
            text = ""; label = ""; issue = ""; editing = nil; adding = true
        }.buttonStyle(SoftButton()).disabled(replies.items.count >= QuickReplies.limit)
    }

    private var form: some View {
        VStack(alignment:.leading,spacing:7) {
            TextField(L("Текст сообщения"),text:$text)
            TextField(L("Подпись кнопки, если нужна короче"),text:$label)
            HStack {
                Button(L("Сохранить")) { save() }.buttonStyle(SolidButton())
                Button(L("Отмена")) { close() }.buttonStyle(SoftButton())
            }
        }
    }

    private func begin(_ reply: QuickReply) {
        adding = false
        editing = reply.id
        text = reply.text
        label = reply.label ?? ""
        issue = ""
    }

    private func close() { adding = false; editing = nil; text = ""; label = ""; issue = "" }

    private func save() {
        do {
            try replies.save(text:text,label:label,replacing:editing)
            close()
        } catch { issue = error.localizedDescription }
    }

    private func remove(_ reply: QuickReply) {
        do { try replies.remove(reply.id); if editing == reply.id { close() } else { issue = "" } }
        catch { issue = error.localizedDescription }
    }
}
