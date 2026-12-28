import Cocoa

extension App {
    func installShortcuts() {
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [self] event in
            if let sheet = win.attachedSheet {
                if event.modifierFlags.contains(.command), event.charactersIgnoringModifiers == "v",
                    let editor = sheet.firstResponder as? NSTextView
                {
                    editor.paste(nil)
                    return nil
                }
                return event
            }
            let key = event.charactersIgnoringModifiers ?? ""
            if event.modifierFlags.contains(.command) {
                if key == "q" || key == "w" {
                    NSApp.terminate(nil)
                    return nil
                }
                return event
            }
            switch key {
            case "1", "2", "3", "4", "5", "6", "7", "8", "9":
                modes.selectItem(at: Int(key)! - 1)
                change()
            case "s":
                modes.selectItem(at: Visualization.spinningCD.rawValue)
                change()
            case "n" where canvas.mode == .spinningCD:
                discScans.nextDisc { [weak self] in self?.loadDisc($0) }
            case "0":
                modes.selectItem(at: Visualization.livingWorlds.rawValue)
                change()
            case "c" where canvas.mode == .kidA:
                canvas.iceView = (canvas.iceView + 1) % 5
                refresh()
            case "m" where canvas.mode == .spinningCD, "B" where canvas.mode == .spinningCD,
                "V" where canvas.mode == .spinningCD:
                canvas.discBullets = true
                let rear = key == "m" ? nextHoleFromBehind : key == "B"
                canvas.fireGlass(behind: rear, miss: true)
                nextHoleFromBehind = !rear
                refresh()
            case "b", "v", "g":
                if canvas.mode == .spinningCD {
                    canvas.discBullets = true
                } else {
                    canvas.bullets = true
                    modes.selectItem(at: Visualization.jewelCase.rawValue)
                    change()
                }
                canvas.fireGlass(
                    behind: key == "g"
                        ? (canvas.mode == .spinningCD ? Bool.random() : canvas.replay.fromBehind) : key == "b"
                )
                refresh()
            case "d":
                modes.selectItem(at: Visualization.director.rawValue)
                canvas.mode = .director
                canvas.demoDirector.toggle()
                if canvas.demoDirector {
                    canvas.transportBackup = canvas.director
                    canvas.director = Director()
                } else {
                    canvas.director = canvas.transportBackup
                    refresh()
                }
            case "f": win.toggleFullScreen(nil)
            case "x" where canvas.mode == .jewelCase:
                canvas.changeCaseView()
                updateMotionControls()
            case "o" where canvas.mode == .jewelCase: rotateBack()
            case "i" where canvas.mode == .spinningCD: toggleSpin()
            case "t" where canvas.mode == .spinningCD: toggleTurn()
            case "p" where canvas.mode == .jewelCase || canvas.mode == .spinningCD: toggleBullet()
            case "k": configureDiscogs()
            case "U" where event.modifierFlags.contains(.shift):
                if let album, let loader = activeScan, !custom {
                    do {
                        try loader.setLocal(nil, for: album)
                        refresh()
                    } catch { win.presentError(error) }
                }
            case "u": chooseArtwork()
            case "a":
                showArtStatus.toggle()
                updateArtStatus()
            case "l": toggleLyrics()
            case "h", " ":
                canvas.hud.toggle()
                canvas.subviews.filter { $0 !== caption }.forEach { $0.isHidden = !canvas.hud }
                updateMotionControls()
                updateArtStatus()
            case "r":
                if previewOnly {
                    previewOnly = false
                    canvas.hud = true
                    canvas.subviews.filter { $0 !== caption }.forEach { $0.isHidden = false }
                    watchPlayback()
                    listen()
                }
                custom = false
                usingFrontScan = false
                canvas.load(previous)
                refresh()
            default: return event
            }
            return nil
        }
    }
    @objc func change() {
        if canvas.demoDirector {
            canvas.director = canvas.transportBackup
            canvas.demoDirector = false
        }
        guard let selection = Visualization(rawValue: modes.indexOfSelectedItem) else { return }
        canvas.mode = selection
        canvas.burnTime = 0
        canvas.iceTime = 0
        canvas.iceView = 0
        canvas.worldTime = 0
        canvas.scheduleGlass()
        canvas.shortReplay = nil
        canvas.inBreakdown = false
        canvas.phase = 0
        refresh()
    }
    func updateMotionControls() {
        bulletButton.isHidden = !canvas.hud || (canvas.mode != .jewelCase && canvas.mode != .spinningCD)
        turnButton.isHidden = !canvas.hud || canvas.mode != .spinningCD
        spinButton.isHidden = turnButton.isHidden
        spinButton.title = canvas.discSpins ? "Spin on" : "Spin off"
        turnButton.title = canvas.discTurns ? "Rotate on" : "Rotate off"
        caseSelector.isHidden = !canvas.hud || canvas.mode != .jewelCase
        spinSlider.isHidden = spinButton.isHidden
        spinLabel.isHidden = spinSlider.isHidden
        speedSlider.isHidden =
            turnButton.isHidden && (caseSelector.isHidden || canvas.caseView.mode != .rotate)
        speedSlider.floatValue = canvas.mode == .spinningCD ? canvas.discTurnSpeed : canvas.caseSpeed
        spinSlider.floatValue = canvas.discSpinSpeed
        updateSpeedLabel()
        speedLabel.isHidden = speedSlider.isHidden
        caseSelector.selectedSegment = canvas.caseView.mode.rawValue
        rotateBackButton.isHidden = caseSelector.isHidden || !backPrint.ready
        bulletButton.title = canvas.shotsEnabled ? "Bullet on" : "Bullet off"
    }
    @objc func selectCaseView() {
        guard let choice = JewelCaseView.Mode(rawValue: caseSelector.selectedSegment) else { return }
        canvas.changeCaseView(choice)
        updateMotionControls()
    }
    func updateSpeedLabel() {
        speedLabel.stringValue = String(
            format: canvas.mode == .spinningCD ? "Rotate %.2f×" : "Speed %.2f×", speedSlider.floatValue)
        spinLabel.stringValue = String(format: "Spin %.2f×", spinSlider.floatValue)
    }
    @objc func changeSpeed(_ slider: NSSlider) {
        if slider === spinSlider {
            canvas.discSpinSpeed = slider.floatValue
        } else if canvas.mode == .spinningCD {
            canvas.discTurnSpeed = slider.floatValue
        } else {
            canvas.caseSpeed = slider.floatValue
        }
        updateSpeedLabel()
    }
    @objc func rotateBack() { backPrint.rotate() }
    @objc func toggleSpin() {
        canvas.discSpins.toggle()
        updateMotionControls()
    }
    @objc func toggleTurn() {
        canvas.discTurns.toggle()
        refresh()
    }
    @objc func toggleBullet() {
        if canvas.mode == .spinningCD { canvas.discBullets.toggle() } else { canvas.bullets.toggle() }
        refresh()
    }
    @objc func toggleLyrics() { lyrics.toggle() }
    @objc func toggle() {
        if canvas.demoDirector { change() }
        if canvas.sync {
            canvas.meter.stop()
            canvas.sync = false
        } else {
            canvas.sync = canvas.meter.start()
        }
        button.title = canvas.sync ? "Disable beat sync" : "Enable beat sync"
        refresh()
    }
}
