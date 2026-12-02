import AppKit
import WebKit

@MainActor final class ProjectBrowser: NSObject, WKNavigationDelegate, WKUIDelegate {
    private static var windows: [UUID:(NSWindow,ProjectBrowser)] = [:]

    private let start: URL
    private let interactive: Bool
    private let view: WKWebView
    private var navigationError: String?
    private var browserRefs: [String:String] = [:]
    private var snapshotURL: URL?

    init(project: UUID, url: URL, interactive: Bool = false) {
        start = url
        self.interactive = interactive
        let config = WKWebViewConfiguration()
        config.websiteDataStore = WKWebsiteDataStore(forIdentifier:project)
        view = WKWebView(frame:NSRect(x:0,y:0,width:1180,height:800),configuration:config)
        super.init()
        view.navigationDelegate = self
        view.uiDelegate = self
    }

    static func openWindow(project: UUID, name: String, url: URL) {
        if let (window,browser) = windows[project], browser.start == url {
            window.makeKeyAndOrderFront(nil)
            return
        }
        windows[project]?.0.close()
        let browser = ProjectBrowser(project:project,url:url,interactive:true)
        let window = NSWindow(contentRect:browser.view.frame,styleMask:[.titled,.closable,.resizable,.miniaturizable],
                              backing:.buffered,defer:false)
        window.title = L("Браузер проекта") + " · " + name
        window.contentView = browser.view
        window.isReleasedWhenClosed = false
        window.center()
        windows[project] = (window,browser)
        browser.view.load(URLRequest(url:url))
        window.makeKeyAndOrderFront(nil)
    }

    private func accepts(_ url: URL?) -> Bool {
        guard let url, let origin = ProjectConnections.origin(url) else { return false }
        return interactive || origin == ProjectConnections.origin(start)
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if action.targetFrame?.isMainFrame == false { decisionHandler(.allow); return }
        let allowed = accepts(action.request.url)
        if !allowed { navigationError = "This address is outside the project website. Use the project browser window to sign in." }
        decisionHandler(allowed ? .allow : .cancel)
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        decisionHandler(response.isForMainFrame && !accepts(response.response.url) ? .cancel : .allow)
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if navigationAction.targetFrame == nil, accepts(navigationAction.request.url) {
            webView.load(navigationAction.request)
        }
        return nil
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        if (error as NSError).code != NSURLErrorCancelled { navigationError = error.localizedDescription }
    }

    func open(_ location: String) async throws -> String {
        let address = location.isEmpty ? start : URL(string:location,relativeTo:view.url ?? start)?.absoluteURL
        guard let address, accepts(address) else {
            throw BuroError("Only the website configured for this project can be opened.")
        }
        browserRefs.removeAll()
        navigationError = nil
        view.load(URLRequest(url:address))
        return try await snapshot()
    }

    func snapshot() async throws -> String {
        try await waitForPage()
        guard accepts(view.url) else { throw BuroError("Open the project website with browser_open first.") }
        let batch = UUID().uuidString
        let data = try await evaluate(Self.snapshotJS,arguments:["batch":batch])
        guard var page = data as? [String:Any], let elements = page["elements"] as? [[String:Any]] else {
            throw BuroError("Could not read the page.")
        }
        browserRefs = Dictionary(uniqueKeysWithValues:elements.compactMap { element -> (String,String)? in
            guard let ref = element["ref"] as? String, let label = element["label"] as? String else { return nil }
            return (ref,label)
        })
        snapshotURL = view.url
        page["url"] = view.url?.absoluteString
        return approvalDetails(page)
    }

    private func validate(_ ref: String) throws -> String {
        guard accepts(view.url), view.url == snapshotURL, let label = browserRefs[ref] else {
            throw BuroError("This control is stale. Refresh the browser snapshot.")
        }
        return label
    }

    func target(_ ref: String) throws -> String {
        let label = try validate(ref)
        return (view.url?.host() ?? "") + " · " + label
    }

