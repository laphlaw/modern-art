import Cocoa

final class Scrubber:NSSlider {
    var trackingDrag=false
    var commit:(()->Void)?
    override var mouseDownCanMoveWindow:Bool {false}
    override func mouseDown(with event:NSEvent) {
        guard isEnabled else {return}
        trackingDrag=true
        super.mouseDown(with:event)
        trackingDrag=false
        commit?()
    }
}

final class PlaybackBar:NSView {
    let back=NSButton(), play=NSButton(), next=NSButton()
    let elapsed=NSTextField(labelWithString:"–:––"), total=NSTextField(labelWithString:"–:––")
    let slider=Scrubber()
    var send:(([String])->Void)?
    private var key=[String]()
    private var pending: (time:Double,until:Double)?
    private var cancelled=false
    private var playing=false
    private var enabledIDs:Set<Int>?
    override init(frame:NSRect) {
        super.init(frame:frame)
        wantsLayer=true
        layer?.cornerRadius=16
        layer?.backgroundColor=NSColor.black.withAlphaComponent(0.63).cgColor
        let stack=NSStackView(views:[back,play,next,elapsed,slider,total])
        stack.spacing=6
        stack.alignment = .centerY
        stack.translatesAutoresizingMaskIntoConstraints=false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo:leadingAnchor,constant:12),
            stack.trailingAnchor.constraint(equalTo:trailingAnchor,constant:-16),
            stack.centerYAnchor.constraint(equalTo:centerYAnchor),
            heightAnchor.constraint(equalToConstant:50)])
        for button in [back,play,next] {
            button.isBordered=false
            button.imagePosition = .imageOnly
            button.contentTintColor = .white
            button.target=self
            button.action=#selector(press(_:))
            button.widthAnchor.constraint(equalToConstant:button===play ? 38:31).isActive=true
            button.heightAnchor.constraint(equalToConstant:36).isActive=true
        }
        icon(back,"backward.end.fill","Previous track")
        icon(next,"forward.end.fill","Next track")
        for label in [elapsed,total] {
            label.font = .monospacedDigitSystemFont(ofSize:12,weight:.medium)
            label.alignment = .center
            label.textColor = .white
            label.widthAnchor.constraint(equalToConstant:62).isActive=true
        }
        slider.minValue=0
        slider.maxValue=1
        slider.trackFillColor = .white
        slider.isContinuous=true
        slider.setAccessibilityLabel("Playback position")
        slider.target=self
        slider.action=#selector(slide)
        slider.commit={ [weak self] in self?.seek() }
        slider.setContentHuggingPriority(.defaultLow,for:.horizontal)
        update([:])
        tick(nil)
    }
    required init?(coder:NSCoder){fatalError()}
    private func icon(_ b:NSButton,_ symbol:String,_ label:String){
        b.title=""
        b.image=NSImage(systemSymbolName:symbol,accessibilityDescription:label)?.withSymbolConfiguration(
            .init(pointSize:b===play ? 20:15,weight:.semibold))
        b.toolTip=label
        b.setAccessibilityLabel(label)
    }
    private func supports(_ id:Int)->Bool {enabledIDs?.contains(id) ?? true}
    private var playCommand:Int {supports(2) ? 2 : (playing ? 1:0)}
    func update(_ info:[String:Any]){
        let identity=["title","artist","album"].map{info[$0] as? String ?? ""}
        if key != identity {
            pending=nil
            cancelled=slider.trackingDrag
            enabledIDs=nil
            key=identity
        }
        if let commands=info["supportedCommands"] as? [[String:Any]], !commands.isEmpty {
            enabledIDs=Set(commands.compactMap{$0["enabled"] as? Bool == false ? nil:$0["id"] as? Int})
        }
        playing=info["playing"] as? Bool ?? false
        icon(play,playing ? "pause.fill":"play.fill",playing ? "Pause":"Play")
        back.isEnabled = !key[0].isEmpty && supports(5)
        next.isEnabled = !key[0].isEmpty && supports(4)
        play.isEnabled = !key[0].isEmpty && supports(playCommand)
    }
    static func stamp(_ seconds:Double)->String {
        let n=Int(max(0,seconds))
        if n>=3600 {return String(format:"%d:%02d:%02d",n/3600,n/60%60,n%60)}
        return String(format:"%d:%02d",n/60,n%60)
    }
    func tick(_ song:(position:Float,duration:Float)?){
        guard !slider.trackingDrag else {return}
        guard let song,song.duration.isFinite,song.duration>0,song.duration<1e9 else {
            slider.isEnabled=false
            slider.doubleValue=0
            elapsed.stringValue="–:––"; total.stringValue="–:––"
            pending=nil
            return
        }
        slider.isEnabled=true
        slider.maxValue=Double(song.duration)
        var now=Double(song.position)
        if let p=pending, CACurrentMediaTime()<p.until && abs(now-p.time)>1 {now=p.time}
        else {pending=nil}
        slider.doubleValue=now
        elapsed.stringValue=Self.stamp(now)
        total.stringValue=Self.stamp(slider.maxValue)
    }
    @objc private func press(_ sender:NSButton){
        pending=nil
        send?(["send",String(sender===play ? playCommand : sender===back ? 5:4)])
    }
    @objc private func slide(){
        elapsed.stringValue=Self.stamp(slider.doubleValue)
        if !slider.trackingDrag {seek()}
    }
    private func seek(){
        defer {cancelled=false}
        guard !cancelled,slider.isEnabled else {return}
        let position=slider.doubleValue
        pending=(position,CACurrentMediaTime()+2.4)
        send?(["seek",String(Int64((position*1_000_000).rounded()))])
    }
}
