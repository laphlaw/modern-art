import Cocoa

final class ArtworkIndicator: NSStackView {
    private let result = NSTextField(labelWithString: "")
    private let source = NSTextField(labelWithString: "")
    init(_ name: String) {
        super.init(frame: .zero)
        orientation = .vertical
        alignment = .leading
        spacing = 2
        edgeInsets = NSEdgeInsets(top: 6, left: 10, bottom: 6, right: 10)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.withAlphaComponent(0.78).cgColor
        layer?.cornerRadius = 7
        let title = NSTextField(labelWithString: name)
        title.font = .systemFont(ofSize: 12, weight: .semibold)
        title.textColor = .white
        result.font = .systemFont(ofSize: 11, weight: .semibold)
        source.font = .systemFont(ofSize: 11)
        source.textColor = .init(white: 0.82, alpha: 1)
        let row = NSStackView(views: [title, result])
        row.spacing = 6
        row.alignment = .firstBaseline
        addArrangedSubview(row)
        addArrangedSubview(source)
        widthAnchor.constraint(equalToConstant: 200).isActive = true
        source.widthAnchor.constraint(lessThanOrEqualToConstant: 180).isActive = true
        source.lineBreakMode = .byTruncatingTail
    }
    required init?(coder: NSCoder) { fatalError() }
    func show(_ state: String, _ detail: String, _ color: NSColor = .lightGray) {
        result.stringValue = state
        result.textColor = color
        source.stringValue = detail
    }
    func update(_ loader: BackCover, _ album: CoverAlbum?) {
        guard let album else {
            show("—", "No album selected")
            return
        }
        let provider = loader.provider.rawValue
        let state = loader.status(for: album)
        switch state {
        case .downloaded: show("✓ Downloaded", provider, .systemGreen)
        case .cached: show(loader.provider == .local ? "✓ Loaded" : "✓ Cached", provider, .systemGreen)
        case .loading, .downloading: show(state.label, provider, .systemYellow)
        case .retrying(let reason, let seconds): show("Retry in \(seconds)s", reason, .systemYellow)
        case .missing: show("Not found", "No matching image", .systemOrange)
        case .failed(let reason): show("Failed", reason, .systemRed)
        case .idle: show("Waiting", "Album lookup")
        }
    }
}
