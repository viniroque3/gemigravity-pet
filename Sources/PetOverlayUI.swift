import Cocoa

struct PetTopicItem {
    let id: String
    let title: String
    let provider: String
    let projectId: String
    let cwd: String
    let running: Bool
    let statusLabel: String
}

final class FlippedDocumentView: NSView {
    override var isFlipped: Bool { true }
}

final class PetStageView: NSView, NSTextFieldDelegate {
    let canvas = PetCanvasView()

    // Callbacks into AppDelegate
    var onExpandChange: ((Bool) -> Void)?
    var onMicToggle: (() -> Void)?
    var onProviderChanged: ((String) -> Void)?
    var onOpenTopic: ((PetTopicItem) -> Void)?
    var onExecuteCommand: ((String, PetTopicItem?, [String], String) -> Void)?
    var onApprovalDecision: ((String, String) -> Void)?

    // State
    private(set) var isCommandOpen = false
    private(set) var activeProvider = "antigravity"
    private var topics: [PetTopicItem] = []
    private var selectedTopic: PetTopicItem?
    private var attachments: [String] = []
    private var activeApprovalId: String?
    private var bubbleTimer: Timer?

    // Native Overlays
    private let bubbleBox = PetStageView.makeGlassBox(radius: 13)
    private let bubbleDot = NSView()
    private let bubbleLabel = NSTextField(labelWithString: "")

    private let cmdBar = PetStageView.makeGlassBox(radius: 20)
    private let cmdField = NSTextField()
    private let micBtn = NSButton()
    private let sendBtn = NSButton()

    private let attachLabel = NSTextField(labelWithString: "")

    private let topicCard = PetStageView.makeGlassBox(radius: 15)
    private let providerButtons: [String: NSButton] = [
        "antigravity": NSButton(),
        "claude": NSButton(),
        "chatgpt": NSButton()
    ]
    private let topicScroll = NSScrollView()
    private let topicDoc = FlippedDocumentView()
    private let topicStack = NSStackView()

    private let replyCard = PetStageView.makeGlassBox(radius: 14)
    private let replyScroll = NSScrollView()
    private let replyText = NSTextView()
    private let replyCloseBtn = NSButton()

