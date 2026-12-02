import AppKit
import ImageIO

enum AgentReplyImages {
    struct Preview {
        let image: NSImage
        let file: URL
        fileprivate let root: URL

        func fullSizeImage() -> NSImage? {
            let original = file.resolvingSymlinksInPath()
            guard AgentReplyImages.contains(original,in:root),
                  (try? original.resourceValues(forKeys:[.isRegularFileKey]))?.isRegularFile == true,
                  let source = AgentReplyImages.imageSource(original),
                  let properties = CGImageSourceCopyPropertiesAtIndex(source,0,nil) as? [CFString:Any],
                  let width = properties[kCGImagePropertyPixelWidth] as? Int,
                  let height = properties[kCGImagePropertyPixelHeight] as? Int else { return nil }
            return AgentReplyImages.decode(source,maxPixels:max(width,height))
        }
    }

    static let instructions = """


    Если в готовом ответе упоминаешь сохранённое изображение, покажи его в самом ответе на отдельной строке: ![Краткое описание](<абсолютный-путь-к-файлу>). Вставляй существующие изображения из рабочей папки проекта или из каталога generated_images в CODEX_HOME. Для файла, уже сохранённого Codex в generated_images, используй его абсолютный путь. Оформи вставку в видимом тексте ответа, в том числе внутри поля answer, если используется JSON.
    """

    static let codexHome = ProcessInfo.processInfo.environment["CODEX_HOME"].map { URL(fileURLWithPath:$0,isDirectory:true) }
        ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex",isDirectory:true)

    private static let extensions: Set<String> = ["png", "jpg", "jpeg", "gif", "webp", "heic", "heif", "tiff", "tif", "bmp", "avif"]
    private static let loosePath = try! NSRegularExpression(pattern:
        #"(?<![\p{L}\p{N}_.@/%:\\-])/?[\p{L}\p{N}_%.-]+(?:/[\p{L}\p{N}_%.-]+)*\.[a-zA-Z0-9]+(?![\p{L}\p{N}_%/-]|\.[\p{L}\p{N}])"#)

    private static let cache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.totalCostLimit = 64 * 1024 * 1024
        return cache
    }()

    static func previews(in blocks: [MarkdownBlock], folder: String, codexHome: URL = AgentReplyImages.codexHome) -> [Preview] {
        guard folder.hasPrefix("/") else { return [] }
        let root = URL(fileURLWithPath:folder,isDirectory:true).resolvingSymlinksInPath()
        let generated = codexHome.resolvingSymlinksInPath().appendingPathComponent("generated_images",isDirectory:true)
        var seen = Set<URL>()
        var images: [Preview] = []

        for block in blocks {
            switch block.kind {
            case .code, .rule: continue
            case .table, .paragraph, .heading: break
            }
            let fragments = block.rows.isEmpty ? [block.text] : block.rows.flatMap { $0 }
            for fragment in fragments {
                for run in fragment.runs {
                    let paths: [String]
                    let reference = run.imageURL ?? run.link
                    if let url = reference {
                        guard (url.scheme == nil || url.isFileURL), url.host == nil else { continue }
                        paths = [url.path]
                    } else {
                        let value = String(fragment[run.range].characters)
                        if run.inlinePresentationIntent?.contains(.code) == true {
                            paths = [value]
                        } else {
                            let text = value as NSString
                            paths = loosePath.matches(in:value,range:NSRange(location:0,length:text.length)).map { text.substring(with:$0.range) }
                        }
                    }
                    for path in paths where extensions.contains((path as NSString).pathExtension.lowercased()) {
                        let file = URL(fileURLWithPath:path,relativeTo:root).standardizedFileURL.resolvingSymlinksInPath()
                        let allowed: URL
                        if contains(file,in:root) { allowed = root }
                        else if reference != nil, path.hasPrefix("/"), contains(file,in:generated) { allowed = generated }
                        else { continue }
                        guard seen.insert(file).inserted, let image = thumbnail(file) else { continue }
                        images.append(Preview(image:image,file:file,root:allowed))
                    }
                }
            }
        }
        return images
    }

    private static func contains(_ file: URL, in root: URL) -> Bool {
        file.path.hasPrefix(root.path == "/" ? "/" : root.path + "/")
    }

    private static func thumbnail(_ file: URL) -> NSImage? {
        guard let attributes = try? file.resourceValues(forKeys:[.isRegularFileKey,.fileSizeKey,.contentModificationDateKey]),
              attributes.isRegularFile == true,
              let size = attributes.fileSize, let modified = attributes.contentModificationDate else { return nil }
        let key = "\(file.path)\n\(size)\n\(modified.timeIntervalSinceReferenceDate)" as NSString
        if let cached = cache.object(forKey:key) { return cached }
        guard let source = imageSource(file), let image = decode(source,maxPixels:1800) else { return nil }
        cache.setObject(image,forKey:key,cost:Int(image.size.width * image.size.height) * 4)
        return image
    }

    private static func imageSource(_ file: URL) -> CGImageSource? {
        CGImageSourceCreateWithURL(file as CFURL,[kCGImageSourceShouldCache:false] as CFDictionary)
    }

    private static func decode(_ source: CGImageSource,maxPixels: Int) -> NSImage? {
        guard let image = CGImageSourceCreateThumbnailAtIndex(source,0,[
            kCGImageSourceCreateThumbnailFromImageAlways:true,
            kCGImageSourceCreateThumbnailWithTransform:true,
            kCGImageSourceThumbnailMaxPixelSize:maxPixels
        ] as CFDictionary) else { return nil }
        return NSImage(cgImage:image,size:.zero)
    }
}

final class AgentReplyImageCell: NSTextAttachmentCell {
    let preview: AgentReplyImages.Preview?

    init(preview: AgentReplyImages.Preview,size: NSSize) {
        self.preview = preview
        let image = preview.image.copy() as! NSImage
        image.size = size
        super.init(imageCell:image)
    }

    required init(coder: NSCoder) {
        preview = nil
        super.init(coder:coder)
    }
}
