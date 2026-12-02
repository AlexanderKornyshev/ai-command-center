import AppKit
import SwiftUI

struct ProjectIcon: View {
    let folder: String
    @ViewState private var image: NSImage?

    var body: some View {
        Group {
            if let image {
                Image(nsImage:image).resizable().scaledToFit()
            } else {
                Image(systemName:"folder").font(.system(size:16))
            }
        }
        .frame(width:25,height:25)
        .accessibilityHidden(true)
        .task(id:folder) { image = Self.load(in:folder) }
    }

    static func load(in folder: String) -> NSImage? {
        let root = URL(fileURLWithPath:folder,isDirectory:true)
        if let image = siteIcon(in:root) { return image }
        if let data = try? Data(contentsOf:root.appendingPathComponent("Resources/Info.plist")),
           let info = try? PropertyListDecoder().decode(AppInfo.self,from:data),
           let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier:info.CFBundleIdentifier) {
            return NSWorkspace.shared.icon(forFile:app.path)
        }
        for subproject in ["game","web","frontend","site"] {
            if let image = siteIcon(in:root.appendingPathComponent(subproject,isDirectory:true)) { return image }
        }
        return nil
    }

    private struct AppInfo: Decodable {
        let CFBundleIdentifier: String
    }

    private static func siteIcon(in root: URL) -> NSImage? {
        for name in ["project-icon","favicon","apple-touch-icon","icon"] {
            for folder in ["","public","static","app","src/app"] {
                let directory = folder.isEmpty ? root : root.appendingPathComponent(folder,isDirectory:true)
                for type in ["png","svg","ico","icns"] {
                    let url = directory.appendingPathComponent(name).appendingPathExtension(type)
                    if let image = NSImage(contentsOf:url), image.isValid { return image }
                }
            }
        }
        for path in ["public/img/cm_logo.png","public/logo.svg","public/logo.png","logo.svg","logo.png"] {
            if let image = NSImage(contentsOf:root.appendingPathComponent(path)), image.isValid { return image }
        }
        return nil
    }
}
