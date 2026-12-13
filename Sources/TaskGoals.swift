import AppKit
import UniformTypeIdentifiers

extension Card {
    mutating func selectLocalGoal(document: Bool) {
        chatRoute = .native
        team = document ? .peerReview : .automatic
        documentGoal = document ? true : nil
        if document { reviewWorker = .codex }
        // Switching to a text goal never inherits permission to change project files.
        fileEdits = false
        for worker in Engine.allCases { setFileAccess(.readOnly,for:worker) }
    }
}

enum WordExport {
    static func document(_ text: String) throws -> Data {
        let value = NSAttributedString(string:text)
        return try value.data(from:NSRange(location:0,length:value.length),
                              documentAttributes:[.documentType:NSAttributedString.DocumentType.officeOpenXML])
    }

    static func writeNew(_ text: String, to url: URL) throws {
        guard url.pathExtension.lowercased() == "docx", !text.trim.isEmpty else {
            throw BuroError(L("Выберите новое имя файла .docx."))
        }
        try document(text).write(to:url,options:.withoutOverwriting)
    }

    @MainActor static func save(_ text: String, title: String) throws {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension:"docx") ?? .data]
        let name = String(title.prefix(80)).replacingOccurrences(of:"/",with:"-")
            .replacingOccurrences(of:":",with:"-")
        panel.nameFieldStringValue = name + " · " + L("Новая версия") + ".docx"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard !FileManager.default.fileExists(atPath:url.path) else {
            throw BuroError(L("Выберите новое имя файла .docx."))
        }
        try writeNew(text,to:url)
    }
}
