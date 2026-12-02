import SwiftUI

struct ProjectConnectionSettings: View {
    @Environment(\.dismiss) private var dismiss
    let project: Project
    let save: (ProjectConnections) -> Bool
    @ViewState private var browser: String
    @ViewState private var ssh: String
    @ViewState private var ftp: String
    @ViewState private var ftpUser: String
    @ViewState private var ftpPassword = ""
    @ViewState private var tls: Bool
    @ViewState private var issue = ""

    init(project: Project, save: @escaping (ProjectConnections) -> Bool) {
        self.project = project
        self.save = save
        _browser = State(initialValue:project.connections?.browser?.absoluteString ?? "")
        _ssh = State(initialValue:project.connections?.ssh ?? "")
        _ftp = State(initialValue:project.connections?.ftp?.root.absoluteString ?? "")
        _ftpUser = State(initialValue:project.connections?.ftp?.user ?? "")
        _tls = State(initialValue:project.connections?.ftp?.requireTLS ?? true)
    }

    var body: some View {
        VStack(alignment:.leading,spacing:15) {
            Text(L("Доступы агентов")).font(.title2.bold())
            Text(project.name).foregroundStyle(Color.muted)
            GroupBox(L("Браузер")) {
                VStack(alignment:.leading,spacing:7) {
                    TextField("https://",text:$browser).accessibilityIdentifier("project-browser-url")
                    Button(L("Открыть браузер проекта…")) {
                        if let url = ProjectConnections.browserURL(browser.trim) {
                            ProjectBrowser.openWindow(project:project.id,name:project.name,url:url)
                        }
                    }.disabled(ProjectConnections.browserURL(browser.trim) == nil)
                    Text(L("Войдите на сайт в этом окне. Агенты используют сессию браузера этого проекта.")).foregroundStyle(Color.muted)
                }.frame(maxWidth:.infinity,alignment:.leading).padding(5)
            }
            GroupBox("SSH") {
                VStack(alignment:.leading,spacing:7) {
                    TextField(L("Имя хоста из ~/.ssh/config"),text:$ssh).accessibilityIdentifier("project-ssh-host")
                    Text(L("Используются ключи SSH этого Mac и проверенные ключи хостов.")).foregroundStyle(Color.muted)
                }.padding(5)
            }
            GroupBox("FTP / FTPS") {
                VStack(alignment:.leading,spacing:7) {
                    TextField("ftp://server/folder/",text:$ftp).accessibilityIdentifier("project-ftp-url")
                    TextField(L("Пользователь FTP"),text:$ftpUser)
                    SecureField(L("Пароль FTP (Связка ключей)"),text:$ftpPassword)
                    Toggle(L("Требовать TLS"),isOn:$tls)
                }.padding(5)
            }
            if !issue.isEmpty { Text(issue).foregroundStyle(Color.red).fixedSize(horizontal:false,vertical:true) }
            HStack {
                Spacer()
                Button(L("Отмена")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(L("Сохранить"),action:commit).buttonStyle(SolidButton()).keyboardShortcut(.defaultAction)
            }
        }.textFieldStyle(.roundedBorder).padding(24).frame(width:530).foregroundStyle(Color.ink).background(Color.paper)
    }

    private func commit() {
        let start = ProjectConnections.browserURL(browser.trim)
        let host = ssh.trim
        let transfer = FTPConnection(address:ftp.trim,user:ftpUser.trim,requireTLS:tls)
        guard browser.trim.isEmpty || start != nil else { issue = L("Укажите адрес браузера с http:// или https://."); return }
        guard host.isEmpty || ProjectConnections.validSSH(host) else { issue = L("Укажите имя хоста SSH из ~/.ssh/config."); return }
        guard ftp.trim.isEmpty || transfer != nil else { issue = L("Укажите сервер FTP или FTPS и имя пользователя."); return }
        do {
            if let transfer, !ftpPassword.isEmpty || transfer != project.connections?.ftp {
                try transfer.savePassword(ftpPassword,project:project.id)
            }
            if save(ProjectConnections(browser:start,ssh:host.isEmpty ? nil : host,ftp:transfer)) { dismiss() }
            else { issue = L("Не удалось сохранить доступы проекта.") }
        } catch { issue = error.localizedDescription }
    }
}
