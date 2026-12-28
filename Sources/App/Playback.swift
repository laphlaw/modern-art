import Cocoa

private func mediaRemote(_ arguments: [String]) -> Process {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
    process.arguments =
        [resources.path + "/mediaremote-adapter.pl", resources.path + "/MediaRemoteAdapter.framework"]
        + arguments
    return process
}

extension App {
    func configurePlayback() {
        lyrics.onRows = { [weak self] rows in self?.caption.rows = rows }
        lyrics.onState = { [weak self] state in self?.lyricsButton.title = state }
        controls.send = { [weak self] args in
            self?.commands.async {
                let action = mediaRemote(args)
                do {
                    try action.run()
                    action.waitUntilExit()
                } catch { NSLog("Playback command failed: %@", error.localizedDescription) }
            }
        }
        _ = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.lyrics.tick()
            self.controls.tick(self.lyrics.playback)
        }
    }
    // Stream lightweight transport events. Keep the periodic snapshot for
    // artwork and players that occasionally miss a Now Playing notification.
    func watchPlayback() {
        let pipe = Pipe()
        let stream = mediaRemote(["stream", "--no-diff", "--no-artwork", "--micros"])
        stream.standardOutput = pipe
        do { try stream.run() } catch { return }
        playbackStream = stream
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var buffer = Data()
            while true {
                let chunk = pipe.fileHandleForReading.availableData
                if chunk.isEmpty { break }
                buffer.append(chunk)
                while let end = buffer.firstIndex(of: 10) {
                    let line = buffer[..<end]
                    buffer.removeSubrange(...end)
                    guard let event = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                        let info = event["payload"] as? [String: Any],
                        let playing = info["playing"] as? Bool
                    else { continue }
                    DispatchQueue.main.async {
                        guard let self else { return }
                        self.lyrics.update(info)
                        self.controls.update(info)
                        if self.canvas.playbackPaused == playing
                            || info["title"] as? String != self.title.stringValue
                        {
                            self.playbackRevision += 1
                        }
                        self.canvas.playbackPaused = !playing
                        if self.canvas.demoDirector {
                            self.canvas.transportBackup.playing = playing
                        } else {
                            self.canvas.director.playing = playing
                        }
                        self.refresh()
                    }
                }
            }
        }
    }
    func update(_ payload: [String: Any], revision: Int) {
        guard revision == playbackRevision else { return }
        lyrics.update(payload)
        controls.update(payload)
        let name = payload["title"] as? String ?? ""
        let playing = name.isEmpty || (payload["playing"] as? Bool ?? true)
        canvas.playbackPaused = !playing
        let by = payload["artist"] as? String ?? ""
        let lastAlbum = album
        album = name.isEmpty ? nil : CoverAlbum(by, payload["album"] as? String ?? "")
        let id = name.isEmpty ? "" : name + " • " + by + " • " + (payload["album"] as? String ?? "")
        if id == track && canvas.playbackPaused && !custom && previous != nil { return }
        let incoming = (payload["artworkData"] as? String).flatMap {
            Data(base64Encoded: $0, options: .ignoreUnknownCharacters)
        }
        let data = incoming ?? (id == track ? previous : nil)
        if id != track {
            canvas.scheduleGlass(behind: canvas.replay.fromBehind)
            canvas.shortReplay = nil
            canvas.inBreakdown = false
            canvas.energy = .zero
            canvas.phase = 0
            canvas.clock = 0
            canvas.burnTime = 0
        }
        do {
            let time = (payload["elapsedTimeNow"] ?? payload["elapsedTime"]) as? NSNumber
            var transport = canvas.demoDirector ? canvas.transportBackup : canvas.director
            transport.transport(
                changed: id != track, time: time?.floatValue,
                duration: (payload["duration"] as? NSNumber)?.floatValue ?? 0,
                playing: playing,
                rate: (payload["playbackRate"] as? NSNumber)?.floatValue ?? 1)
            if canvas.demoDirector { canvas.transportBackup = transport } else { canvas.director = transport }
        }
        if id != track || !custom {
            if custom || data != previous || (usingFrontScan && album != lastAlbum) {
                usingFrontScan = false
                canvas.load(data)
            }
            custom = false
            track = id
        }
        previous = data
        title.stringValue = name.isEmpty ? "Modern Art" : name
        artist.stringValue = name.isEmpty ? "Play a track or drop a cover here" : by
        refresh()
    }
    func listen() {
        let revision = playbackRevision
        let pipe = Pipe()
        let reader = mediaRemote(["get", "--now"])
        process = reader
        reader.standardOutput = pipe
        do { try reader.run() } catch {
            status.stringValue = "NOW PLAYING UNAVAILABLE"
            return
        }
        DispatchQueue.global().async { [self] in
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            reader.waitUntilExit()
            let result = try? JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed)
            DispatchQueue.main.async {
                if let payload = result as? [String: Any] {
                    self.update(payload, revision: revision)
                } else if result is NSNull {
                    self.update([:], revision: revision)
                } else {
                    self.status.stringValue = "NOW PLAYING UNAVAILABLE"
                }
                self.process = nil
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.listen() }
            }
        }
    }
}
