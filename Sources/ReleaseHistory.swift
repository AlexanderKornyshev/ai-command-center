import SwiftUI

struct AppVersion: Hashable {
    let version: String
    let build: String

    static let current = read(from: .main)

    static func read(from bundle: Bundle) -> Self? {
        guard let version = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
              let build = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String else { return nil }
        return Self(version: version, build: build)
    }

    var label: String { L("Версия %@ · сборка %@",version,build) }
}

struct AppRelease: Decodable, Identifiable {
    let version: String
    let build: String
    let publishedOn: Date?
    let changes: [String]

    var id: AppVersion { AppVersion(version: version, build: build) }

    static let history = load(from: .main)
    private static let dateFormat = Date.ISO8601FormatStyle().year().month().day().dateSeparator(.dash)

    static func load(from bundle: Bundle) -> [Self] {
        guard let url = bundle.url(forResource: "AppReleases", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            try dateFormat.parse(decoder.singleValueContainer().decode(String.self))
        }
        let releases = (try? decoder.decode([Self].self, from: data)) ?? []
        return releases.sorted { $0.build.compare($1.build, options: .numeric) == .orderedDescending }
    }
}

struct ReleaseHistoryCommands: Commands {
    static let windowID = "release-history"

    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(after: .help) {
            Button(L("История релизов…")) { openWindow(id: Self.windowID) }
        }
    }
}

struct ReleaseHistoryView: View {
    var current = AppVersion.current
    var releases = AppRelease.history

    private var releaseDateFormat: Date.FormatStyle { Date.FormatStyle(date: .long, time: .omitted, locale: LanguageManager.shared.language.locale, timeZone: .gmt) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text(L("Открытая сборка")).font(.caption).foregroundStyle(Color.muted)
                Text(current?.label ?? L("Версия неизвестна")).font(.title2.weight(.semibold))
            }
            .textSelection(.enabled)
            .padding(24)

            Divider()
            if releases.isEmpty {
                ContentUnavailableView(L("История релизов недоступна"), systemImage: "clock.arrow.circlepath")
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        ForEach(releases) { release in
                            releaseRow(release)
                            if release.id != releases.last?.id { Divider() }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(24)
                    .textSelection(.enabled)
                }
            }
        }
        .frame(minWidth: 420, minHeight: 350)
        .foregroundStyle(Color.ink)
        .background(Color.paper)
    }

    private func releaseRow(_ release: AppRelease) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(release.id.label)
                .font(.headline)
                .foregroundStyle(release.id == current ? Color.pine : Color.ink)
                .accessibilityAddTraits(.isHeader)
            Text(release.publishedOn.map { $0.formatted(releaseDateFormat) } ?? L("Ожидает выпуска"))
                .font(.caption).foregroundStyle(Color.muted)
            ForEach(release.changes.indices, id: \.self) { index in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("•").foregroundStyle(Color.muted).accessibilityHidden(true)
                    Text(release.changes[index]).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}
