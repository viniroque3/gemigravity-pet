import Cocoa
import WebKit
import Network
import Speech
import AVFoundation
import CoreImage
import Security
import Darwin

enum AgentProvider: String, CaseIterable {
    case antigravity
    case claude
    case chatgpt

    var displayName: String {
        switch self {
        case .antigravity: return "Antigravity"
        case .claude: return "Claude Code"
        case .chatgpt: return "ChatGPT"
        }
    }
}

enum KeychainStore {
    private static let service = "dev.gemigravity.pet"

    static func save(_ value: String, account: String) {
        let data = Data(value.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
        guard !value.isEmpty else { return }
        var item = query
        item[kSecValueData as String] = data
        SecItemAdd(item as CFDictionary, nil)
    }

    static func load(account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
}

// MARK: - Key-Capable Floating Transparent Panel

final class PetPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

// MARK: - Draggable Transparent WKWebView

final class PetWebView: WKWebView {
    var onRightClick: ((NSEvent) -> Void)?
    var onDragHover: ((Bool) -> Void)?
    var onFilesDropped: (([String]) -> Void)?
    var petAreaHeight: CGFloat = 156
    private var dragStartScreen: NSPoint?
    private var windowStartOrigin: NSPoint?
    private var didDrag = false

    override init(frame: CGRect, configuration: WKWebViewConfiguration) {
        super.init(frame: frame, configuration: configuration)
        registerForDraggedTypes([.fileURL])
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        registerForDraggedTypes([.fileURL])
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        if hasFileURLs(sender) {
            onDragHover?(true)
            return .copy
        }
        return []
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        onDragHover?(false)
    }

    override func draggingEnded(_ sender: NSDraggingInfo) {
        onDragHover?(false)
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        return hasFileURLs(sender)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        onDragHover?(false)
        let urls = extractFileURLs(sender)
        guard !urls.isEmpty else { return false }
        let paths = urls.map { $0.path }
        DispatchQueue.main.async { [weak self] in
            self?.onFilesDropped?(paths)
        }
        return true
    }

    private func hasFileURLs(_ info: NSDraggingInfo) -> Bool {
        return !extractFileURLs(info).isEmpty
    }

    private func extractFileURLs(_ info: NSDraggingInfo) -> [URL] {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        return (info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL]) ?? []
    }

    override func mouseDown(with event: NSEvent) {
        let local = convert(event.locationInWindow, from: nil)
        // Only drag when grabbing the pet area; upper area is for text input & reply card
        if local.y <= petAreaHeight {
            dragStartScreen = NSEvent.mouseLocation
            windowStartOrigin = window?.frame.origin
            didDrag = false
        } else {
            dragStartScreen = nil
            windowStartOrigin = nil
        }
        super.mouseDown(with: event)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = dragStartScreen, let origin = windowStartOrigin, let win = window else {
            super.mouseDragged(with: event)
            return
        }
        let current = NSEvent.mouseLocation
        let dx = current.x - start.x
        let dy = current.y - start.y
        if hypot(dx, dy) > 4 {
            didDrag = true
            win.setFrameOrigin(NSPoint(x: origin.x + dx, y: origin.y + dy))
        }
    }

    override func mouseUp(with event: NSEvent) {
        let wasDrag = didDrag
        dragStartScreen = nil
        windowStartOrigin = nil
        didDrag = false
        if !wasDrag {
            super.mouseUp(with: event)
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        onRightClick?(event)
    }
}

// MARK: - Native macOS Speech-to-Text Controller

final class SpeechController {
    private let speechRecognizer = SFSpeechRecognizer(locale: Locale.current) ?? SFSpeechRecognizer()
    private let audioEngine = AVAudioEngine()
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private(set) var isListening = false

    var onTranscript: ((String, Bool) -> Void)?
    var onStateChange: ((Bool) -> Void)?
    var onError: ((String) -> Void)?

    func toggle() {
        if isListening {
            stop()
        } else {
            requestPermissionsAndStart()
        }
    }

    private func requestPermissionsAndStart() {
        SFSpeechRecognizer.requestAuthorization { [weak self] authStatus in
            DispatchQueue.main.async {
                guard let self = self else { return }
                guard authStatus == .authorized else {
                    self.onError?("Allow Speech Recognition in macOS Settings")
                    return
                }
                AVCaptureDevice.requestAccess(for: .audio) { granted in
                    DispatchQueue.main.async {
                        if granted {
                            self.startRecording()
                        } else {
                            self.onError?("Allow Microphone access in macOS Settings")
                        }
                    }
                }
            }
        }
    }

    private func startRecording() {
        stop()
        guard let recognizer = speechRecognizer, recognizer.isAvailable else {
            onError?("Speech recognition unavailable")
            return
        }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        self.recognitionRequest = request

        let inputNode = audioEngine.inputNode
        let format = inputNode.outputFormat(forBus: 0)
        inputNode.removeTap(onBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            request.append(buffer)
        }

        audioEngine.prepare()
        do {
            try audioEngine.start()
        } catch {
            onError?("Failed to start microphone")
            stop()
            return
        }

        isListening = true
        onStateChange?(true)

        recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
            DispatchQueue.main.async {
                guard let self = self else { return }
                if let result = result {
                    let text = result.bestTranscription.formattedString
                    self.onTranscript?(text, result.isFinal)
                    if result.isFinal {
                        self.stop()
                    }
                }
                if error != nil {
                    self.stop()
                }
            }
        }
    }

    func stop() {
        if audioEngine.isRunning {
            audioEngine.stop()
            audioEngine.inputNode.removeTap(onBus: 0)
        }
        recognitionRequest?.endAudio()
        recognitionRequest = nil
        recognitionTask?.cancel()
        recognitionTask = nil
        if isListening {
            isListening = false
            onStateChange?(false)
        }
    }
}

// MARK: - Lightweight Local HTTP Server (127.0.0.1:23334)

final class LocalHTTPServer {
    private let port: UInt16
    private var listener: NWListener?
    private let queue = DispatchQueue(label: "gemigravity.http")
    var onStateEvent: ((String, String?, String?) -> Void)?
    var onPermissionRequest: ((String, String, String, String?, @escaping (String) -> Void) -> Void)?

    init(port: UInt16 = 23334) {
        self.port = port
    }

    func start() {
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = NWEndpoint.hostPort(
            host: NWEndpoint.Host("127.0.0.1"),
            port: NWEndpoint.Port(rawValue: port)!
        )
        do {
            let listener = try NWListener(using: params)
            listener.newConnectionHandler = { [weak self] conn in
                self?.handle(connection: conn)
            }
            listener.start(queue: queue)
            self.listener = listener
        } catch {
            NSLog("GemiGravity HTTP server failed to start: \(error)")
        }
    }

    private func sendJSON(_ body: String, status: String = "200 OK", on connection: NWConnection) {
        let http = "HTTP/1.1 \(status)\r\nContent-Type: application/json\r\nContent-Length: \(body.utf8.count)\r\nAccess-Control-Allow-Origin: *\r\nAccess-Control-Allow-Methods: GET, POST, OPTIONS\r\nAccess-Control-Allow-Headers: Content-Type\r\nConnection: close\r\n\r\n\(body)"
        connection.send(content: http.data(using: .utf8), completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    private func handle(connection: NWConnection) {
        connection.start(queue: queue)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 32768) { [weak self] data, _, _, _ in
            guard let self = self, let data = data, let raw = String(data: data, encoding: .utf8) else {
                connection.cancel()
                return
            }

            if raw.hasPrefix("OPTIONS ") {
                self.sendJSON("", status: "204 No Content", on: connection)
                return
            }

            if raw.hasPrefix("GET /health") {
                self.sendJSON("{\"status\":\"ok\",\"app\":\"gemigravity-pet\"}", on: connection)
                return
            }

            if raw.hasPrefix("POST /permission"), let range = raw.range(of: "\r\n\r\n") {
                let bodyStr = String(raw[range.upperBound...])
                if let bodyData = bodyStr.data(using: .utf8),
                   let json = try? JSONSerialization.jsonObject(with: bodyData) as? [String: Any] {
                    let tool = (json["tool"] as? String) ?? "tool"
                    let detail = (json["detail"] as? String) ?? ""
                    let provider = json["provider"] as? String
                    let reqId = (json["requestId"] as? String) ?? UUID().uuidString
                    if let handler = self.onPermissionRequest {
                        DispatchQueue.main.async {
                            handler(reqId, tool, detail, provider) { decision in
                                self.queue.async {
                                    self.sendJSON("{\"decision\":\"\(decision)\"}", on: connection)
                                }
                            }
                        }
                        return
                    }
                }
                self.sendJSON("{\"decision\":\"ask\"}", on: connection)
                return
            }

            if raw.hasPrefix("POST /state"), let range = raw.range(of: "\r\n\r\n") {
                let bodyStr = String(raw[range.upperBound...])
                if let bodyData = bodyStr.data(using: .utf8),
                   let json = try? JSONSerialization.jsonObject(with: bodyData) as? [String: Any],
                   let state = json["state"] as? String {
                    let label = json["label"] as? String
                    let provider = json["provider"] as? String
                    DispatchQueue.main.async {
                        self.onStateEvent?(state, label, provider)
                    }
                }
            }
            self.sendJSON("{\"ok\":true}", on: connection)
        }
    }
}

// MARK: - Opt-In Mobile Remote Server (0.0.0.0:23335, Token-Protected)

final class MobileRemoteServer {
    let port: UInt16
    private(set) var token: String
    private(set) var isRunning = false
    private var listener: NWListener?
    private let queue = DispatchQueue(label: "gemigravity.mobile")

