import AppKit
import AVFoundation
import Combine

// One cancellable PhotoKit request per displayed video. Every callback is on main.
final class ClipRequest {
    private(set) var active = true
    var onCancel: (() -> Void)?
    var onItem: ((AVPlayerItem) -> Void)?
    var onProgress: ((Double) -> Void)?
    var onError: ((String) -> Void)?
    func report(_ value: Double) { if active && value.isFinite { onProgress?(min(1,max(value,0))) } }
    func receive(_ item: AVPlayerItem) {
        guard active else { return }
        active = false
        onCancel = nil
        onItem?(item)
    }
    func fail(_ error:String) {
        guard active else { return }
        active = false
        onCancel = nil
        onError?(error)
    }
    func cancel() {
        guard active else { return }
        active = false
        onCancel?()
        onCancel = nil
    }
}

final class Playback: ObservableObject {
    @Published private(set) var player: AVPlayer?
    @Published private(set) var position = 0.0
    @Published private(set) var duration = 0.0
    @Published private(set) var playing = false
    @Published private(set) var waiting = false
    @Published private(set) var fraction: Double?
    @Published private(set) var failure: String?
    @Published private(set) var scrubbing = false
    @Published private(set) var muted = true
    @Published private(set) var showLayer = false

    private var request: ClipRequest?
    private var timer: Timer?
    private var endObserver: NSObjectProtocol?
    private var errorObserver: NSObjectProtocol?
    private var resume = false
    private var target = 0.0
    private var autoPlay = false
    private var seekVersion = 0
    private var seeking = false
    private(set) var id: String?

    func prepare(_ item:Shot) {
        stop()
        guard item.video else { return }
        id = item.id
        duration = item.duration
    }

    func toggle(_ item:Shot, source:Library) {
        guard item.video, item.id == id, !scrubbing else { return }
        if playing || waiting { pause(); return }
        if let player {
            if duration > 0 && position >= duration - 0.08 { position = 0; seek(0) }
            playing = true
            player.play()
            return
        }
        start(item,source:source,play:true)
    }

    private func start(_ item: Shot, source:Library, play:Bool) {
        guard request == nil, item.id == id else { return }
        let handle = ClipRequest()
        request = handle
        waiting = true
        failure = nil
        autoPlay = play
        handle.onProgress = { [weak self,weak handle] amount in
            guard let self, let handle, self.request === handle else { return }
            self.fraction = amount
        }
        handle.onItem = { [weak self,weak handle] value in
            guard let self, let handle, self.request === handle, self.id == item.id else { return }
            self.request = nil
            self.install(value)
        }
        handle.onError = { [weak self,weak handle] reason in
            guard let self, let handle, self.request === handle else { return }
            self.error(reason)
        }
        source.video(item,request:handle)
    }

    private func install(_ item:AVPlayerItem) {
        let current = AVPlayer(playerItem:item)
        current.isMuted = muted
        current.actionAtItemEnd = .pause
        player = current
        fraction = nil
        if target > 0 { seek(target) }
        if autoPlay { playing = true; current.play() }
        timer = Timer.scheduledTimer(withTimeInterval:0.12,repeats:true) { [weak self,weak current] _ in
            guard let self, let current, self.player === current else { return }
            self.tick(current)
        }
        let center = NotificationCenter.default
        endObserver = center.addObserver(forName:AVPlayerItem.didPlayToEndTimeNotification,object:item,queue:.main) { [weak self,weak current] _ in
            guard let self, let current, self.player === current else { return }
            self.playing = false
            self.waiting = false
            self.position = self.duration
        }
        errorObserver = center.addObserver(forName:AVPlayerItem.failedToPlayToEndTimeNotification,object:item,queue:.main) { [weak self,weak current] note in
            guard let self, let current, self.player === current else { return }
            self.error((note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error)?.localizedDescription ?? "Video playback stopped. Try again.")
        }
    }

    private func tick(_ current:AVPlayer) {
        guard let item = current.currentItem else { return }
        if item.status == .failed || current.status == .failed {
            error(item.error?.localizedDescription ?? current.error?.localizedDescription ?? "Couldn’t play this video.")
            return
        }
        if item.status == .readyToPlay {
            let length = item.duration.seconds
            if length.isFinite && length > 0 && duration != length { duration = length }
            if !showLayer { showLayer = true }
            let time = current.currentTime().seconds
            if time.isFinite && !scrubbing && !seeking && abs(position-time) > 0.025 { position = max(0,time) }
            let buffering = current.timeControlStatus == .waitingToPlayAtSpecifiedRate
            if waiting != buffering { waiting = buffering }
        }
    }

    func mute() { muted.toggle(); player?.isMuted = muted }

    func beginScrub() {
        guard id != nil, !scrubbing else { return }
        resume = playing || (waiting && autoPlay)
        scrubbing = true
        player?.pause()
        autoPlay = false
        playing = false
    }
    func scrub(to time:Double) {
        guard scrubbing, time.isFinite else { return }
        position = min(duration,max(0,time))
        target = position
        if player != nil { seek(position) }
    }
    func endScrub(_ item:Shot, source:Library) {
        guard id == item.id, scrubbing else { return }
        scrubbing = false
        target = position
        autoPlay = resume
        if let player {
            seek(target)
            if resume { playing = true; player.play() }
        } else if request == nil { start(item,source:source,play:resume) }
        resume = false
    }
    private func seek(_ time:Double) {
        guard let current = player else { return }
        target = time
        seeking = true
        seekVersion &+= 1
        let serial = seekVersion
        current.seek(to:CMTime(seconds:time,preferredTimescale:600),toleranceBefore:.zero,toleranceAfter:.zero) { [weak self,weak current] _ in
            DispatchQueue.main.async {
                guard let self, let current, current === self.player, serial == self.seekVersion else { return }
                self.seeking = false
            }
        }
    }

    func pause() {
        guard id != nil else { return }
        request?.cancel()
        request = nil
        player?.pause()
        playing = false
        waiting = false
        fraction = nil
        autoPlay = false
        scrubbing = false
        resume = false
    }
    private func error(_ message:String) {
        let saved = (id,duration)
        stop()
        id = saved.0
        duration = saved.1
        failure = message
    }
    func stop() {
        guard id != nil || player != nil || request != nil else { return }
        pause()
        timer?.invalidate()
        timer = nil
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        if let errorObserver { NotificationCenter.default.removeObserver(errorObserver) }
        endObserver = nil
        errorObserver = nil
        player?.currentItem?.cancelPendingSeeks()
        player?.replaceCurrentItem(with:nil)
        player = nil
        seeking = false
        showLayer = false
        position = 0
        target = 0
        duration = 0
        id = nil
        failure = nil
    }
}

func clockText(_ value:Double) -> String {
    let time = value.isFinite ? max(0,Int(min(86400000,value))) : 0
    return time >= 3600 ? String(format:"%d:%02d:%02d",time/3600,time/60%60,time%60) : String(format:"%d:%02d",time/60,time%60)
}
