import Cocoa
import MetalKit
import UniformTypeIdentifiers

extension App {
    func configureArtwork() {
        frontCovers.onState = { [weak self] in self?.updateArtStatus() }
        backCovers.onState = { [weak self] in self?.updateArtStatus() }
        discScans.onState = { [weak self] in self?.updateArtStatus() }
        updateArtStatus()
        backPrint.display = { [weak self] image in
            guard let self, let gpu = self.canvas.device else { return }
            self.canvas.loadedBack = image.flatMap {
                try? MTKTextureLoader(device: gpu).newTexture(
                    cgImage: $0, options: [.SRGB: false, .generateMipmaps: true])
            }
            self.updateMotionControls()
        }
        _ = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            if self?.backCovers.needsRefresh == true || self?.discScans.needsRefresh == true {
                self?.refresh()
            }
        }
        canvas.dropped = { [weak self] data in
            guard let self else { return }
            self.usingFrontScan = false
            self.canvas.load(data)
            self.custom = self.canvas.cover != nil
            self.refresh()
        }
    }
    func refreshArtwork() {
        let playingAlbum = custom ? nil : album
        frontCovers.select(canvas.cover == nil || usingFrontScan ? playingAlbum : nil) { [weak self] bytes in
            guard let self, let bytes else { return }
            self.usingFrontScan = true
            self.canvas.load(bytes)
            self.updateArtStatus()
        }
        backCovers.select(playingAlbum) { [weak self] data in
            self?.backPrint.load(data)
        }
        discScans.select(playingAlbum) { [weak self] in self?.loadDisc($0) }
        updateArtStatus()
    }
    @objc func openDiscogs() {
        if let link = activeScan?.releaseLink { NSWorkspace.shared.open(link) }
    }
    func configureDiscogs() {
        let alert = NSAlert()
        alert.messageText = "Discogs artwork fallback"
        alert.informativeText =
            "Enter a personal access token from Discogs Settings → Developers. The token stays in memory until you quit. Leave blank to disable Discogs."
        let input = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 310, height: 24))
        alert.accessoryView = input
        alert.addButton(withTitle: "Apply")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = input
        alert.beginSheetModal(for: win) { [weak self] response in
            guard let self, response == .alertFirstButtonReturn else { return }
            let value = input.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard value.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") })
            else {
                NSSound.beep()
                return
            }
            for loader in [self.backCovers, self.discScans] {
                loader.setDiscogsToken(value.isEmpty ? nil : value)
            }
            self.refresh()
        }
    }
    func chooseArtwork() {
        guard let album, let loader = activeScan, !custom else {
            NSSound.beep()
            return
        }
        let panel = NSOpenPanel()
        panel.title =
            "Choose " + (canvas.mode == .jewelCase ? "back cover" : "CD art") + " for " + album.title
        panel.allowedContentTypes = [.image]
        panel.beginSheetModal(for: win) { [weak self] response in
            guard response == .OK, let url = panel.url, let self else { return }
            do {
                try loader.setLocal(Data(contentsOf: url), for: album)
                self.refresh()
            } catch { self.win.presentError(error) }
        }
    }
    func updateArtStatus() {
        discogsCredit.isHidden = activeScan?.releaseLink == nil
        artStatus.isHidden = !canvas.hud || !showArtStatus
        if custom || (canvas.cover != nil && !usingFrontScan) {
            frontIndicator.show("✓ Loaded", custom ? "Local file" : "Now Playing", .systemGreen)
        } else if usingFrontScan && canvas.cover == nil {
            frontIndicator.show("Failed", "Could not display image", .systemRed)
        } else {
            frontIndicator.update(frontCovers, album)
        }
        if custom {
            backIndicator.show("Off", "Custom artwork")
            discIndicator.show("Off", "Custom artwork")
        } else {
            backIndicator.update(backCovers, album)
            discIndicator.update(discScans, album)
        }
    }
    func loadDisc(_ data: Data?) {
        discRevision += 1
        let token = discRevision
        guard let data, let gpu = canvas.device else {
            canvas.discTexture = nil
            return
        }
        discQueue.async { [weak self] in
            let texture = try? MTKTextureLoader(device: gpu).newTexture(
                data: data, options: [.SRGB: false, .generateMipmaps: true])
            DispatchQueue.main.async {
                guard let self, self.discRevision == token else { return }
                self.canvas.discTexture = texture
                self.discStatus()
            }
        }
    }
    func discStatus() {
        guard canvas.mode == .spinningCD else { return }
        let state =
            canvas.discTexture == nil ? "REFLECTIVE" : discScans.discs.count > 1 ? "N  NEXT DISC" : "CD SCAN"
        status.stringValue = "SPINNING CD   /   " + state + (canvas.playbackPaused ? "    PAUSED" : "")
    }
}