    var onGetStatus: (() -> String)?
    var onCommand: ((String, String, String, String, String) -> Void)?
    var onApproval: ((String, String) -> Void)?
    var onTriggerUpdate: (() -> Void)?

    init(port: UInt16 = 23335) {
        self.port = port
        self.token = MobileRemoteServer.generateToken()
    }

    static func generateToken() -> String {
        let digits = Array("0123456789")
        return String((0..<6).map { _ in digits.randomElement()! })
    }

    func start() {
        guard !isRunning else { return }
        token = MobileRemoteServer.generateToken()
        do {
            let params = NWParameters.tcp
            let listener = try NWListener(using: params, on: NWEndpoint.Port(rawValue: port)!)
            listener.service = NWListener.Service(name: Host.current().localizedName ?? "GemiGravity-Mac", type: "_gemigravity._tcp")
            listener.newConnectionHandler = { [weak self] conn in
                self?.handle(connection: conn)
            }
            listener.start(queue: queue)
            self.listener = listener
            self.isRunning = true
        } catch {
            NSLog("GemiGravity Mobile server failed: \(error)")
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
        isRunning = false
    }

    static func detectIPs() -> (lan: String?, tailscale: String?) {
        var lanIP: String?
        var tsIP: String?
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return (nil, nil) }
        defer { freeifaddrs(ifaddr) }

        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let p = ptr {
            let flags = Int32(p.pointee.ifa_flags)
            if (flags & IFF_UP) != 0, (flags & IFF_LOOPBACK) == 0,
               let addr = p.pointee.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET) {
                var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                    let ip = String(cString: host)
                    let name = String(cString: p.pointee.ifa_name)
                    if ip.hasPrefix("100.") {
                        tsIP = ip
                    } else if name == "en0" || name == "en1" || lanIP == nil {
                        lanIP = ip
                    }
                }
            }
            ptr = p.pointee.ifa_next
        }
        return (lanIP, tsIP)
    }

    private func sendResponse(_ status: String, contentType: String, body: Data, on connection: NWConnection) {
        let header = "HTTP/1.1 \(status)\r\nContent-Type: \(contentType)\r\nContent-Length: \(body.count)\r\nAccess-Control-Allow-Origin: *\r\nAccess-Control-Allow-Methods: GET, POST, OPTIONS\r\nAccess-Control-Allow-Headers: Content-Type, X-Pet-Token\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n"
        var payload = Data(header.utf8)
        payload.append(body)
        connection.send(content: payload, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    private func isAuthorized(requestLine: String, headers: String) -> Bool {
        if requestLine.contains("token=\(token)") { return true }
        for line in headers.components(separatedBy: "\r\n") {
            if line.lowercased().hasPrefix("x-pet-token:") {
                let val = line.dropFirst("x-pet-token:".count).trimmingCharacters(in: .whitespaces)
                if val == token { return true }
            }
        }
        return false
    }

    private func handle(connection: NWConnection) {
        connection.start(queue: queue)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 32768) { [weak self] data, _, _, _ in
            guard let self = self, let data = data, let raw = String(data: data, encoding: .utf8) else {
                connection.cancel()
                return
            }
            let parts = raw.components(separatedBy: "\r\n\r\n")
            let head = parts.first ?? ""
            let bodyStr = parts.count > 1 ? parts[1] : ""
            let reqLine = head.components(separatedBy: "\r\n").first ?? ""

            if reqLine.hasPrefix("OPTIONS ") {
                self.sendResponse("204 No Content", contentType: "text/plain", body: Data(), on: connection)
                return
            }

            guard self.isAuthorized(requestLine: reqLine, headers: head) else {
                self.sendResponse("401 Unauthorized", contentType: "application/json", body: Data("{\"error\":\"unauthorized\"}".utf8), on: connection)
                return
            }

            if reqLine.hasPrefix("GET /mobile") {
                let htmlURL = Bundle.main.url(forResource: "mobile", withExtension: "html")
                    ?? URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("web/mobile.html")
                let htmlData = (try? Data(contentsOf: htmlURL)) ?? Data("<h1>mobile.html not found</h1>".utf8)
                self.sendResponse("200 OK", contentType: "text/html; charset=utf-8", body: htmlData, on: connection)
                return
            }

            if reqLine.hasPrefix("GET /api/status") {
                DispatchQueue.main.async {
                    let json = self.onGetStatus?() ?? "{}"
                    self.queue.async {
                        self.sendResponse("200 OK", contentType: "application/json; charset=utf-8", body: Data(json.utf8), on: connection)
                    }
                }
                return
            }

            if reqLine.hasPrefix("POST /api/command") {
                if let bData = bodyStr.data(using: .utf8),
                   let obj = try? JSONSerialization.jsonObject(with: bData) as? [String: Any],
                   let text = obj["text"] as? String {
                    let tid = obj["topicId"] as? String ?? ""
                    let ttitle = obj["topicTitle"] as? String ?? ""
                    let pid = obj["projectId"] as? String ?? ""
                    let cwd = obj["cwd"] as? String ?? ""
                    DispatchQueue.main.async {
                        self.onCommand?(text, tid, ttitle, pid, cwd)
                    }
                }
                self.sendResponse("200 OK", contentType: "application/json", body: Data("{\"ok\":true}".utf8), on: connection)
                return
            }

            if reqLine.hasPrefix("POST /api/update") {
                DispatchQueue.main.async {
                    self.onTriggerUpdate?()
                }
                self.sendResponse("200 OK", contentType: "application/json", body: Data("{\"ok\":true}".utf8), on: connection)
                return
            }

            if reqLine.hasPrefix("POST /api/approval") {
                if let bData = bodyStr.data(using: .utf8),
                   let obj = try? JSONSerialization.jsonObject(with: bData) as? [String: Any],
                   let reqId = obj["requestId"] as? String,
                   let decision = obj["decision"] as? String {
                    DispatchQueue.main.async {
                        self.onApproval?(reqId, decision)
                    }
                }
                self.sendResponse("200 OK", contentType: "application/json", body: Data("{\"ok\":true}".utf8), on: connection)
                return
            }

            self.sendResponse("404 Not Found", contentType: "application/json", body: Data("{\"error\":\"not_found\"}".utf8), on: connection)
        }
    }
}

// MARK: - App Delegate

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, WKScriptMessageHandler {
    private var panel: PetPanel!
    private var webView: PetWebView!
    private var statusItem: NSStatusItem!
    private var server: LocalHTTPServer!
    private let mobileServer = MobileRemoteServer(port: 23335)
    private var qrWindow: NSPanel?
    private let speech = SpeechController()
    private var mouseMonitor: Any?
    private var dragStartScreen: NSPoint?
    private var windowStartOrigin: NSPoint?
    private var didDragPet = false
    private var eyeTimer: Timer?
    private var lastEyeDx: CGFloat = 99
    private var lastEyeDy: CGFloat = 99
    private var watchdogTimer: Timer?

    private var dndEnabled = false
    private var petApprovalsEnabled = true
    private var miniMode = false
    private var compactSize: CGFloat = 196
    private var isExpanded = false
    private var preMiniOrigin: NSPoint?
    private var pendingApprovals: [String: (String) -> Void] = [:]
    private var activeApprovalMeta: [String: String]?
    private var approvalTimers: [String: Timer] = [:]
    private var currentStateName = "idle"
    private var currentStateLabel = "Ready"
    private var lastReplyText = ""
    private var activeProvider: AgentProvider = {
        let saved = UserDefaults.standard.string(forKey: "GemiGravityProvider") ?? "antigravity"
        return AgentProvider(rawValue: saved) ?? .antigravity
    }()
    private var activeSkin: String = {
        UserDefaults.standard.string(forKey: "GemiGravityProvider") ?? "antigravity"
    }()
    private var autoSkinEnabled: Bool = {
        UserDefaults.standard.object(forKey: "GemiGravityAutoSkin") as? Bool ?? true
    }()
    private let userName: String = {
        let full = NSFullUserName().trimmingCharacters(in: .whitespacesAndNewlines)
        if let first = full.split(separator: " ").first, !first.isEmpty {
            return String(first)
        }
        return NSUserName()
    }()
    private struct AvailableUpdate {
        let label: String
        let zipAssetURL: String?
        let tarballURL: String
        let commitSHA: String?
    }

    private var availableUpdate: AvailableUpdate?
    private var isCheckingUpdate = false
    private var isInstallingUpdate = false
    private var updateTimer: Timer?
    private var notifiedUpdateLabel: String?
    private var currentAppVersion: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "1.0"
    }
    private var currentCommitSHA: String {
        ((Bundle.main.object(forInfoDictionaryKey: "GemiGravityCommit") as? String) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
    private var updateRepo: String {
        let r = (Bundle.main.object(forInfoDictionaryKey: "GemiGravityRepo") as? String) ?? ""
        return r.isEmpty ? "viniroque3/gemigravity-pet" : r
    }

    private let homeDir = FileManager.default.homeDirectoryForCurrentUser.path

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        setupWindow()
        setupSpeechCallbacks()
        setupStatusBar()
        setupEyeTracking()
        setupPetDragMonitor()
        setupHTTPServer()
        setupAutoUpdater()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            guard let self = self else { return }
            self.evalJS("window.GemiGravity && window.GemiGravity.setProvider('\(self.activeProvider.rawValue)', false);")
        }
    }

