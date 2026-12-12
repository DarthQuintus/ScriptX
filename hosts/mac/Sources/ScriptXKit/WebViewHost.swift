#if canImport(AppKit)
import AppKit
import WebKit

/// WebViews eines Laufs (web.load, web.evaluate, web.present, web.allowRequest). Nur auf dem Haupt-Thread benutzen.
@MainActor
final class WebViewHost {
    private let emit: HostEventSink
    private var entries: [String: WebEntry] = [:]
    private var nextRequestId = 1

    init(emit: @escaping HostEventSink) {
        self.emit = emit
    }

    func call(_ name: String, _ p: [String: Any], _ done: @escaping (Result<Any?, Error>) -> Void) {
        guard let id = p["id"] as? String else { done(.failure(WireError("invalid_params", "Parameter fehlt: id"))); return }
        let entry = entries[id] ?? {
            let e = WebEntry(id: id, host: self)
            entries[id] = e
            return e
        }()
        if let intercept = p["intercept"] as? Bool { entry.intercept = intercept }
        switch name {
        case "web.load": entry.load(p, done)
        case "web.evaluate": entry.evaluate(js: (p["js"] as? String) ?? "", useCallback: (p["useCallback"] as? Bool) == true, done)
        case "web.present": entry.present(fullscreen: (p["fullscreen"] as? Bool) == true, done)
        default: done(.failure(WireError("unsupported", "\(name) nicht unterstützt", feature: name, platform: HostDispatcher.platform)))
        }
    }

    /// Antwort des Kerns auf web.request.
    func decide(_ p: [String: Any]) {
        guard let id = p["id"] as? String, let rid = (p["requestId"] as? NSNumber)?.intValue else { return }
        entries[id]?.decide(requestId: rid, allow: (p["allow"] as? Bool) ?? true)
    }

    func closeAll() {
        for e in entries.values { e.shutdown() }
        entries.removeAll()
    }

    func requestNavigation(_ entry: WebEntry, url: String, method: String, type: String) -> Int {
        let rid = nextRequestId
        nextRequestId += 1
        emit("web.request", ["id": entry.id, "requestId": rid, "url": url, "method": method, "navigationType": type])
        return rid
    }
}

/// Eine WebView mit Fenster (sobald gezeigt) und offenen Aufrufen.
@MainActor
final class WebEntry: NSObject, WKNavigationDelegate, WKUIDelegate, NSWindowDelegate {
    let id: String
    var intercept = false
    private weak var host: WebViewHost?
    let webView: WKWebView
    private var window: NSWindow?
    private var loadDone: [(Result<Any?, Error>) -> Void] = []
    private var presentDone: [(Result<Any?, Error>) -> Void] = []
    private var evalDone: [Int: (Result<Any?, Error>) -> Void] = [:]
    private var nextEval = 1
    private var decisions: [Int: (WKNavigationActionPolicy) -> Void] = [:]
    private var titleObservation: NSKeyValueObservation?

