import Cocoa

extension App {
    func configureWindow() {
        win.title = "Modern Art"
        win.titleVisibility = .hidden
        win.titlebarAppearsTransparent = true
        win.isMovableByWindowBackground = true
        win.minSize = NSMakeSize(680, 480)
        win.appearance = NSAppearance(named: .darkAqua)
        win.contentView = canvas
        title.font = .systemFont(ofSize: 29, weight: .semibold)
        artist.font = .systemFont(ofSize: 15)
        artist.textColor = .lightGray
        status.font = .monospacedSystemFont(ofSize: 12, weight: .medium)
        artStatus.orientation = .horizontal
        artStatus.spacing = 6
        artStatus.toolTip =
            "A • Toggle status   U • Choose local artwork   Shift-U • Clear override   K • Discogs token"
        discogsCredit.target = self
        discogsCredit.action = #selector(openDiscogs)
        discogsCredit.bezelStyle = .inline
        discogsCredit.controlSize = .small
        modes.addItems(withTitles: Visualization.allCases.map(\.menuTitle))
        modes.target = self
        modes.action = #selector(change)
        modes.selectItem(at: Visualization.director.rawValue)
        canvas.mode = .director
        canvas.demoDirector = CommandLine.arguments.contains("--demo")
        canvas.onLayers = { [weak self] in self?.refresh() }
        modes.toolTip =
            "D previews all seven Director sections. Enable beat sync for live analysis. Press H to hide controls and F for full screen."
        button.target = self
        button.action = #selector(toggle)
        lyricsButton.title = lyrics.enabled ? "Lyrics on" : "Lyrics off"
        for (slider, label) in [(speedSlider, speedLabel), (spinSlider, spinLabel)] {
            slider.target = self
            slider.action = #selector(changeSpeed(_:))
            slider.isContinuous = true
            slider.numberOfTickMarks = 16
            slider.allowsTickMarkValuesOnly = true
            label.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        }
        speedSlider.toolTip = "Rotation speed. 1× is one turn every 20 seconds."
        spinSlider.toolTip = "CD spin speed. 1× is one revolution every 8 seconds."
        speedSlider.setAccessibilityLabel("Rotation speed")
        spinSlider.setAccessibilityLabel("CD spin speed")
        caseSelector.target = self
        caseSelector.action = #selector(selectCaseView)
        caseSelector.toolTip = "Rotate continuously or hold the front or back in view. X flips sides."
        rotateBackButton.target = self
        rotateBackButton.action = #selector(rotateBack)
        rotateBackButton.toolTip = "O • Rotate the back scan clockwise and remember this correction"
        spinButton.target = self
        spinButton.action = #selector(toggleSpin)
        spinButton.toolTip = "I • Spin the disc around its center"
        turnButton.target = self
        turnButton.action = #selector(toggleTurn)
        turnButton.toolTip = "T • Turn the disc around its vertical axis"
        bulletButton.target = self
        bulletButton.action = #selector(toggleBullet)
        bulletButton.toolTip =
            "P • Toggle automatic shots. M alternates center-hole shots. Shift-B fires from behind, Shift-V from the front."
        lyricsButton.target = self
        lyricsButton.action = #selector(toggleLyrics)
        lyricsButton.toolTip = "L • Toggle timed lyrics. Sends title and artist to LRCLIB."
    }
    func layoutControls() {
        for item in [
            caption, title, artist, status, artStatus, discogsCredit, modes, button, lyricsButton,
            bulletButton, spinButton, turnButton, caseSelector, speedSlider, speedLabel, spinSlider,
            spinLabel, rotateBackButton, controls,
        ] as [NSView] {
            item.translatesAutoresizingMaskIntoConstraints = false
            canvas.addSubview(item)
        }
        for item in [title, artist] {
            item.lineBreakMode = .byTruncatingTail
            item.leadingAnchor.constraint(equalTo: canvas.leadingAnchor, constant: 32).isActive = true
            item.trailingAnchor.constraint(lessThanOrEqualTo: modes.leadingAnchor, constant: -18).isActive =
                true
        }
        status.lineBreakMode = .byTruncatingTail
        status.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        NSLayoutConstraint.activate([
            caption.centerYAnchor.constraint(equalTo: canvas.centerYAnchor),
            caption.heightAnchor.constraint(equalTo: canvas.heightAnchor),
            caption.leadingAnchor.constraint(equalTo: canvas.leadingAnchor),
            caption.trailingAnchor.constraint(equalTo: canvas.trailingAnchor),
            lyricsButton.leadingAnchor.constraint(equalTo: canvas.leadingAnchor, constant: 32),
            lyricsButton.centerYAnchor.constraint(equalTo: status.centerYAnchor),
            status.leadingAnchor.constraint(greaterThanOrEqualTo: lyricsButton.trailingAnchor, constant: 10),
            status.trailingAnchor.constraint(lessThanOrEqualTo: button.leadingAnchor, constant: -10),
            controls.leadingAnchor.constraint(equalTo: canvas.leadingAnchor, constant: 24),
            controls.trailingAnchor.constraint(equalTo: canvas.trailingAnchor, constant: -24),
            controls.bottomAnchor.constraint(equalTo: canvas.bottomAnchor, constant: -16),
            artist.bottomAnchor.constraint(equalTo: controls.topAnchor, constant: -10),
            title.bottomAnchor.constraint(equalTo: artist.topAnchor, constant: -4),
            spinButton.trailingAnchor.constraint(equalTo: turnButton.leadingAnchor, constant: -6),
            spinButton.centerYAnchor.constraint(equalTo: turnButton.centerYAnchor),
            turnButton.trailingAnchor.constraint(equalTo: bulletButton.leadingAnchor, constant: -6),
            turnButton.centerYAnchor.constraint(equalTo: bulletButton.centerYAnchor),
            spinSlider.trailingAnchor.constraint(equalTo: speedSlider.trailingAnchor),
            spinSlider.bottomAnchor.constraint(equalTo: speedSlider.topAnchor, constant: -4),
            spinSlider.widthAnchor.constraint(equalTo: speedSlider.widthAnchor),
            spinLabel.trailingAnchor.constraint(equalTo: spinSlider.leadingAnchor, constant: -8),
            spinLabel.centerYAnchor.constraint(equalTo: spinSlider.centerYAnchor),
            speedSlider.trailingAnchor.constraint(equalTo: bulletButton.trailingAnchor),
            speedSlider.bottomAnchor.constraint(equalTo: bulletButton.topAnchor, constant: -8),
            speedSlider.widthAnchor.constraint(equalToConstant: 160),
            speedLabel.trailingAnchor.constraint(equalTo: speedSlider.leadingAnchor, constant: -8),
            speedLabel.centerYAnchor.constraint(equalTo: speedSlider.centerYAnchor),
            caseSelector.trailingAnchor.constraint(equalTo: bulletButton.leadingAnchor, constant: -6),
            caseSelector.centerYAnchor.constraint(equalTo: bulletButton.centerYAnchor),
            rotateBackButton.trailingAnchor.constraint(equalTo: caseSelector.leadingAnchor, constant: -6),
            rotateBackButton.centerYAnchor.constraint(equalTo: bulletButton.centerYAnchor),
            bulletButton.trailingAnchor.constraint(equalTo: modes.trailingAnchor),
            bulletButton.bottomAnchor.constraint(equalTo: modes.topAnchor, constant: -8),
            modes.trailingAnchor.constraint(equalTo: canvas.trailingAnchor, constant: -32),
            modes.bottomAnchor.constraint(equalTo: controls.topAnchor, constant: -18),
            discogsCredit.centerXAnchor.constraint(equalTo: status.centerXAnchor),
            discogsCredit.topAnchor.constraint(equalTo: artStatus.bottomAnchor, constant: 4),
            artStatus.widthAnchor.constraint(lessThanOrEqualTo: canvas.widthAnchor, constant: -32),
            artStatus.centerXAnchor.constraint(equalTo: status.centerXAnchor),
            artStatus.topAnchor.constraint(equalTo: status.bottomAnchor, constant: 8),
            status.centerXAnchor.constraint(equalTo: canvas.centerXAnchor),
            status.topAnchor.constraint(equalTo: canvas.topAnchor, constant: 34),
            button.trailingAnchor.constraint(equalTo: modes.trailingAnchor),
            button.centerYAnchor.constraint(equalTo: status.centerYAnchor),
        ])
    }
}