    private func setupWindow() {
        let initW = max(compactSize, 276)
        let initH = compactSize + 88
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let origin = NSPoint(x: screen.maxX - initW - 16, y: screen.minY + 24)
        let rect = NSRect(origin: origin, size: NSSize(width: initW, height: initH))

        panel = PetPanel(
            contentRect: rect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.delegate = self

        let contentController = WKUserContentController()
        contentController.add(self, name: "pet")
        let config = WKWebViewConfiguration()
        config.userContentController = contentController
        config.websiteDataStore = .nonPersistent()
        config.suppressesIncrementalRendering = true

        webView = PetWebView(frame: NSRect(origin: .zero, size: rect.size), configuration: config)
        webView.autoresizingMask = [.width, .height]
        webView.setValue(false, forKey: "drawsBackground")
        webView.onRightClick = { [weak self] event in
            guard let self = self else { return }
            NSMenu.popUpContextMenu(self.buildMenu(), with: event, for: self.webView)
        }
        webView.onDragHover = { [weak self] hovering in
            self?.evalJS("window.GemiGravity && window.GemiGravity.setDragOver(\(hovering ? "true" : "false"));")
        }
        webView.onFilesDropped = { [weak self] paths in
            guard let self = self, !paths.isEmpty else { return }
            if let data = try? JSONSerialization.data(withJSONObject: paths),
               let jsonStr = String(data: data, encoding: .utf8) {
                self.setExpanded(true, focusWindow: true)
                self.evalJS("window.GemiGravity && window.GemiGravity.addAttachments(\(jsonStr));")
            }
        }

        if let htmlURL = Bundle.main.url(forResource: "pet", withExtension: "html") {
            webView.loadFileURL(htmlURL, allowingReadAccessTo: htmlURL.deletingLastPathComponent())
        } else {
            let fallback = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("web/pet.html")
            webView.loadFileURL(fallback, allowingReadAccessTo: fallback.deletingLastPathComponent())
        }

        panel.contentView = webView
        panel.orderFrontRegardless()
    }

    private func setupSpeechCallbacks() {
        speech.onStateChange = { [weak self] listening in
            self?.evalJS("window.GemiGravity && window.GemiGravity.setMicState(\(listening ? "true" : "false"));")
        }
        speech.onTranscript = { [weak self] text, isFinal in
            guard let self = self else { return }
            let escaped = self.jsEscape(text)
            self.evalJS("window.GemiGravity && window.GemiGravity.setTranscript('\(escaped)', \(isFinal ? "true" : "false"));")
        }
        speech.onError = { [weak self] msg in
            guard let self = self else { return }
            self.evalJS("window.GemiGravity && window.GemiGravity.setMicState(false);")
            self.evalJS("window.GemiGravity && window.GemiGravity.showBubble('\(self.jsEscape(msg))', 4000);")
        }
    }

    // MARK: - WKScriptMessageHandler

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any],
              let action = body["action"] as? String else { return }