    private let approvalCard = PetStageView.makeGlassBox(radius: 15)
    private let approvalTitle = NSTextField(labelWithString: "")
    private let approvalTool = NSTextField(labelWithString: "")
    private let approvalDetail = NSTextField(wrappingLabelWithString: "")
    private let denyBtn = NSButton()
    private let allowBtn = NSButton()
    private let deferBtn = NSButton()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
        setupSubviews()
    }

    required init?(coder: NSCoder) { fatalError() }

    private static func makeGlassBox(radius: CGFloat) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .hudWindow
        v.blendingMode = .behindWindow
        v.state = .active
        v.appearance = NSAppearance(named: .darkAqua)
        v.wantsLayer = true
        v.layer?.cornerRadius = radius
        v.layer?.masksToBounds = true
        v.layer?.borderWidth = 0.6
        v.layer?.borderColor = NSColor.white.withAlphaComponent(0.18).cgColor
        return v
    }

    private func setupSubviews() {
        canvas.frame = bounds
        canvas.autoresizingMask = [.width, .height]
        canvas.onClick = { [weak self] in
            guard let self = self else { return }
            self.setCommandBarOpen(!self.isCommandOpen)
        }
        canvas.onFilesDropped = { [weak self] paths in
            self?.addAttachments(paths)
        }
        canvas.onStateAutoReset = { [weak self] st in
            if st == "sleeping" || st == "idle" {
                self?.hideBubble()
            }
        }
        addSubview(canvas)

        // 1) Status Bubble Pill
        bubbleDot.wantsLayer = true
        bubbleDot.layer?.cornerRadius = 3.5
        bubbleDot.layer?.backgroundColor = NSColor(hex: 0x38BDF8).cgColor
        bubbleLabel.font = .systemFont(ofSize: 11.5, weight: .medium)
        bubbleLabel.textColor = .white
        bubbleLabel.lineBreakMode = .byTruncatingTail
        bubbleBox.addSubview(bubbleDot)
        bubbleBox.addSubview(bubbleLabel)
        bubbleBox.isHidden = true
        addSubview(bubbleBox)

        // 2) Command Bar
        cmdField.isBordered = false
        cmdField.drawsBackground = false
        cmdField.focusRingType = .none
        cmdField.font = .systemFont(ofSize: 12.5, weight: .regular)
        cmdField.textColor = .white
        cmdField.placeholderAttributedString = NSAttributedString(
            string: "Command for Antigravity...",
            attributes: [.foregroundColor: NSColor.white.withAlphaComponent(0.45), .font: NSFont.systemFont(ofSize: 12.5)]
        )
        cmdField.delegate = self

        styleCircleBtn(micBtn, symbol: "mic.fill", bg: NSColor.white.withAlphaComponent(0.12), tint: .white)
        micBtn.target = self
        micBtn.action = #selector(micClicked)

        styleCircleBtn(sendBtn, symbol: "arrow.up", bg: .white, tint: .black)
        sendBtn.target = self
        sendBtn.action = #selector(sendClicked)

        cmdBar.addSubview(cmdField)
        cmdBar.addSubview(micBtn)
        cmdBar.addSubview(sendBtn)
        cmdBar.isHidden = true
        addSubview(cmdBar)

        // Attachment label strip
        attachLabel.font = .systemFont(ofSize: 10.5, weight: .medium)
        attachLabel.textColor = NSColor(hex: 0x93C5FD)
        attachLabel.alignment = .center
        attachLabel.isHidden = true
        addSubview(attachLabel)

        // 3) Topic Picker Card
        let headerLbl = NSTextField(labelWithString: "Recent topics")
        headerLbl.font = .systemFont(ofSize: 10.5, weight: .semibold)
        headerLbl.textColor = NSColor.white.withAlphaComponent(0.58)
        headerLbl.tag = 901
        topicCard.addSubview(headerLbl)

        let closeTopicBtn = NSButton(title: "×", target: self, action: #selector(dismissAllOverlays))
        closeTopicBtn.isBordered = false
        closeTopicBtn.font = .systemFont(ofSize: 13, weight: .medium)
        closeTopicBtn.contentTintColor = NSColor.white.withAlphaComponent(0.7)
        closeTopicBtn.tag = 902
        topicCard.addSubview(closeTopicBtn)

        let provMeta: [(String, String)] = [("antigravity", "Antigravity"), ("claude", "Claude"), ("chatgpt", "ChatGPT")]
        for (key, title) in provMeta {
            if let btn = providerButtons[key] {
                btn.title = title
                btn.isBordered = false
                btn.wantsLayer = true
                btn.layer?.cornerRadius = 7
                btn.font = .systemFont(ofSize: 10.5, weight: .semibold)
                btn.target = self
                btn.action = #selector(providerPillClicked(_:))
                btn.identifier = NSUserInterfaceItemIdentifier(key)
                topicCard.addSubview(btn)
            }
        }

        topicStack.orientation = .vertical
        topicStack.alignment = .leading
        topicStack.spacing = 4
        topicStack.edgeInsets = NSEdgeInsets(top: 2, left: 0, bottom: 2, right: 0)

        topicDoc.addSubview(topicStack)
        topicScroll.drawsBackground = false
        topicScroll.hasVerticalScroller = true
        topicScroll.autohidesScrollers = true
        topicScroll.documentView = topicDoc
        topicCard.addSubview(topicScroll)
        topicCard.isHidden = true
        addSubview(topicCard)

        // 4) Reply Card
        replyText.isEditable = false
        replyText.drawsBackground = false
        replyText.textColor = .white
        replyText.font = .systemFont(ofSize: 11.5)
        replyScroll.drawsBackground = false
        replyScroll.hasVerticalScroller = true
        replyScroll.documentView = replyText
        replyCloseBtn.title = "×"
        replyCloseBtn.isBordered = false
        replyCloseBtn.font = .systemFont(ofSize: 14, weight: .bold)
        replyCloseBtn.contentTintColor = .white
        replyCloseBtn.target = self
        replyCloseBtn.action = #selector(closeReplyClicked)
        replyCard.addSubview(replyScroll)
        replyCard.addSubview(replyCloseBtn)
        replyCard.isHidden = true
        addSubview(replyCard)

        // 5) Approval Card
        approvalTitle.font = .systemFont(ofSize: 12, weight: .bold)
        approvalTitle.textColor = NSColor(hex: 0xFCD34D)
        approvalTool.font = .systemFont(ofSize: 11, weight: .semibold)
        approvalTool.textColor = NSColor.white.withAlphaComponent(0.75)
        approvalDetail.font = .monospacedSystemFont(ofSize: 10.5, weight: .regular)
        approvalDetail.textColor = .white
        approvalDetail.maximumNumberOfLines = 4

        denyBtn.title = "Deny"
        denyBtn.isBordered = false
        denyBtn.wantsLayer = true
        denyBtn.layer?.cornerRadius = 9
        denyBtn.layer?.backgroundColor = NSColor(hex: 0xEF4444, alpha: 0.28).cgColor
        denyBtn.font = .systemFont(ofSize: 12, weight: .semibold)
        denyBtn.contentTintColor = NSColor(hex: 0xFCA5A5)
        denyBtn.target = self
        denyBtn.action = #selector(denyClicked)

        allowBtn.title = "Allow"
        allowBtn.isBordered = false
        allowBtn.wantsLayer = true
        allowBtn.layer?.cornerRadius = 9
        allowBtn.layer?.backgroundColor = NSColor(hex: 0x22C55E).cgColor
        allowBtn.font = .systemFont(ofSize: 12, weight: .bold)
        allowBtn.contentTintColor = .black
        allowBtn.target = self
        allowBtn.action = #selector(allowClicked)

        deferBtn.title = "×"
        deferBtn.isBordered = false
        deferBtn.contentTintColor = NSColor.white.withAlphaComponent(0.7)
        deferBtn.target = self
        deferBtn.action = #selector(deferClicked)

        approvalCard.addSubview(approvalTitle)
        approvalCard.addSubview(approvalTool)
        approvalCard.addSubview(approvalDetail)
        approvalCard.addSubview(denyBtn)
        approvalCard.addSubview(allowBtn)
        approvalCard.addSubview(deferBtn)
        approvalCard.isHidden = true
        addSubview(approvalCard)

        updateProviderButtonStyles()
    }

    private func styleCircleBtn(_ btn: NSButton, symbol: String, bg: NSColor, tint: NSColor) {
        btn.title = ""
        btn.isBordered = false
        btn.wantsLayer = true
        btn.layer?.cornerRadius = 14
        btn.layer?.backgroundColor = bg.cgColor
        if let img = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) {
            btn.image = img
            btn.contentTintColor = tint
        }
    }

    override func layout() {
        super.layout()
        canvas.frame = bounds
        let uiBottom = max(140, canvas.petSize - 32)
        let w = bounds.width

        // Bubble pill
        let textW = min(w - 44, max(80, bubbleLabel.intrinsicContentSize.width))
        let bw = min(w - 16, textW + 30)
        bubbleBox.frame = NSRect(x: (w - bw) / 2, y: uiBottom + 6, width: bw, height: 28)
        bubbleDot.frame = NSRect(x: 10, y: 10.5, width: 7, height: 7)
        bubbleLabel.frame = NSRect(x: 22, y: 6, width: bw - 30, height: 16)

        // Command Bar
        let cbW = min(w - 16, 304)
        cmdBar.frame = NSRect(x: (w - cbW) / 2, y: uiBottom + 4, width: cbW, height: 40)
        cmdField.frame = NSRect(x: 14, y: 10, width: cbW - 84, height: 20)
        micBtn.frame = NSRect(x: cbW - 66, y: 6, width: 28, height: 28)
        sendBtn.frame = NSRect(x: cbW - 34, y: 6, width: 28, height: 28)

        // Attach strip
        let hasAttach = !attachments.isEmpty && isCommandOpen
        attachLabel.isHidden = !hasAttach
        attachLabel.frame = NSRect(x: 12, y: uiBottom + 48, width: w - 24, height: 18)

        // Topic Card (strictly clamped inside window bounds, never overlaps header/pills!)
        let topicY = uiBottom + (hasAttach ? 70 : 50)
        let availableH = max(0, bounds.height - topicY - 10)
        let topicW = min(w - 16, 304)
        topicCard.frame = NSRect(x: (w - topicW) / 2, y: topicY, width: topicW, height: availableH)
        topicCard.viewWithTag(901)?.frame = NSRect(x: 10, y: max(0, availableH - 24), width: topicW - 40, height: 16)
        topicCard.viewWithTag(902)?.frame = NSRect(x: topicW - 26, y: max(0, availableH - 25), width: 18, height: 18)

        let pillW = (topicW - 24) / 3
        let pillY = max(0, availableH - 52)
        for (i, key) in ["antigravity", "claude", "chatgpt"].enumerated() {
            providerButtons[key]?.frame = NSRect(x: 8 + CGFloat(i) * (pillW + 4), y: pillY, width: pillW, height: 22)
        }
        let scrollH = max(0, pillY - 14)
        let innerW = topicW - 16
        topicScroll.frame = NSRect(x: 8, y: 8, width: innerW, height: scrollH)
        let stackH = max(scrollH, topicStack.fittingSize.height)
        topicDoc.frame = NSRect(x: 0, y: 0, width: innerW, height: stackH)
        topicStack.frame = NSRect(x: 0, y: 0, width: innerW, height: topicStack.fittingSize.height)
        topicScroll.contentView.scroll(to: .zero)

        // Reply Card
        let rW = min(w - 16, 304)
        let rH = min(170, max(90, bounds.height - uiBottom - 16))
        replyCard.frame = NSRect(x: (w - rW) / 2, y: uiBottom + 6, width: rW, height: rH)
        replyScroll.frame = NSRect(x: 10, y: 10, width: rW - 32, height: rH - 20)
        replyText.frame = NSRect(x: 0, y: 0, width: rW - 36, height: rH - 20)
        replyCloseBtn.frame = NSRect(x: rW - 24, y: rH - 24, width: 18, height: 18)

        // Approval Card
        let aW = min(w - 16, 308)
        let aH: CGFloat = 152
        approvalCard.frame = NSRect(x: (w - aW) / 2, y: uiBottom + 6, width: aW, height: aH)
        approvalTitle.frame = NSRect(x: 12, y: aH - 26, width: aW - 38, height: 18)
        deferBtn.frame = NSRect(x: aW - 26, y: aH - 27, width: 18, height: 18)
        approvalTool.frame = NSRect(x: 12, y: aH - 44, width: aW - 24, height: 16)
        approvalDetail.frame = NSRect(x: 12, y: 46, width: aW - 24, height: 56)
        let btnW = (aW - 32) / 2
        denyBtn.frame = NSRect(x: 12, y: 10, width: btnW, height: 30)
        allowBtn.frame = NSRect(x: 20 + btnW, y: 10, width: btnW, height: 30)
    }

    // MARK: - Public API

    func setState(_ state: String, label: String?) {
        canvas.setState(state)
        let colorMap: [String: UInt32] = [
            "idle": 0x38BDF8, "thinking": 0xFBBF24, "working": 0x818CF8,
            "planning": 0x60A5FA, "swarm": 0xFACC15, "searching": 0x34D399,
            "approval": 0xF59E0B, "happy": 0x34D399, "error": 0xEF4444
        ]
        bubbleDot.layer?.backgroundColor = NSColor(hex: colorMap[state] ?? 0x38BDF8).cgColor
        if state == "sleeping" {
            hideBubble()
        } else if let text = label, !text.isEmpty, !isCommandOpen, activeApprovalId == nil {
            showBubble(text, autoHide: state == "idle" ? 2.8 : (state == "happy" ? 7.2 : 0))
        } else if state == "idle" {
            hideBubble()
        }
    }

    func showBubble(_ text: String, autoHide: TimeInterval = 0) {
        bubbleTimer?.invalidate()
        bubbleLabel.stringValue = text
        bubbleBox.isHidden = false
        needsLayout = true
        if autoHide > 0 {
            bubbleTimer = Timer.scheduledTimer(withTimeInterval: autoHide, repeats: false) { [weak self] _ in
                self?.hideBubble()
            }
        }
    }

    func hideBubble() {
        bubbleTimer?.invalidate()
        bubbleBox.isHidden = true
    }

    func setProvider(_ provider: String, notify: Bool) {
        let valid = ["antigravity", "claude", "chatgpt"].contains(provider) ? provider : "antigravity"
        activeProvider = valid
        canvas.setSkin(valid)
        let names = ["antigravity": "Antigravity", "claude": "Claude Code", "chatgpt": "ChatGPT"]
        cmdField.placeholderAttributedString = NSAttributedString(
            string: "Command for \(names[valid] ?? "Antigravity")...",
            attributes: [.foregroundColor: NSColor.white.withAlphaComponent(0.45), .font: NSFont.systemFont(ofSize: 12.5)]
        )
        updateProviderButtonStyles()
        if notify { onProviderChanged?(valid) }
    }

    private func updateProviderButtonStyles() {
        let activeColors: [String: NSColor] = [
            "antigravity": NSColor(hex: 0x5E72FF, alpha: 0.42),
            "claude": NSColor(hex: 0xD97757, alpha: 0.45),
            "chatgpt": NSColor(hex: 0x10A37F, alpha: 0.45)
        ]
        for (key, btn) in providerButtons {
            let isAct = key == activeProvider
            btn.layer?.backgroundColor = (isAct ? activeColors[key]! : NSColor.white.withAlphaComponent(0.06)).cgColor
            btn.contentTintColor = isAct ? .white : NSColor.white.withAlphaComponent(0.72)
        }
    }

    func setTopics(_ list: [PetTopicItem]) {
        topics = list
        if let sel = selectedTopic, !topics.contains(where: { $0.id == sel.id }) {
            selectedTopic = topics.first
        } else if selectedTopic == nil {
            selectedTopic = topics.first
        }
        rebuildTopicRows()
    }

    private func rebuildTopicRows() {
        topicStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let rowW = max(240, topicScroll.bounds.width > 10 ? topicScroll.bounds.width : 280)

        for (idx, t) in topics.enumerated() {
            let row = NSButton(frame: NSRect(x: 0, y: 0, width: rowW, height: 34))
            row.isBordered = false
            row.wantsLayer = true
            row.layer?.cornerRadius = 9
            let isSel = selectedTopic?.id == t.id
            row.layer?.backgroundColor = (isSel ? NSColor(hex: 0x4FACFE, alpha: 0.22) : NSColor.white.withAlphaComponent(0.06)).cgColor
            row.alignment = .left
            let tag = t.provider == "claude" ? "Claude" : (t.provider == "chatgpt" ? "GPT" : "AGY")
            let dot = t.running ? "● " : ""
            let shortTitle = t.title.count > 26 ? String(t.title.prefix(26)) + "…" : t.title
            row.title = "  \(idx + 1). \(dot)\(shortTitle) [\(tag)] ↗"
            row.lineBreakMode = .byTruncatingTail
            row.font = .systemFont(ofSize: 11.5, weight: .medium)
            row.contentTintColor = .white
            row.tag = idx
            row.target = self
            row.action = #selector(topicRowClicked(_:))
            row.translatesAutoresizingMaskIntoConstraints = false
            row.widthAnchor.constraint(equalToConstant: rowW).isActive = true
            row.heightAnchor.constraint(equalToConstant: 32).isActive = true
            topicStack.addArrangedSubview(row)
        }

        let newBtn = NSButton(frame: NSRect(x: 0, y: 0, width: rowW, height: 32))
        newBtn.isBordered = false
        newBtn.wantsLayer = true
        newBtn.layer?.cornerRadius = 9
        newBtn.layer?.backgroundColor = NSColor.white.withAlphaComponent(selectedTopic == nil ? 0.16 : 0.05).cgColor
        newBtn.alignment = .left
        newBtn.title = "  + Open new topic"
        newBtn.font = .systemFont(ofSize: 11.5, weight: .semibold)
        newBtn.contentTintColor = NSColor(hex: 0x93C5FD)
        newBtn.target = self
        newBtn.action = #selector(newTopicClicked)
        newBtn.translatesAutoresizingMaskIntoConstraints = false
        newBtn.widthAnchor.constraint(equalToConstant: rowW).isActive = true
        newBtn.heightAnchor.constraint(equalToConstant: 30).isActive = true
        topicStack.addArrangedSubview(newBtn)

        needsLayout = true
    }

    func setCommandBarOpen(_ open: Bool) {
        isCommandOpen = open
        cmdBar.isHidden = !open
        topicCard.isHidden = !open
        if open {
            replyCard.isHidden = true
            hideBubble()
        }
        onExpandChange?(open || !replyCard.isHidden || activeApprovalId != nil)
        needsLayout = true
        if open {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
                guard let self = self else { return }
                self.window?.makeFirstResponder(self.cmdField)
            }
        }
    }

    func setMicListening(_ listening: Bool) {
        micBtn.layer?.backgroundColor = (listening ? NSColor(hex: 0xEF4444) : NSColor.white.withAlphaComponent(0.12)).cgColor
    }

    func setTranscript(_ text: String) {
        cmdField.stringValue = text
    }

    func addAttachments(_ paths: [String]) {
        for p in paths where !attachments.contains(p) {
            attachments.append(p)
        }
        let names = attachments.map { URL(fileURLWithPath: $0).lastPathComponent }.joined(separator: ", ")
        attachLabel.stringValue = "📎 \(names)"
        setCommandBarOpen(true)
        needsLayout = true
    }

    func showReply(_ text: String) {
        replyText.string = text
        replyCard.isHidden = false
        cmdBar.isHidden = true
        topicCard.isHidden = true
        isCommandOpen = false
        onExpandChange?(true)
        needsLayout = true
    }

    func showApproval(requestId: String, title: String, tool: String, detail: String) {
        activeApprovalId = requestId
        approvalTitle.stringValue = title
        approvalTool.stringValue = tool
        approvalDetail.stringValue = detail
        approvalCard.isHidden = false
        cmdBar.isHidden = true
        topicCard.isHidden = true
        replyCard.isHidden = true
        hideBubble()
        isCommandOpen = false
        onExpandChange?(true)
        needsLayout = true
    }

    func hideApproval() {
        activeApprovalId = nil
        approvalCard.isHidden = true
        onExpandChange?(isCommandOpen || !replyCard.isHidden)
        needsLayout = true
    }

    @objc func dismissAllOverlays() {
        isCommandOpen = false
        cmdBar.isHidden = true
        topicCard.isHidden = true
        replyCard.isHidden = true
        if activeApprovalId == nil {
            onExpandChange?(false)
        }
        needsLayout = true
    }

    // MARK: - Actions

    @objc private func providerPillClicked(_ sender: NSButton) {
        guard let key = sender.identifier?.rawValue else { return }
        setProvider(key, notify: true)
    }

    @objc private func topicRowClicked(_ sender: NSButton) {
        let idx = sender.tag
        guard idx >= 0 && idx < topics.count else { return }
        let t = topics[idx]
        selectedTopic = t
        rebuildTopicRows()
        onOpenTopic?(t)
    }

    @objc private func newTopicClicked() {
        selectedTopic = nil
        rebuildTopicRows()
        window?.makeFirstResponder(cmdField)
    }

    @objc private func micClicked() {
        onMicToggle?()
    }

    @objc private func sendClicked() {
        submitCommand()
    }

    @objc private func closeReplyClicked() {
        replyCard.isHidden = true
        onExpandChange?(isCommandOpen || activeApprovalId != nil)
    }

    @objc private func denyClicked() {
        guard let id = activeApprovalId else { return }
        hideApproval()
        onApprovalDecision?(id, "deny")
    }

    @objc private func allowClicked() {
        guard let id = activeApprovalId else { return }
        hideApproval()
        onApprovalDecision?(id, "allow")
    }

    @objc private func deferClicked() {
        guard let id = activeApprovalId else { return }
        hideApproval()
        onApprovalDecision?(id, "ask")
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            submitCommand()
            return true
        }
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            dismissAllOverlays()
            return true
        }
        return false
    }

    private func submitCommand() {
        let text = cmdField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        cmdField.stringValue = ""
        let files = attachments
        attachments.removeAll()
        attachLabel.isHidden = true
        setCommandBarOpen(false)
        onExecuteCommand?(text, selectedTopic, files, activeProvider)
    }
}