    func interact(_ ref: String, text: String?) async throws -> String {
        _ = try validate(ref)
        navigationError = nil
        let previous = view.url
        let result = try? await evaluate(Self.actionJS,arguments:["ref":ref,"text":text as Any? ?? NSNull()])
        if let problem = result as? String, !problem.isEmpty { throw BuroError(problem) }
        if result == nil && !view.isLoading && view.url == previous {
            throw BuroError("The browser could not confirm the action. Inspect the page before trying again.")
        }
        // Many pages redraw after a click without a document navigation.
        try await Task.sleep(for:.milliseconds(220))
        return try await snapshot()
    }

    private func evaluate(_ script: String, arguments: [String:Any]) async throws -> Any {
        try await withCheckedThrowingContinuation { continuation in
            view.callAsyncJavaScript(script,arguments:arguments,in:nil,in:.defaultClient) { result in
                continuation.resume(with:result)
            }
        }
    }

    private func waitForPage() async throws {
        for _ in 0..<90 where view.isLoading {
            try await Task.sleep(for:.milliseconds(200))
        }
        try Task.checkCancellation()
        if let navigationError { throw BuroError(navigationError) }
        if view.isLoading { throw BuroError("The page is still loading. Call browser_snapshot again.") }
    }

    private static let snapshotJS = """
        const visible = e => !e.closest('[inert], [aria-hidden=true]') && e.getClientRects().length > 0
            && getComputedStyle(e).visibility === 'visible';
        const clean = s => (s || '').replace(/\\s+/g,' ').trim().slice(0,200);
        const useful = 'a[href],button,input:not([type=hidden]),textarea,select,summary,[role=button],[role=link],[role=combobox],[role=option],[contenteditable=true]';
        const mapped = Object.create(null);
        const elements = [...document.querySelectorAll(useful)].filter(visible).slice(0,130).map((el,i) => {
            const ref = batch + ':' + i;
            mapped[ref] = el;
            const label = clean(el.getAttribute('aria-label') || [...(el.labels || [])].map(x => x.innerText).join(' ')
                || el.innerText || el.getAttribute('placeholder') || el.getAttribute('title') || el.name || el.type || el.tagName);
            const item = {ref,label,kind:el.getAttribute('role') || el.type || el.tagName.toLowerCase(),disabled:el.disabled || false};
            if (el instanceof HTMLAnchorElement && /^https?:/.test(el.href)) item.href = el.href;
            if (el instanceof HTMLSelectElement) item.options = [...el.options].slice(0,40).map(x => clean(x.text));
            return item;
        });
        globalThis.buroElements = mapped;
        return {title:document.title,text:(document.body?.innerText || '').slice(0,20000),elements};
        """

    private static let actionJS = """
        const el = globalThis.buroElements?.[ref];
        if (!el?.isConnected || el.disabled || el.closest('[inert], [aria-hidden=true]') || !el.getClientRects().length)
            return 'Элемент устарел. Обновите снимок страницы.';
        if (text === null) {
            el.scrollIntoView({block:'center'});
            el.click();
            return '';
        }
        if (el.readOnly || /password|secret|csrf|authenticity|token|otp/i.test([el.type,el.name,el.id,el.autocomplete].join(' ')))
            return 'Для ввода учётных данных используйте окно браузера проекта.';
        el.focus();
        if (el instanceof HTMLSelectElement) {
            const option = [...el.options].find(x => x.text === text || x.value === text);
            if (!option || option.disabled) return 'Такого варианта нет.';
            el.value = option.value;
        } else if (el instanceof HTMLInputElement && /^(text|search|email|url|tel|date|number)$/.test(el.type)
                || el instanceof HTMLTextAreaElement) {
            const property = Object.getOwnPropertyDescriptor(Object.getPrototypeOf(el),'value');
            property.set.call(el,text);
        } else if (el.isContentEditable) el.textContent = text;
        else return 'Элемент не является полем ввода.';
        el.dispatchEvent(new Event('input',{bubbles:true}));
        el.dispatchEvent(new Event('change',{bubbles:true}));
        return '';
        """
}
