import AppKit
import CoreImage
import SwiftUI

/// Подключение телефона: включение моста, адрес с кодом доступа и порядок установки.
struct MobileAccessPanel: View {
    @ObservedObject var bridge: MobileBridge
    @ObservedObject private var remote = RemoteMobile.shared
    @Environment(\.dismiss) private var dismiss
    @ViewState private var port: String = ""
    @ViewState private var copied = false
    @ViewState private var tab = 0

    private var link: String? { bridge.running ? bridge.pairingLink : nil }

    var body: some View {
        VStack(alignment:.leading,spacing:16) {
            Text(L("Доступ с телефона")).font(.title2.bold())
            Picker(L("Способ подключения"),selection:$tab) {
                Text(L("Через интернет")).tag(0)
                Text(L("По Wi-Fi")).tag(1)
            }.pickerStyle(.segmented).labelsHidden()
            if tab == 0 { RemoteMobilePanel(remote:remote) }
            else { localPanel }
            HStack { Spacer(); Button(L("Готово")) { dismiss() }.buttonStyle(SolidButton()).keyboardShortcut(.defaultAction) }
        }.padding(24).frame(width:560,alignment:.leading)
            .foregroundStyle(Color.ink).background(Color.paper)
            .onAppear { port = String(bridge.port) }
    }

    private var localPanel: some View {
        VStack(alignment:.leading,spacing:16) {
            Toggle(L("Открыть доску для телефона"),isOn:Binding(get:{ bridge.running },set:{ on in
                if on { bridge.start() } else { bridge.stop() }
            })).toggleStyle(.switch).accessibilityIdentifier("mobile-bridge-toggle")
            if let issue = bridge.issue {
                Text(issue).font(.callout).foregroundStyle(.orange)
            }
            if let link {
                HStack(alignment:.top,spacing:16) {
                    if let code = Self.qrCode(link) {
                        Image(nsImage:code).resizable().interpolation(.none)
                            .frame(width:160,height:160).padding(8)
                            .background(Color.white,in:RoundedRectangle(cornerRadius:8))
                            .accessibilityLabel(L("QR-код со ссылкой для телефона"))
                    }
                    VStack(alignment:.leading,spacing:9) {
                        Text(L("Ссылка для телефона")).font(.headline)
                        Text(link).font(.system(size:12,design:.monospaced)).textSelection(.enabled)
                            .lineLimit(3).fixedSize(horizontal:false,vertical:true)
                        HStack(spacing:8) {
                            Button(copied ? L("Скопировано") : L("Скопировать")) {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(link,forType:.string)
                                copied = true
                            }.buttonStyle(SoftButton())
                            Button(L("Проверить на Mac")) { NSWorkspace.shared.open(URL(string:link)!) }.buttonStyle(SoftButton())
                        }
                        Button(L("Сменить код доступа")) { bridge.renewToken(); copied = false }
                            .buttonStyle(.plain).font(.callout).foregroundStyle(Color.pine)
                            .help(L("Прежние телефоны потребуют новой ссылки."))
                    }
                }
            } else if MobileNetwork.localAddress() == nil {
                Text(L("Mac не подключён к сети Wi-Fi или Ethernet. Телефону нужен адрес в той же сети."))
                    .font(.callout).foregroundStyle(Color.muted)
            }
            HStack(spacing:8) {
                Text(L("Порт")).font(.callout)
                TextField("8765",text:$port).frame(width:74)
                    .onSubmit { if let value = UInt16(port.trim) { bridge.setPort(value) } }
                Button(L("Применить")) { if let value = UInt16(port.trim) { bridge.setPort(value) } }
                    .buttonStyle(SoftButton()).disabled(UInt16(port.trim) == nil || UInt16(port.trim) == bridge.port)
                Spacer(minLength:0)
            }
            Divider().overlay(Color.rule)
            VStack(alignment:.leading,spacing:7) {
                Text(L("Как установить на Android")).font(.headline)
                ForEach(Array(Self.steps.enumerated()),id:\.offset) { index,step in
                    Text("\(index+1). " + step).font(.callout).fixedSize(horizontal:false,vertical:true)
                }
                Text(L("Ссылка работает только в домашней сети и только с этим кодом. Внутри сети обмен идёт без шифрования, поэтому не открывай порт в интернет."))
                    .font(.caption).foregroundStyle(Color.muted).fixedSize(horizontal:false,vertical:true)
            }
        }
    }

    /// Вычисляемое свойство, а не константа: шаги зависят от выбранного языка.
    private static var steps: [String] { [
        L("Подключи Mac и телефон к одной сети Wi-Fi."),
        L("Наведи камеру телефона на QR-код и открой ссылку в Chrome."),
        L("В Chrome нажми «⋮» и выбери «Добавить на главный экран» — появится значок «AI - Command Center»."),
        L("Открывай задачи со значка: код доступа сохранён в браузере, сканировать повторно не нужно.")
    ] }