    init(id: String, host: WebViewHost) {
        self.id = id
        self.host = host
        let config = WKWebViewConfiguration()
        // Seiten aus Dateien dürfen Nachbardateien laden (Scriptable erlaubt das ebenso).
        config.preferences.setValue(true, forKey: "allowFileAccessFromFileURLs")
        webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 820, height: 640), configuration: config)
        super.init()
        webView.navigationDelegate = self
        webView.uiDelegate = self
        if #available(macOS 13.3, *) { webView.isInspectable = true }
    }

    // MARK: Laden

    func load(_ p: [String: Any], _ done: @escaping (Result<Any?, Error>) -> Void) {
        if let html = p["html"] as? String {
            webView.loadHTMLString(html, baseURL: (p["baseURL"] as? String).flatMap(URL.init(string:)))
        } else if let file = p["file"] as? String {
            let url = URL(fileURLWithPath: file)
            guard FileManager.default.fileExists(atPath: file) else {
                done(.failure(WireError("not_found", "Datei nicht gefunden: \(file)")))
                return
            }
            webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        } else if let raw = p["url"] as? String, let url = URL(string: raw) {
            var req = URLRequest(url: url)
            req.httpMethod = (p["method"] as? String) ?? "GET"
            for (k, v) in (p["headers"] as? [String: Any]) ?? [:] { req.setValue("\(v)", forHTTPHeaderField: k) }
            webView.load(req)
        } else {
            done(.failure(WireError("invalid_params", "html, file oder url fehlt")))
            return
        }
        // Ein neues Laden ersetzt ein noch laufendes – das alte gilt dann als erledigt.
        finishLoads(.success(nil))
        loadDone.append(done)
    }

    private func finishLoads(_ r: Result<Any?, Error>) {
        let list = loadDone
        loadDone.removeAll()
        for d in list { d(r) }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        finishLoads(.success(nil))
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        loadFailed(error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        loadFailed(error)
    }

    private func loadFailed(_ error: Error) {
        let e = error as NSError
        // Abgebrochen (neues Laden) oder von shouldAllowRequest verhindert: kein Fehler fürs Script.
        if (e.domain == NSURLErrorDomain && e.code == NSURLErrorCancelled) || (e.domain == "WebKitErrorDomain" && e.code == 102) {
            finishLoads(.success(nil))
        } else {
            finishLoads(.failure(WireError("network", raw: e.localizedDescription)))
        }
    }

    // MARK: shouldAllowRequest

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        guard intercept, let host else { decisionHandler(.allow); return }
        let types: [WKNavigationType: String] = [.linkActivated: "linkActivated", .formSubmitted: "formSubmitted",
                                                  .backForward: "backForward", .reload: "reload", .formResubmitted: "formResubmitted"]
        let rid = host.requestNavigation(self, url: navigationAction.request.url?.absoluteString ?? "",
                                         method: navigationAction.request.httpMethod ?? "GET",
                                         type: types[navigationAction.navigationType] ?? "other")
        decisions[rid] = decisionHandler
        // Antwortet der Kern nicht (lange Rechnung, Lauf beendet), nach 10 s erlauben.
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in
            MainActor.assumeIsolated { self?.decide(requestId: rid, allow: true) }
        }
    }

    func decide(requestId: Int, allow: Bool) {
        decisions.removeValue(forKey: requestId)?(allow ? .allow : .cancel)
    }

    // MARK: evaluateJavaScript

    func evaluate(js: String, useCallback: Bool, _ done: @escaping (Result<Any?, Error>) -> Void) {
        // Indirektes eval: Code läuft im globalen Bereich der Seite wie bei Scriptable; Ergebnis als JSON-Text.
        let body = useCallback
            ? """
              return await new Promise((resolve, reject) => {
                window.completion = (v) => { try { resolve(JSON.stringify(v === undefined ? null : v)) } catch (e) { resolve("null") } };
                try { (0, eval)(__sx) } catch (e) { reject(e) }
              });
              """
            : """
              const v = (0, eval)(__sx);
              try { return JSON.stringify(v === undefined ? null : v) } catch (e) { return "null" }
              """
        let token = nextEval
        nextEval += 1
        evalDone[token] = done
        webView.callAsyncJavaScript(body, arguments: ["__sx": js], in: nil, in: .page) { [weak self] result in
            MainActor.assumeIsolated {
                guard let done = self?.evalDone.removeValue(forKey: token) else { return }
                switch result {
                case .success(let value):
                    let text = (value as? String) ?? "null"
                    let parsed = (try? JSONSerialization.jsonObject(with: Data(text.utf8), options: .fragmentsAllowed)) ?? NSNull()
                    done(.success(["result": parsed]))
                case .failure(let error):
                    let e = error as NSError
                    let msg = e.userInfo["WKJavaScriptExceptionMessage"] as? String ?? e.localizedDescription
                    done(.failure(WireError("host_error", "Fehler in der WebView: \(msg)")))
                }
            }
        }
    }

    // MARK: Fenster

    func present(fullscreen: Bool, _ done: @escaping (Result<Any?, Error>) -> Void) {
        presentDone.append(done)
        MacUIHost.bringToFront()
        if let window {
            window.makeKeyAndOrderFront(nil)
            return
        }
        let w = MacUIHost.window(title: webView.title.flatMap { $0.isEmpty ? nil : $0 } ?? "ScriptX", content: webView,
                                 size: NSSize(width: 820, height: 640), fullscreen: fullscreen)
        w.delegate = self
        titleObservation = webView.observe(\.title) { [weak w] view, _ in
            let title = view.title
            DispatchQueue.main.async {
                MainActor.assumeIsolated { if let t = title, !t.isEmpty { w?.title = t } }
            }
        }
        window = w
        w.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        window?.delegate = nil
        window?.contentView = NSView()
        window = nil
        titleObservation = nil
        let list = presentDone
        presentDone.removeAll()
        for d in list { d(.success(nil)) }
    }

    /// Ende des Laufs: Fenster zu, offene Aufrufe beenden, Navigation erlauben.
    func shutdown() {
        window?.close()
        for (_, d) in decisions { d(.cancel) }
        decisions.removeAll()
        finishLoads(.failure(WireError("cancelled", "WebView geschlossen")))
        let evals = evalDone
        evalDone.removeAll()
        for (_, d) in evals { d(.failure(WireError("cancelled", "WebView geschlossen"))) }
        webView.stopLoading()
    }

    // MARK: alert(), confirm(), prompt(), <input type=file>, target=_blank

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor () -> Void) {
        let a = NSAlert()
        a.messageText = message
        a.addButton(withTitle: "OK")
        a.runModal()
        completionHandler()
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor (Bool) -> Void) {
        let a = NSAlert()
        a.messageText = message
        a.addButton(withTitle: "OK")
        a.addButton(withTitle: String(localized: "Abbrechen", bundle: .module)).keyEquivalent = "\u{1b}"
        completionHandler(a.runModal() == .alertFirstButtonReturn)
    }

    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor (String?) -> Void) {
        let a = NSAlert()
        a.messageText = prompt
        a.addButton(withTitle: "OK")
        a.addButton(withTitle: String(localized: "Abbrechen", bundle: .module)).keyEquivalent = "\u{1b}"
        let f = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        f.stringValue = defaultText ?? ""
        a.accessoryView = f
        a.window.initialFirstResponder = f
        completionHandler(a.runModal() == .alertFirstButtonReturn ? f.stringValue : nil)
    }

    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor ([URL]?) -> Void) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        panel.canChooseDirectories = parameters.allowsDirectories
        completionHandler(panel.runModal() == .OK ? panel.urls : nil)
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        // target="_blank" und window.open: im selben Fenster öffnen (läuft dabei durch shouldAllowRequest).
        if navigationAction.targetFrame == nil { webView.load(navigationAction.request) }
        return nil
    }
}
#endif