        switch action {
        case "openCommandBar":
            setExpanded(true, focusWindow: true)
            let topicsJSON = loadRecentTopicsJSON()
            evalJS("window.GemiGravity && window.GemiGravity.setRecentTopics(\(topicsJSON));")
        case "closeCommandBar":
            speech.stop()
            setExpanded(false, focusWindow: false)
        case "toggleMic":
            speech.toggle()
        case "stopMic":
            speech.stop()
        case "submitCommand":
            if let text = body["text"] as? String {
                handleCommand(text)
            }
        case "setProvider":
            if let rawProv = body["provider"] as? String, let prov = AgentProvider(rawValue: rawProv) {
                setActiveProvider(prov)
            }
        case "executeForTopic":
            if let text = body["text"] as? String {
                let topicId = body["topicId"] as? String ?? ""
                let topicTitle = body["topicTitle"] as? String ?? ""
                let projectId = body["projectId"] as? String ?? ""
                let cwd = body["cwd"] as? String ?? ""
                let attachments = body["attachments"] as? [String] ?? []
                let provStr = body["provider"] as? String ?? activeProvider.rawValue
                let prov = AgentProvider(rawValue: provStr) ?? activeProvider
                executePrompt(text, provider: prov, topicId: topicId, topicTitle: topicTitle, projectId: projectId, cwd: cwd, attachments: attachments)
            }
        case "cancelTopicPicker":
            setExpanded(false, focusWindow: false)
        case "openTopicWindow":
            let topicId = body["topicId"] as? String ?? ""
            let title = body["title"] as? String ?? ""
            let cwd = body["cwd"] as? String ?? ""
            let provStr = body["provider"] as? String ?? activeProvider.rawValue
            let prov = AgentProvider(rawValue: provStr) ?? activeProvider
            openTopic(provider: prov, topicId: topicId, title: title, cwd: cwd)
        case "approvalDecision":
            let reqId = body["requestId"] as? String ?? ""
            let decision = body["decision"] as? String ?? "ask"
            resolveApproval(requestId: reqId, decision: decision)
        default:
            break
        }
    }

    func windowDidResignKey(_ notification: Notification) {
        if isExpanded && !speech.isListening && pendingApprovals.isEmpty {
            evalJS("window.GemiGravity && window.GemiGravity.dismissOverlays();")
        }
    }

    func applicationDidResignActive(_ notification: Notification) {
        if isExpanded && !speech.isListening && pendingApprovals.isEmpty {
            evalJS("window.GemiGravity && window.GemiGravity.dismissOverlays();")
        }
    }

    private func setExpanded(_ expanded: Bool, focusWindow: Bool) {
        let compactW = max(compactSize, 276)
        let compactH = compactSize + 88
        let targetWidth: CGFloat = expanded ? max(324, compactW) : compactW
        let targetHeight: CGFloat = expanded ? max(compactSize + 300, 480) : compactH

        if isExpanded != expanded || abs(panel.frame.width - targetWidth) > 1 || abs(panel.frame.height - targetHeight) > 1 {
            isExpanded = expanded
            var frame = panel.frame
            let midX = frame.midX
            let minY = frame.minY
            frame.size = NSSize(width: targetWidth, height: targetHeight)
            frame.origin.x = midX - targetWidth / 2
            frame.origin.y = minY

            if let screen = NSScreen.main?.visibleFrame {
                if miniMode && !expanded {
                    frame.origin.x = screen.maxX - targetWidth + 16
                } else {
                    frame.origin.x = max(screen.minX + 8, min(screen.maxX - targetWidth - 8, frame.origin.x))
                }
                frame.origin.y = max(screen.minY + 8, min(screen.maxY - targetHeight - 8, frame.origin.y))
            }
            panel.setFrame(frame, display: true, animate: false)
        }

        if focusWindow {
            NSApp.activate(ignoringOtherApps: true)
            panel.makeKeyAndOrderFront(nil)
        }
    }

    // MARK: - Recent Topics + Command Execution

    private func conversationExistsLocally(_ topicId: String) -> Bool {
        let trimmed = topicId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              !trimmed.contains("/"),
              !trimmed.contains("..") else { return false }
        let fm = FileManager.default
        let candidates = [
            "\(homeDir)/.gemini/antigravity/conversations/\(trimmed).db",
            "\(homeDir)/.gemini/antigravity/conversations/\(trimmed).pb",
            "\(homeDir)/.gemini/antigravity/brain/\(trimmed)"
        ]
        return candidates.contains { fm.fileExists(atPath: $0) }
    }

    private func sendMacNotification(title: String, message: String) {
        let escTitle = title.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let escMsg = message.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        proc.arguments = ["-e", "display notification \"\(escMsg)\" with title \"\(escTitle)\""]
        try? proc.run()
    }

    private func openTopic(provider: AgentProvider, topicId: String, title: String, cwd: String) {
        switch provider {
        case .antigravity:
            openTopicInAntigravity(topicId: topicId, title: title, cwd: cwd)
        case .claude:
            openTopicInClaude(topicId: topicId, title: title, cwd: cwd)
        case .chatgpt:
            openTopicInChatGPT(title: title)
        }
    }

    private func openTopicInClaude(topicId: String, title: String, cwd: String) {
        guard let claudePath = resolveExecutable("claude") else {
            setExpanded(false, focusWindow: false)
            sendStateToWeb(state: "error", label: "Claude CLI not found")
            sendMacNotification(title: "GemiGravity Pet", message: "Install Claude Code CLI (`claude`) to resume sessions.")
            return
        }
        var cmdParts: [String] = []
        if !cwd.isEmpty && FileManager.default.fileExists(atPath: cwd) {
            cmdParts.append("cd '\(cwd.replacingOccurrences(of: "'", with: "'\\''"))'")
        }
        if !topicId.isEmpty {
            cmdParts.append("'\(claudePath)' --resume '\(topicId.replacingOccurrences(of: "'", with: "'\\''"))'")
        } else {
            cmdParts.append("'\(claudePath)'")
        }
        let appleCmd = cmdParts.joined(separator: " && ")
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        proc.arguments = ["-e", "tell application \"Terminal\"\nactivate\ndo script \"\(appleCmd)\"\nend tell"]
        try? proc.run()
        setExpanded(false, focusWindow: false)
        sendStateToWeb(state: "happy", label: "Opened Claude Code")
    }

    private func openTopicInChatGPT(title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setString(trimmed, forType: .string)
        }
        let appPaths = ["/Applications/ChatGPT.app", "\(homeDir)/Applications/ChatGPT.app"]
        if let appPath = appPaths.first(where: { FileManager.default.fileExists(atPath: $0) }) {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/open")
            proc.arguments = [appPath]
            try? proc.run()
        } else if let url = URL(string: "https://chatgpt.com") {
            NSWorkspace.shared.open(url)
        }
        setExpanded(false, focusWindow: false)
        sendStateToWeb(state: "happy", label: "Opened ChatGPT")
    }

    private func openTopicInAntigravity(topicId: String, title: String, cwd: String) {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard conversationExistsLocally(topicId) else {
            setExpanded(false, focusWindow: false)
            let label = trimmedTitle.isEmpty ? "Conversation not found" : "Not found: \(String(trimmedTitle.prefix(34)))"
            sendStateToWeb(state: "error", label: label)
            let msg = trimmedTitle.isEmpty
                ? "This conversation no longer exists locally."
                : "Conversation \"\(trimmedTitle)\" was not found locally."
            sendMacNotification(title: "GemiGravity Pet", message: msg)
            return
        }

        if !trimmedTitle.isEmpty {
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setString(trimmedTitle, forType: .string)
        }

        var args = ["-a", "Antigravity IDE"]
        if !cwd.isEmpty && FileManager.default.fileExists(atPath: cwd) {
            args.append(cwd)
        }

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        proc.arguments = args
        do {
            try proc.run()
            proc.waitUntilExit()
            setExpanded(false, focusWindow: false)
            if proc.terminationStatus == 0 {
                if !trimmedTitle.isEmpty {
                    DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.45) { [weak self] in
                        let script = """
                        tell application "Antigravity IDE" to activate
                        delay 0.15
                        tell application "System Events"
                            keystroke "a" using {command down, shift down}
                            delay 0.25
                            keystroke "v" using {command down}
                            delay 0.30
                            key code 36
                        end tell
                        """
                        let osa = Process()
                        osa.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
                        osa.arguments = ["-e", script]
                        osa.standardError = Pipe()
                        var ok = false
                        do {
                            try osa.run()
                            osa.waitUntilExit()
                            ok = (osa.terminationStatus == 0)
                        } catch {
                            ok = false
                        }
                        DispatchQueue.main.async {
                            let lbl = ok ? "Opened in IDE drawer" : "Opened IDE · press ⌘⇧A + ⌘V"
                            self?.sendStateToWeb(state: "happy", label: lbl)
                        }
                    }
                } else {
                    sendStateToWeb(state: "happy", label: "Opened Antigravity IDE")
                }
            } else {
                sendStateToWeb(state: "error", label: "Antigravity IDE not found")
                sendMacNotification(title: "GemiGravity Pet", message: "Could not open Antigravity IDE.")
            }
        } catch {
            setExpanded(false, focusWindow: false)
            sendStateToWeb(state: "error", label: "Failed to open IDE")
            sendMacNotification(title: "GemiGravity Pet", message: "Could not launch Antigravity IDE.")
        }
    }

    private func loadRecentTopicsJSON() -> String {
        let path = "\(homeDir)/.gemini/config/gemigravity_recent_topics.json"
        if let data = FileManager.default.contents(atPath: path),
           let str = String(data: data, encoding: .utf8),
           !str.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return str
        }
        return "[]"
    }

    private func handleCommand(_ rawText: String) {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()

        // Local instant pet commands bypass topic selection
        switch lower {
        case "/sleep", "dormir", "sleep":
            setExpanded(false, focusWindow: false)
            sendStateToWeb(state: "sleeping", label: "Zzz...")
            return
        case "/happy", "comemorar", "happy":
            setExpanded(false, focusWindow: false)
            sendStateToWeb(state: "happy", label: "Done")
            return
        case "/think", "pensar", "think":
            setExpanded(false, focusWindow: false)
            sendStateToWeb(state: "thinking", label: "Thinking...")
            return
        case "/work", "trabalhar", "work":
            setExpanded(false, focusWindow: false)
            sendStateToWeb(state: "working", label: "Working...")
            return
        case "/plan", "planejar", "plan":
            setExpanded(false, focusWindow: false)
            sendStateToWeb(state: "planning", label: "Writing plan...")
            return
        case "/swarm", "subagentes", "swarm":
            setExpanded(false, focusWindow: false)
            sendStateToWeb(state: "swarm", label: "Commanding subagents...")
            return
        case "/search", "pesquisar", "search":
            setExpanded(false, focusWindow: false)
            sendStateToWeb(state: "searching", label: "Searching the web...")
            return
        case "/approval", "autorizar", "approval":
            showApprovalPrompt(requestId: "demo-\(UUID().uuidString)", tool: "run_command", detail: "npm run deploy --prod", completion: nil)
            return
        case "/error", "erro", "error":
            setExpanded(false, focusWindow: false)
            sendStateToWeb(state: "error", label: "Oops!")
            return
        case "/idle", "acordar", "idle":
            setExpanded(false, focusWindow: false)
            sendStateToWeb(state: "idle", label: "Ready")
            return
        case "/mini", "mini":
            setExpanded(false, focusWindow: false)
            toggleMiniMode()
            return
        case "/dnd", "dnd":
            setExpanded(false, focusWindow: false)
            toggleDND()
            return
        default:
            break
        }

        // Show the 2 most recent active topics before executing
        let topicsJSON = loadRecentTopicsJSON()
        setExpanded(true, focusWindow: true)
        evalJS("window.GemiGravity && window.GemiGravity.showTopicPicker(\(topicsJSON), '\(jsEscape(trimmed))');")
    }

    private func executePrompt(_ prompt: String, provider: AgentProvider? = nil, topicId: String, topicTitle: String, projectId: String, cwd: String, attachments: [String] = []) {
        let targetProvider = provider ?? activeProvider
        applySkin(targetProvider.rawValue)
        let targetLabel = topicTitle.isEmpty ? "\(targetProvider.displayName)..." : topicTitle
        sendStateToWeb(state: "thinking", label: targetLabel)

        let fullPrompt: String
        if attachments.isEmpty {
            fullPrompt = prompt
        } else {
            let list = attachments.map { "- \($0)" }.joined(separator: "\n")
            fullPrompt = "[Attached files]:\n\(list)\n\n\(prompt)"
        }

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let output: String?
            switch targetProvider {
            case .antigravity:
                output = self?.runAgyPrompt(fullPrompt, topicId: topicId, projectId: projectId, cwd: cwd, attachments: attachments)
            case .claude:
                output = self?.runClaudePrompt(fullPrompt, topicId: topicId, cwd: cwd)
            case .chatgpt:
                output = self?.runChatGPTPrompt(fullPrompt, cwd: cwd)
            }
            DispatchQueue.main.async {
                guard let self = self else { return }
                if let text = output, !text.isEmpty {
                    let rawSubject = !topicTitle.isEmpty ? topicTitle : prompt
                    let shortTask = rawSubject.count > 44 ? String(rawSubject.prefix(44)) + "…" : rawSubject
                    self.lastReplyText = text
                    self.setExpanded(true, focusWindow: false)
                    self.sendStateToWeb(state: "happy", label: "\(self.userName), finished: \(shortTask)")
                    self.evalJS("window.GemiGravity && window.GemiGravity.showReply('\(self.jsEscape(text))');")
                } else {
                    self.sendStateToWeb(state: "error", label: "\(self.userName), error calling \(targetProvider.displayName)")
                }
            }
        }
    }

    private func resolveExecutable(_ name: String) -> String? {
        let candidates = [
            "\(homeDir)/.local/bin/\(name)",
            "\(homeDir)/.npm-global/bin/\(name)",
            "/opt/homebrew/bin/\(name)",
            "/usr/local/bin/\(name)",
            "/usr/bin/\(name)"
        ]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    private func resolveAgyPath() -> String? {
        return resolveExecutable("agy")
    }

    private func runCLI(_ executable: String, args: [String], cwd: String) -> (Int32, String, String) {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: executable)
        proc.arguments = args
        if !cwd.isEmpty && FileManager.default.fileExists(atPath: cwd) {
            proc.currentDirectoryURL = URL(fileURLWithPath: cwd)
        }
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = "\(homeDir)/.local/bin:\(homeDir)/.npm-global/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
        proc.environment = env

        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = errPipe
        do {
            try proc.run()
            proc.waitUntilExit()
            let outStr = String(data: outPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let errStr = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return (proc.terminationStatus, outStr, errStr)
        } catch {
            return (1, "", error.localizedDescription)
        }
    }

    private func runClaudePrompt(_ prompt: String, topicId: String, cwd: String) -> String? {
        guard let claudePath = resolveExecutable("claude") else {
            return "Claude Code CLI (`claude`) not found. Install it or switch provider in the menu bar."
        }
        if !topicId.isEmpty {
            let (code, out, _) = runCLI(claudePath, args: ["--resume", topicId, "-p", prompt], cwd: cwd)
            if code == 0 && !out.isEmpty { return out }
        }
        let (_, out, err) = runCLI(claudePath, args: ["-p", prompt], cwd: cwd)
        return !out.isEmpty ? out : (err.isEmpty ? nil : err)
    }

    private func openAIKey() -> String? {
        if let saved = KeychainStore.load(account: "openai_api_key"), !saved.isEmpty {
            return saved
        }
        if let envKey = ProcessInfo.processInfo.environment["OPENAI_API_KEY"], !envKey.isEmpty {
            return envKey
        }
        return nil
    }

    private func runChatGPTPrompt(_ prompt: String, cwd: String) -> String? {
        // 1) Prefer OpenAI Codex CLI if installed
        if let codexPath = resolveExecutable("codex") {
            let (code, out, err) = runCLI(codexPath, args: ["exec", prompt], cwd: cwd)
            if code == 0 && !out.isEmpty { return out }
            if !out.isEmpty { return out }
            if openAIKey() == nil { return err.isEmpty ? "Codex CLI returned no output." : err }
        }

        // 2) Fallback to direct OpenAI Responses API using Keychain / env OPENAI_API_KEY
        guard let apiKey = openAIKey() else {
            return "ChatGPT not configured. Set your OpenAI API Key in Menu Bar → Provider & Skin → Set ChatGPT API Key, or install OpenAI Codex CLI."
        }
        guard let url = URL(string: "https://api.openai.com/v1/responses") else { return nil }
        var req = URLRequest(url: url, timeoutInterval: 45)
        req.httpMethod = "POST"
        req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let model = UserDefaults.standard.string(forKey: "GemiGravityChatGPTModel") ?? "gpt-4.1-mini"
        let bodyObj: [String: Any] = ["model": model, "input": prompt]
        req.httpBody = try? JSONSerialization.data(withJSONObject: bodyObj)

        let sem = DispatchSemaphore(value: 0)
        var reply: String?
        URLSession.shared.dataTask(with: req) { data, _, err in
            defer { sem.signal() }
            if let err = err {
                reply = "ChatGPT request failed: \(err.localizedDescription)"
                return
            }
            guard let data = data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                reply = "Invalid response from OpenAI API."
                return
            }
            if let errObj = json["error"] as? [String: Any], let msg = errObj["message"] as? String {
                reply = "OpenAI API error: \(msg)"
                return
            }
            if let direct = json["output_text"] as? String, !direct.isEmpty {
                reply = direct
                return
            }
            if let outputArr = json["output"] as? [[String: Any]] {
                var chunks: [String] = []
                for item in outputArr {
                    if let content = item["content"] as? [[String: Any]] {
                        for c in content {
                            if let t = c["text"] as? String { chunks.append(t) }
                        }
                    }
                }
                if !chunks.isEmpty { reply = chunks.joined(separator: "\n") }
            }
        }.resume()
        _ = sem.wait(timeout: .now() + 48)
        return reply
    }

    private func runAgyPrompt(_ prompt: String, topicId: String, projectId: String, cwd: String, attachments: [String] = []) -> String? {
        guard let agyPath = resolveAgyPath() else {
            return "agy CLI not found in PATH (~/.local/bin/agy)."
        }

        func invoke(args: [String]) -> (Int32, String, String) {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: agyPath)
            proc.arguments = args
            if !cwd.isEmpty && FileManager.default.fileExists(atPath: cwd) {
                proc.currentDirectoryURL = URL(fileURLWithPath: cwd)
            }
            var env = ProcessInfo.processInfo.environment
            env["PATH"] = "\(homeDir)/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
            proc.environment = env

            let outPipe = Pipe()
            let errPipe = Pipe()
            proc.standardOutput = outPipe
            proc.standardError = errPipe

            do {
                try proc.run()
                proc.waitUntilExit()
                let outStr = String(data: outPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let errStr = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                return (proc.terminationStatus, outStr, errStr)
            } catch {
                return (1, "", error.localizedDescription)
            }
        }

        var baseArgs: [String] = ["--mode", "auto"]
        if !projectId.isEmpty && projectId != "outside-of-project" {
            baseArgs += ["--project", projectId]
        }

        var dirsToAdd: [String] = []
        if !cwd.isEmpty && FileManager.default.fileExists(atPath: cwd) {
            dirsToAdd.append(cwd)
        }
        for path in attachments {
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: path, isDirectory: &isDir) {
                let dir = isDir.boolValue ? path : URL(fileURLWithPath: path).deletingLastPathComponent().path
                if !dirsToAdd.contains(dir) {
                    dirsToAdd.append(dir)
                }
            }
        }
        for dir in dirsToAdd {
            baseArgs += ["--add-dir", dir]
        }

        // First try resuming the exact conversation if selected
        if !topicId.isEmpty {
            let (code, out, _) = invoke(args: baseArgs + ["--conversation", topicId, "-p", prompt])
            if code == 0 && !out.isEmpty {
                return out
            }
        }

        // Fallback: run directly in the selected project/workspace
        let (_, out, err) = invoke(args: baseArgs + ["-p", prompt])
        return !out.isEmpty ? out : (err.isEmpty ? nil : err)
    }

    // MARK: - Status Bar & Menu

    private func setupStatusBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        refreshStatusBarAppearance()
    }

    private func refreshStatusBarAppearance() {
        if let button = statusItem?.button {
            let symbolName = availableUpdate != nil ? "arrow.down.circle.fill" : "sparkles"
            if let img = NSImage(systemSymbolName: symbolName, accessibilityDescription: "GemiGravity Pet") {
                img.isTemplate = true
                button.image = img
                button.title = ""
            } else {
                button.title = availableUpdate != nil ? "⬇" : "✦"
            }
            button.toolTip = availableUpdate != nil
                ? "GemiGravity Pet — Update available (\(availableUpdate!.label))"
                : "GemiGravity Pet v\(currentAppVersion)"
        }
        statusItem?.menu = buildMenu()
    }

    private func buildMenu() -> NSMenu {
        let menu = NSMenu()
        let titleItem = NSMenuItem(title: "GemiGravity Pet v\(currentAppVersion)", action: nil, keyEquivalent: "")
        titleItem.isEnabled = false
        menu.addItem(titleItem)

        if isInstallingUpdate {
            let updatingItem = NSMenuItem(title: "Updating GemiGravity Pet...", action: nil, keyEquivalent: "")
            updatingItem.isEnabled = false
            menu.addItem(updatingItem)
            menu.addItem(.separator())
        } else if let upd = availableUpdate {
            let updItem = NSMenuItem(title: "⬇ Update Available (\(upd.label)) — Install Now", action: #selector(installUpdateFromMenu), keyEquivalent: "u")
            updItem.target = self
            menu.addItem(updItem)
            menu.addItem(.separator())
        }

        let openCmd = NSMenuItem(title: "Open Command Bar", action: #selector(openCommandFromMenu), keyEquivalent: "k")
        openCmd.target = self
        menu.addItem(openCmd)

        let mobileTitle = mobileServer.isRunning ? "Phone Connected (Show QR Code)" : "Connect Phone (QR Code)"
        let mobileItem = NSMenuItem(title: mobileTitle, action: #selector(openMobileQR), keyEquivalent: "r")
        mobileItem.target = self
        mobileItem.state = mobileServer.isRunning ? .on : .off
        menu.addItem(mobileItem)
        menu.addItem(.separator())

        let providerMenu = NSMenu()
        for prov in AgentProvider.allCases {
            let item = NSMenuItem(title: prov.displayName, action: #selector(selectProviderFromMenu(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = prov.rawValue
            item.state = activeProvider == prov ? .on : .off
            providerMenu.addItem(item)
        }
        providerMenu.addItem(.separator())
        let autoSkinItem = NSMenuItem(title: "Auto-Switch Skin on Activity", action: #selector(toggleAutoSkin), keyEquivalent: "")
        autoSkinItem.target = self
        autoSkinItem.state = autoSkinEnabled ? .on : .off
        providerMenu.addItem(autoSkinItem)

        let hasKey = openAIKey() != nil
        let keyItem = NSMenuItem(title: hasKey ? "ChatGPT API Key (Saved)..." : "Set ChatGPT API Key...", action: #selector(configureChatGPTKey), keyEquivalent: "")
        keyItem.target = self
        providerMenu.addItem(keyItem)

        let providerItem = NSMenuItem(title: "Provider & Skin (\(activeProvider.displayName))", action: nil, keyEquivalent: "")
        providerItem.submenu = providerMenu
        menu.addItem(providerItem)

        let statesMenu = NSMenu()
        for (title, state, label) in [
            ("Idle", "idle", ""),
            ("Thinking (Hammer)", "thinking", "Thinking..."),
            ("Working", "working", "run_command"),
            ("Planning", "planning", "Writing plan..."),
            ("Subagents (Swarm)", "swarm", "Commanding subagents..."),
            ("Searching Web", "searching", "Searching the web..."),
            ("Needs Approval", "approval", "\(userName), I need your approval!"),
            ("Happy", "happy", "\(userName), task completed!"),
            ("Error", "error", "Tool error"),
            ("Sleeping", "sleeping", "")
        ] {
            let item = NSMenuItem(title: title, action: #selector(previewState(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = [state, label]
            statesMenu.addItem(item)
        }
        let statesItem = NSMenuItem(title: "Preview State", action: nil, keyEquivalent: "")
        statesItem.submenu = statesMenu
        menu.addItem(statesItem)

        let sizeMenu = NSMenu()
        for (title, sz) in [("Small", 160.0), ("Medium", 196.0), ("Large", 235.0)] {
            let item = NSMenuItem(title: title, action: #selector(changeSize(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = NSNumber(value: sz)
            item.state = abs(compactSize - CGFloat(sz)) < 1 ? .on : .off
            sizeMenu.addItem(item)
        }
        let sizeItem = NSMenuItem(title: "Size", action: nil, keyEquivalent: "")
        sizeItem.submenu = sizeMenu
        menu.addItem(sizeItem)

        let miniItem = NSMenuItem(title: "Mini Mode (Edge Peek)", action: #selector(toggleMiniMode), keyEquivalent: "m")
        miniItem.target = self
        miniItem.state = miniMode ? .on : .off
        menu.addItem(miniItem)

        let approvalsItem = NSMenuItem(title: "Pet Approvals", action: #selector(togglePetApprovals), keyEquivalent: "a")
        approvalsItem.target = self
        approvalsItem.state = petApprovalsEnabled ? .on : .off
        menu.addItem(approvalsItem)

        let dndItem = NSMenuItem(title: "Do Not Disturb", action: #selector(toggleDND), keyEquivalent: "d")
        dndItem.target = self
        dndItem.state = dndEnabled ? .on : .off
        menu.addItem(dndItem)

        menu.addItem(.separator())
        let checkTitle = isCheckingUpdate ? "Checking for Updates..." : "Check for Updates..."
        let checkItem = NSMenuItem(title: checkTitle, action: #selector(checkUpdatesFromMenu), keyEquivalent: "")
        checkItem.target = self
        checkItem.isEnabled = !isCheckingUpdate && !isInstallingUpdate
        menu.addItem(checkItem)

        let quitItem = NSMenuItem(title: "Quit GemiGravity", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
        return menu
    }

    private func setupPetDragMonitor() {
        mouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]) { [weak self] event in
            guard let self = self, event.window === self.panel else { return event }

            switch event.type {
            case .leftMouseDown:
                if event.locationInWindow.y <= self.webView.petAreaHeight {
                    self.dragStartScreen = NSEvent.mouseLocation
                    self.windowStartOrigin = self.panel.frame.origin
                    self.didDragPet = false
                } else {
                    self.dragStartScreen = nil
                    self.windowStartOrigin = nil
                }
                return event

            case .leftMouseDragged:
                guard let start = self.dragStartScreen, let origin = self.windowStartOrigin else {
                    return event
                }
                let current = NSEvent.mouseLocation
                let dx = current.x - start.x
                let dy = current.y - start.y
                if self.didDragPet || hypot(dx, dy) > 4 {
                    self.didDragPet = true
                    self.panel.setFrameOrigin(NSPoint(x: origin.x + dx, y: origin.y + dy))
                    return nil
                }
                return event

            case .leftMouseUp:
                let wasDrag = self.didDragPet
                self.dragStartScreen = nil
                self.windowStartOrigin = nil
                self.didDragPet = false
                return wasDrag ? nil : event

            default:
                return event
            }
        }
    }

    private func setupEyeTracking() {
        eyeTimer = Timer.scheduledTimer(withTimeInterval: 0.10, repeats: true) { [weak self] _ in
            guard let self = self, let win = self.panel, self.currentStateName != "sleeping" else { return }
            let mouse = NSEvent.mouseLocation
            // Pet sits near bottom-center of panel
            let center = NSPoint(x: win.frame.midX, y: win.frame.minY + 80)
            let dx = max(-1.0, min(1.0, (mouse.x - center.x) / 360.0))
            let dy = max(-1.0, min(1.0, (center.y - mouse.y) / 360.0))
            guard abs(dx - self.lastEyeDx) > 0.015 || abs(dy - self.lastEyeDy) > 0.015 else { return }
            self.lastEyeDx = dx
            self.lastEyeDy = dy
            self.evalJS(String(format: "window.GemiGravity && window.GemiGravity.lookAt(%.2f, %.2f);", dx, dy))
        }
    }

    private func setupHTTPServer() {
        server = LocalHTTPServer(port: 23334)
        server.onStateEvent = { [weak self] state, label, provider in
            guard let self = self, !self.dndEnabled else { return }
            if let prov = provider, !prov.isEmpty, self.autoSkinEnabled {
                self.applySkin(prov)
            }
            self.sendStateToWeb(state: state, label: label)
        }
        server.onPermissionRequest = { [weak self] reqId, tool, detail, provider, completion in
            guard let self = self, !self.dndEnabled, self.petApprovalsEnabled else {
                completion("ask")
                return
            }
            if let prov = provider, !prov.isEmpty, self.autoSkinEnabled {
                self.applySkin(prov)
            }
            self.showApprovalPrompt(requestId: reqId, tool: tool, detail: detail, completion: completion)
        }
        server.start()

        mobileServer.onGetStatus = { [weak self] in
            guard let self = self else { return "{}" }
            let topicsData = self.loadRecentTopicsJSON().data(using: .utf8) ?? Data("[]".utf8)
            let topicsObj = (try? JSONSerialization.jsonObject(with: topicsData)) ?? []
            var payload: [String: Any] = [
                "state": self.currentStateName,
                "label": self.currentStateLabel,
                "provider": self.activeProvider.rawValue,
                "skin": self.activeSkin,
                "appVersion": self.currentAppVersion,
                "userName": self.userName,
                "topics": topicsObj,
                "lastReply": self.lastReplyText
            ]
            if let upd = self.availableUpdate {
                payload["availableUpdate"] = upd.label
            }
            if let meta = self.activeApprovalMeta {
                payload["pendingApproval"] = meta
            }
            if let data = try? JSONSerialization.data(withJSONObject: payload),
               let str = String(data: data, encoding: .utf8) {
                return str
            }
            return "{}"
        }
        mobileServer.onCommand = { [weak self] text, topicId, topicTitle, projectId, cwd in
            guard let self = self else { return }
            let lower = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if lower.hasPrefix("/") {
                self.handleCommand(text)
            } else {
                self.executePrompt(text, topicId: topicId, topicTitle: topicTitle, projectId: projectId, cwd: cwd, attachments: [])
            }
        }
        mobileServer.onApproval = { [weak self] reqId, decision in
            self?.resolveApproval(requestId: reqId, decision: decision)
        }
        mobileServer.onTriggerUpdate = { [weak self] in
            self?.installUpdateFromMenu()
        }
    }

    private func makeQRImage(for string: String) -> NSImage? {
        guard let data = string.data(using: .utf8),
              let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(data, forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let ciImg = filter.outputImage else { return nil }
        let scaled = ciImg.transformed(by: CGAffineTransform(scaleX: 8, y: 8))
        let rep = NSCIImageRep(ciImage: scaled)
        let img = NSImage(size: rep.size)
        img.addRepresentation(rep)
        return img
    }

    @objc private func openMobileQR() {
        if !mobileServer.isRunning {
            mobileServer.start()
            statusItem.menu = buildMenu()
        }
        let ips = MobileRemoteServer.detectIPs()
        let host = ips.lan ?? ips.tailscale ?? "127.0.0.1"
        let url = "http://\(host):\(mobileServer.port)/mobile?token=\(mobileServer.token)"
        let tsURL = ips.tailscale.map { "http://\($0):\(mobileServer.port)/mobile?token=\(mobileServer.token)" }

        qrWindow?.close()
        let win = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: tsURL != nil ? 415 : 385),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        win.title = "Connect Phone — GemiGravity"
        win.level = .floating
        win.center()

        let content = NSView(frame: win.contentView!.bounds)
        let titleLbl = NSTextField(labelWithString: "Scan with your phone camera")
        titleLbl.font = .boldSystemFont(ofSize: 14)
        titleLbl.alignment = .center
        titleLbl.frame = NSRect(x: 16, y: content.bounds.height - 36, width: 288, height: 22)
        content.addSubview(titleLbl)

        let qrView = NSImageView(frame: NSRect(x: 60, y: content.bounds.height - 246, width: 200, height: 200))
        qrView.imageScaling = .scaleProportionallyUpOrDown
        qrView.image = makeQRImage(for: url)
        content.addSubview(qrView)

        let pinLbl = NSTextField(labelWithString: "PIN: \(mobileServer.token)")
        pinLbl.font = .monospacedDigitSystemFont(ofSize: 20, weight: .bold)
        pinLbl.alignment = .center
        pinLbl.isSelectable = true
        pinLbl.frame = NSRect(x: 16, y: content.bounds.height - 274, width: 288, height: 26)
        content.addSubview(pinLbl)

        let urlField = NSTextField(labelWithString: url)
        urlField.font = .monospacedSystemFont(ofSize: 10, weight: .regular)
        urlField.textColor = .secondaryLabelColor
        urlField.alignment = .center
        urlField.isSelectable = true
        urlField.lineBreakMode = .byTruncatingMiddle
        urlField.frame = NSRect(x: 16, y: content.bounds.height - 296, width: 288, height: 18)
        content.addSubview(urlField)

        let btnY: CGFloat = 20
        if let ts = tsURL {
            let tsLbl = NSTextField(labelWithString: "Tailscale: \(ts)")
            tsLbl.font = .monospacedSystemFont(ofSize: 9.5, weight: .regular)
            tsLbl.textColor = .secondaryLabelColor
            tsLbl.alignment = .center
            tsLbl.isSelectable = true
            tsLbl.lineBreakMode = .byTruncatingMiddle
            tsLbl.frame = NSRect(x: 16, y: content.bounds.height - 318, width: 288, height: 18)
            content.addSubview(tsLbl)
        }

        let copyBtn = NSButton(title: "Copy Link", target: self, action: #selector(copyMobileURL(_:)))
        copyBtn.bezelStyle = .rounded
        copyBtn.frame = NSRect(x: 24, y: btnY, width: 128, height: 32)
        copyBtn.identifier = NSUserInterfaceItemIdentifier(url)
        content.addSubview(copyBtn)

        let stopBtn = NSButton(title: "Disable Remote", target: self, action: #selector(stopMobileRemote))
        stopBtn.bezelStyle = .rounded
        stopBtn.frame = NSRect(x: 168, y: btnY, width: 128, height: 32)
        content.addSubview(stopBtn)

        win.contentView = content
        qrWindow = win
        NSApp.activate(ignoringOtherApps: true)
        win.makeKeyAndOrderFront(nil)
    }

    @objc private func copyMobileURL(_ sender: NSButton) {
        if let url = sender.identifier?.rawValue {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(url, forType: .string)
            sender.title = "Copied!"
        }
    }

    @objc private func stopMobileRemote() {
        mobileServer.stop()
        qrWindow?.close()
        qrWindow = nil
        statusItem.menu = buildMenu()
    }

    private func showApprovalPrompt(requestId: String, tool: String, detail: String, completion: ((String) -> Void)?) {
        activeApprovalMeta = ["requestId": requestId, "tool": tool, "detail": detail]
        if let completion = completion {
            pendingApprovals[requestId] = completion
            let timer = Timer.scheduledTimer(withTimeInterval: 24.0, repeats: false) { [weak self] _ in
                self?.resolveApproval(requestId: requestId, decision: "ask")
            }
            approvalTimers[requestId] = timer
        }
        setExpanded(true, focusWindow: true)
        sendStateToWeb(state: "approval", label: "\(userName), I need your approval!")
        evalJS("window.GemiGravity && window.GemiGravity.showApproval('\(jsEscape(requestId))', '\(jsEscape(tool))', '\(jsEscape(detail))', '\(jsEscape(userName))');")
    }

    private func resolveApproval(requestId: String, decision: String) {
        if activeApprovalMeta?["requestId"] == requestId {
            activeApprovalMeta = nil
        }
        approvalTimers.removeValue(forKey: requestId)?.invalidate()
        if let completion = pendingApprovals.removeValue(forKey: requestId) {
            completion(decision)
        }
        evalJS("window.GemiGravity && window.GemiGravity.hideApproval();")
        setExpanded(false, focusWindow: false)
        if decision == "allow" {
            sendStateToWeb(state: "working", label: "Allowed!")
        } else if decision == "deny" {
            sendStateToWeb(state: "idle", label: "Denied")
        } else {
            sendStateToWeb(state: "idle", label: nil)
        }
    }

    private func evalJS(_ js: String) {
        webView.evaluateJavaScript(js, completionHandler: nil)
    }

    private func jsEscape(_ str: String) -> String {
        return str
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "'", with: "\\'")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\r", with: "")
    }

    private func sendStateToWeb(state: String, label: String?) {
        currentStateName = state
        currentStateLabel = label ?? state
        let escapedState = jsEscape(state)
        let escapedLabel = jsEscape((label ?? "").replacingOccurrences(of: "\n", with: " "))
        evalJS("window.GemiGravity && window.GemiGravity.setState('\(escapedState)', '\(escapedLabel)');")

        watchdogTimer?.invalidate()
        if ["thinking", "working", "planning", "swarm", "searching"].contains(state) {
            watchdogTimer = Timer.scheduledTimer(withTimeInterval: 90.0, repeats: false) { [weak self] _ in
                self?.sendStateToWeb(state: "idle", label: nil)
            }
        }
    }

    @objc private func openCommandFromMenu() {
        evalJS("window.GemiGravity && window.GemiGravity.setCommandBarOpen(true);")
    }

    @objc private func previewState(_ sender: NSMenuItem) {
        guard let pair = sender.representedObject as? [String], pair.count == 2 else { return }
        if pair[0] == "approval" {
            showApprovalPrompt(requestId: "demo-\(UUID().uuidString)", tool: "run_command", detail: "npm run deploy --prod", completion: nil)
            return
        }
        sendStateToWeb(state: pair[0], label: pair[1])
    }

    @objc private func changeSize(_ sender: NSMenuItem) {
        guard let num = sender.representedObject as? NSNumber else { return }
        compactSize = CGFloat(num.doubleValue)
        webView.petAreaHeight = compactSize * 0.8
        evalJS("window.GemiGravity && window.GemiGravity.setScale(\(Int(compactSize)));")
        setExpanded(isExpanded, focusWindow: false)
        statusItem.menu = buildMenu()
    }

    @objc private func toggleMiniMode() {
        miniMode.toggle()
        if miniMode {
            if isExpanded {
                evalJS("window.GemiGravity && window.GemiGravity.dismissOverlays();")
            }
            preMiniOrigin = panel.frame.origin
            if let screen = NSScreen.main?.visibleFrame {
                var frame = panel.frame
                frame.origin.x = screen.maxX - frame.width + 16
                panel.setFrame(frame, display: true, animate: true)
            }
        } else if let screen = NSScreen.main?.visibleFrame {
            var frame = panel.frame
            let restoredX = preMiniOrigin?.x ?? (screen.maxX - frame.width - 24)
            frame.origin.x = max(screen.minX + 12, min(screen.maxX - frame.width - 24, restoredX))
            panel.setFrame(frame, display: true, animate: true)
            preMiniOrigin = nil
        }
        evalJS("window.GemiGravity && window.GemiGravity.setMiniMode(\(miniMode ? "true" : "false"));")
        statusItem.menu = buildMenu()
    }

    private func applySkin(_ skin: String) {
        let valid = ["antigravity", "claude", "chatgpt"].contains(skin) ? skin : "antigravity"
        activeSkin = valid
        evalJS("window.GemiGravity && window.GemiGravity.setSkin('\(valid)');")
    }

    private func setActiveProvider(_ provider: AgentProvider) {
        activeProvider = provider
        activeSkin = provider.rawValue
        UserDefaults.standard.set(provider.rawValue, forKey: "GemiGravityProvider")
        evalJS("window.GemiGravity && window.GemiGravity.setProvider('\(provider.rawValue)', false);")
        refreshStatusBarAppearance()
    }

    @objc private func selectProviderFromMenu(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let prov = AgentProvider(rawValue: raw) else { return }
        setActiveProvider(prov)
        sendStateToWeb(state: "idle", label: "\(prov.displayName) skin")
    }

    @objc private func toggleAutoSkin() {
        autoSkinEnabled.toggle()
        UserDefaults.standard.set(autoSkinEnabled, forKey: "GemiGravityAutoSkin")
        refreshStatusBarAppearance()
    }

    @objc private func configureChatGPTKey() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "OpenAI API Key (ChatGPT)"
        alert.informativeText = "Stored securely in your macOS Keychain. Leave empty and click Save to remove."
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")

        let input = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 320, height: 24))
        input.placeholderString = "sk-..."
        input.stringValue = KeychainStore.load(account: "openai_api_key") ?? ""
        alert.accessoryView = input

        if alert.runModal() == .alertFirstButtonReturn {
            let key = input.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            KeychainStore.save(key, account: "openai_api_key")
            refreshStatusBarAppearance()
            sendStateToWeb(state: "happy", label: key.isEmpty ? "API key removed" : "ChatGPT key saved")
        }
    }

    @objc private func togglePetApprovals() {
        petApprovalsEnabled.toggle()
        statusItem.menu = buildMenu()
    }

    @objc private func toggleDND() {
        dndEnabled.toggle()
        statusItem.menu = buildMenu()
    }

    // MARK: - Auto-Updater (GitHub Releases + Main Branch)

    private func setupAutoUpdater() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 5.0) { [weak self] in
            self?.checkForUpdates(silent: true)
        }
        updateTimer = Timer.scheduledTimer(withTimeInterval: 4 * 3600, repeats: true) { [weak self] _ in
            self?.checkForUpdates(silent: true)
        }
    }

    @objc private func checkUpdatesFromMenu() {
        checkForUpdates(silent: false)
    }

    private func isVersionNewer(_ remote: String, than local: String) -> Bool {
        let clean: (String) -> [Int] = { v in
            v.trimmingCharacters(in: CharacterSet(charactersIn: "vV "))
                .split(separator: ".")
                .map { Int($0.filter(\.isNumber)) ?? 0 }
        }
        let r = clean(remote)
        let l = clean(local)
        let n = max(r.count, l.count)
        for i in 0..<n {
            let rv = i < r.count ? r[i] : 0
            let lv = i < l.count ? l[i] : 0
            if rv != lv { return rv > lv }
        }
        return false
    }

    private func fetchGitHubJSON(_ urlString: String) -> [String: Any]? {
        guard let url = URL(string: urlString) else { return nil }
        var req = URLRequest(url: url, timeoutInterval: 10)
        req.setValue("GemiGravityPet/\(currentAppVersion)", forHTTPHeaderField: "User-Agent")
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let sem = DispatchSemaphore(value: 0)
        var result: [String: Any]?
        URLSession.shared.dataTask(with: req) { data, resp, _ in
            defer { sem.signal() }
            guard let http = resp as? HTTPURLResponse, http.statusCode == 200,
                  let data = data,
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
            result = obj
        }.resume()
        _ = sem.wait(timeout: .now() + 12)
        return result
    }

    private func fetchRemoteText(_ urlString: String) -> String? {
        guard let url = URL(string: urlString) else { return nil }
        var req = URLRequest(url: url, timeoutInterval: 10)
        req.setValue("GemiGravityPet/\(currentAppVersion)", forHTTPHeaderField: "User-Agent")
        req.cachePolicy = .reloadIgnoringLocalCacheData
        let sem = DispatchSemaphore(value: 0)
        var result: String?
        URLSession.shared.dataTask(with: req) { data, resp, _ in
            defer { sem.signal() }
            guard let http = resp as? HTTPURLResponse, http.statusCode == 200,
                  let data = data,
                  let str = String(data: data, encoding: .utf8) else { return }
            result = str.trimmingCharacters(in: .whitespacesAndNewlines)
        }.resume()
        _ = sem.wait(timeout: .now() + 12)
        return result
    }

    private func formatVersionLabel(_ raw: String) -> String {
        let cleaned = raw.trimmingCharacters(in: CharacterSet(charactersIn: "vV \n\r\t"))
        return cleaned.isEmpty ? raw : "v\(cleaned)"
    }

    private func checkForUpdates(silent: Bool) {
        guard !isCheckingUpdate, !isInstallingUpdate else { return }
        isCheckingUpdate = true
        refreshStatusBarAppearance()

        let repo = updateRepo
        let localVersion = currentAppVersion

        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let self = self else { return }
            var found: AvailableUpdate?

            if let rel = self.fetchGitHubJSON("https://api.github.com/repos/\(repo)/releases/latest"),
               let tag = rel["tag_name"] as? String,
               self.isVersionNewer(tag, than: localVersion) {
                var zipURL: String?
                if let assets = rel["assets"] as? [[String: Any]] {
                    for asset in assets {
                        let name = (asset["name"] as? String ?? "").lowercased()
                        if (name.contains("mac") || name.contains("darwin") || name.contains("gemigravitypet")) && name.hasSuffix(".zip"),
                           let dl = asset["browser_download_url"] as? String {
                            zipURL = dl
                            break
                        }
                    }
                }
                let tar = (rel["tarball_url"] as? String) ?? "https://codeload.github.com/\(repo)/tar.gz/refs/tags/\(tag)"
                found = AvailableUpdate(label: self.formatVersionLabel(tag), zipAssetURL: zipURL, tarballURL: tar, commitSHA: nil)
            }

            if found == nil,
               let remoteVersion = self.fetchRemoteText("https://raw.githubusercontent.com/\(repo)/main/VERSION"),
               self.isVersionNewer(remoteVersion, than: localVersion) {
                var shortSHA: String?
                if let commit = self.fetchGitHubJSON("https://api.github.com/repos/\(repo)/commits/main"),
                   let fullSHA = commit["sha"] as? String {
                    shortSHA = String(fullSHA.prefix(7))
                }
                found = AvailableUpdate(
                    label: self.formatVersionLabel(remoteVersion),
                    zipAssetURL: nil,
                    tarballURL: "https://codeload.github.com/\(repo)/tar.gz/refs/heads/main",
                    commitSHA: shortSHA
                )
            }

            DispatchQueue.main.async {
                self.isCheckingUpdate = false
                self.availableUpdate = found
                self.refreshStatusBarAppearance()

                if let upd = found {
                    if self.notifiedUpdateLabel != upd.label {
                        self.notifiedUpdateLabel = upd.label
                        self.sendMacNotification(
                            title: "GemiGravity Pet Update",
                            message: "Update \(upd.label) is ready in the menu bar."
                        )
                    }
                    if !silent {
                        self.sendStateToWeb(state: "happy", label: "Update ready: \(upd.label)")
                    }
                } else if !silent {
                    self.sendStateToWeb(state: "happy", label: "Up to date (v\(localVersion))")
                }
            }
        }
    }

    @objc private func installUpdateFromMenu() {
        guard let upd = availableUpdate, !isInstallingUpdate else { return }
        isInstallingUpdate = true
        refreshStatusBarAppearance()
        sendStateToWeb(state: "working", label: "Downloading update \(upd.label)...")

        let targetApp = Bundle.main.bundlePath
        let pid = ProcessInfo.processInfo.processIdentifier

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            let fm = FileManager.default
            let tmpDir = (NSTemporaryDirectory() as NSString).appendingPathComponent("gemigravity-update-\(UUID().uuidString)")
            try? fm.createDirectory(atPath: tmpDir, withIntermediateDirectories: true)

            func fail(_ reason: String) {
                try? fm.removeItem(atPath: tmpDir)
                DispatchQueue.main.async {
                    self.isInstallingUpdate = false
                    self.refreshStatusBarAppearance()
                    self.sendStateToWeb(state: "error", label: reason)
                    self.sendMacNotification(title: "GemiGravity Pet Update", message: reason)
                }
            }

            func downloadFile(from urlStr: String, to dest: String) -> Bool {
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: "/usr/bin/curl")
                proc.arguments = ["-fsSL", "--max-time", "60", urlStr, "-o", dest]
                do {
                    try proc.run()
                    proc.waitUntilExit()
                    return proc.terminationStatus == 0 && fm.fileExists(atPath: dest)
                } catch {
                    return false
                }
            }

            var builtAppPath: String?

            if let zipURL = upd.zipAssetURL {
                let zipPath = (tmpDir as NSString).appendingPathComponent("update.zip")
                let unzipDir = (tmpDir as NSString).appendingPathComponent("unzipped")
                if downloadFile(from: zipURL, to: zipPath) {
                    let ditto = Process()
                    ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
                    ditto.arguments = ["-xk", zipPath, unzipDir]
                    try? ditto.run()
                    ditto.waitUntilExit()
                    if ditto.terminationStatus == 0,
                       let enumerator = fm.enumerator(atPath: unzipDir) {
                        for case let item as String in enumerator where item.hasSuffix("GemiGravityPet.app") {
                            builtAppPath = (unzipDir as NSString).appendingPathComponent(item)
                            break
                        }
                    }
                }
            }

            if builtAppPath == nil {
                let tarPath = (tmpDir as NSString).appendingPathComponent("source.tar.gz")
                let srcDir = (tmpDir as NSString).appendingPathComponent("src")
                try? fm.createDirectory(atPath: srcDir, withIntermediateDirectories: true)
                guard downloadFile(from: upd.tarballURL, to: tarPath) else {
                    fail("Update download failed")
                    return
                }

                let tar = Process()
                tar.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
                tar.arguments = ["-xzf", tarPath, "-C", srcDir, "--strip-components=1"]
                try? tar.run()
                tar.waitUntilExit()
                guard tar.terminationStatus == 0 else {
                    fail("Failed to extract update")
                    return
                }

                DispatchQueue.main.async {
                    self.sendStateToWeb(state: "working", label: "Installing update \(upd.label)...")
                }

                let build = Process()
                build.executableURL = URL(fileURLWithPath: "/bin/bash")
                build.arguments = [(srcDir as NSString).appendingPathComponent("build.sh")]
                build.currentDirectoryURL = URL(fileURLWithPath: srcDir)
                var env = ProcessInfo.processInfo.environment
                if let sha = upd.commitSHA {
                    env["GEMIGRAVITY_COMMIT"] = sha
                }
                build.environment = env
                do {
                    try build.run()
                    build.waitUntilExit()
                } catch {
                    fail("Build failed (need Xcode CLI tools)")
                    return
                }
                let candidate = (srcDir as NSString).appendingPathComponent("dist/GemiGravityPet.app")
                guard build.terminationStatus == 0 && fm.fileExists(atPath: candidate) else {
                    fail("Update build failed")
                    return
                }
                builtAppPath = candidate
            }

            guard let newApp = builtAppPath, targetApp.hasSuffix(".app") else {
                fail("Invalid app bundle path")
                return
            }

            let escNew = newApp.replacingOccurrences(of: "'", with: "'\\''")
            let escTarget = targetApp.replacingOccurrences(of: "'", with: "'\\''")
            let escTmp = tmpDir.replacingOccurrences(of: "'", with: "'\\''")
            let swapScript = """
            while kill -0 \(pid) 2>/dev/null; do sleep 0.2; done
            rm -rf '\(escTarget)' && mv '\(escNew)' '\(escTarget)'
            rm -rf '\(escTmp)'
            open '\(escTarget)'
            """

            let helper = Process()
            helper.executableURL = URL(fileURLWithPath: "/bin/sh")
            helper.arguments = ["-c", swapScript]
            do {
                try helper.run()
            } catch {
                fail("Could not launch installer")
                return
            }

            DispatchQueue.main.async {
                self.mobileServer.stop()
                self.speech.stop()
                NSApp.terminate(nil)
            }
        }
    }

    @objc private func quitApp() {
        updateTimer?.invalidate()
        mobileServer.stop()
        speech.stop()
        NSApp.terminate(nil)
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