    static func qrCode(_ text: String, side: CGFloat = 336) -> NSImage? {
        guard let filter = CIFilter(name:"CIQRCodeGenerator",
                                    parameters:["inputMessage":Data(text.utf8),"inputCorrectionLevel":"M"]),
              let output = filter.outputImage, output.extent.width > 0 else { return nil }
        let scaled = output.transformed(by:CGAffineTransform(scaleX:side/output.extent.width,y:side/output.extent.height))
        let rep = NSCIImageRep(ciImage:scaled)
        let image = NSImage(size:NSSize(width:side,height:side))
        image.addRepresentation(rep)
        return image
    }
}

private struct RemoteMobilePanel: View {
    @ObservedObject var remote: RemoteMobile
    @ViewState private var address = ""
    @ViewState private var code = ""
    @ViewState private var revoke: RelayDevice?

    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            if !remote.registered {
                HStack {
                    TextField("https://relay.example.com",text:$address)
                    Button(L("Сохранить")) { remote.configure(address) }
                        .disabled(RemoteMobile.endpoint(address) == nil || remote.busy)
                }
                if remote.base == nil { Text(L("Сервер-посредник не настроен.")) }
                Text(L("Вставь одноразовый код регистрации Mac из консоли сервера."))
                    .font(.callout).foregroundStyle(Color.muted)
                HStack {
                    SecureField(L("Одноразовый код"),text:$code)
                        .accessibilityIdentifier("remote-registration-code")
                    Button(L("Зарегистрировать Mac")) {
                        Task { await remote.register(code); if remote.registered { code = "" } }
                    }.buttonStyle(SolidButton()).disabled(remote.base == nil || code.trim.isEmpty || remote.busy)
                }
            } else {
                HStack {
                    Toggle(L("Доступ через интернет"),isOn:Binding(get:{ remote.enabled },set:remote.setEnabled))
                        .toggleStyle(.switch)
                    Spacer()
                    Text(remote.online ? L("Mac на связи") : (remote.enabled ? L("Подключение к серверу…") : L("Отключено")))
                        .font(.caption).foregroundStyle(Color.muted)
                }
                if remote.enabled { invitation }
                if !remote.devices.isEmpty { devices }
            }
            if let issue = remote.issue { Text(issue).font(.callout).foregroundStyle(.orange) }
        }
        .task {
            address = remote.base?.absoluteString ?? ""
            while !Task.isCancelled {
                await remote.refresh()
                try? await Task.sleep(for:.seconds(3))
            }
        }
        .confirmationDialog(L("Закрыть доступ этому телефону?"),isPresented:Binding(
            get:{ revoke != nil },set:{ if !$0 { revoke = nil } }
        ),presenting:revoke) { device in
            Button(L("Закрыть доступ"),role:.destructive) { Task { await remote.revoke(device) } }
        } message: { device in Text(device.displayName) }
    }

    private var invitation: some View {
        VStack(alignment:.leading,spacing:14) {
            Button(L("Подключить Android")) { Task { await remote.issueInvitation() } }
                .buttonStyle(SolidButton()).disabled(remote.busy)
            TimelineView(.periodic(from:.now,by:1)) { _ in
                if let link = remote.pairingLink {
                    HStack(alignment:.top,spacing:16) {
                        if let code = MobileAccessPanel.qrCode(link) {
                            Image(nsImage:code).resizable().interpolation(.none).frame(width:184,height:184)
                                .padding(10).background(Color.white,in:RoundedRectangle(cornerRadius:8))
                                .accessibilityLabel(L("QR-код подключения Android"))
                        }
                        VStack(alignment:.leading,spacing:8) {
                            Text(L("Открой QR-сканер в приложении Android. Сверь отпечаток на телефоне и Mac, затем подтверди телефон."))
                                .font(.callout).foregroundStyle(Color.muted).fixedSize(horizontal:false,vertical:true)
                            Button(L("Скопировать ссылку")) {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(link,forType:.string)
                            }.buttonStyle(SoftButton())
                        }
                    }
                }
            }
        }
    }

    private var devices: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:10) {
                ForEach(remote.devices) { device in
                    HStack {
                        VStack(alignment:.leading,spacing:4) {
                            Text(device.displayName).font(.callout.bold())
                            if let fingerprint = device.fingerprint {
                                Text(fingerprint).font(.system(.caption,design:.monospaced)).textSelection(.enabled)
                            }
                            Text(device.approved ? (remote.trusted(device) ? L("Подключён") : L("Требуется повторное подключение")) : L("Ждёт подтверждения"))
                                .font(.caption).foregroundStyle(Color.muted)
                        }
                        Spacer()
                        if !device.approved && device.publicKey != nil {
                            Button(L("Отпечаток совпадает")) { Task { await remote.approve(device) } }
                                .buttonStyle(SoftButton()).disabled(remote.busy)
                        }
                        Button(device.approved ? L("Отозвать") : L("Отклонить")) { revoke = device }
                            .buttonStyle(SoftButton()).disabled(remote.busy)
                    }
                }
            }
        }.frame(maxHeight:165)
    }
}
