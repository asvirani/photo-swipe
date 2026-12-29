import SwiftUI
import AVFoundation
import AppKit

final class VideoCanvas: NSView {
    let picture = AVPlayerLayer()
    override init(frame:NSRect) {
        super.init(frame:frame)
        picture.videoGravity = .resizeAspect
        picture.backgroundColor = NSColor.black.cgColor
        layer = picture
        wantsLayer = true
    }
    required init?(coder:NSCoder) { fatalError("Programmatic video view") }
    override func hitTest(_ point:NSPoint) -> NSView? { nil }
}

struct PlayerDisplay: NSViewRepresentable {
    let player: AVPlayer
    func makeNSView(context:Context) -> VideoCanvas { VideoCanvas(frame:.zero) }
    func updateNSView(_ view:VideoCanvas,context:Context) {
        if view.picture.player !== player { view.picture.player = player }
    }
    static func dismantleNSView(_ view:VideoCanvas,coordinator:()) { view.picture.player = nil }
}

struct MediaPicture: View {
    @ObservedObject var playback: Playback
    let frame: Preview
    var body: some View {
        ZStack {
            Image(nsImage:frame.image).resizable().interpolation(.high)
            if frame.item.video, playback.id == frame.item.id, let player = playback.player {
                PlayerDisplay(player:player).opacity(playback.showLayer ? 1:0)
            }
        }.allowsHitTesting(false)
    }
}

// A dedicated mouse control outside the swipe surface. Scrubbing cannot start a swipe.
final class TimelineSlider: NSSlider {
    var onStart:(() -> Void)?
    var onMove:((Double) -> Void)?
    var onFinish:(() -> Void)?
    override var acceptsFirstResponder:Bool { false }
    override func mouseDown(with event:NSEvent) {
        guard isEnabled else { return }
        let end = onFinish
        onStart?()
        super.mouseDown(with:event)
        end?()
    }
    @objc func slide() { onMove?(doubleValue) }
}

struct Timeline: NSViewRepresentable {
    @ObservedObject var playback: Playback
    let model: Session
    let id: String
    func makeNSView(context:Context) -> TimelineSlider {
        let slider = TimelineSlider()
        slider.minValue = 0
        slider.isContinuous = true
        slider.trackFillColor = NSColor(red:0.43,green:0.92,blue:0.77,alpha:1)
        slider.target = slider
        slider.action = #selector(TimelineSlider.slide)
        slider.setAccessibilityLabel("Video position")
        return slider
    }
    func updateNSView(_ slider:TimelineSlider,context:Context) {
        slider.maxValue = max(playback.duration,0.001)
        slider.isEnabled = playback.duration > 0 && model.ticket?.id == id
        if !playback.scrubbing { slider.doubleValue = playback.position }
        slider.onStart = { [weak model] in
            if model?.ticket?.id == id { model?.playback.beginScrub() }
        }
        slider.onMove = { [weak model] time in
            if model?.ticket?.id == id { model?.playback.scrub(to:time) }
        }
        slider.onFinish = { [weak model] in model?.finishScrub(id) }
    }
}

struct Transport: View {
    @ObservedObject var model: Session
    @ObservedObject var playback: Playback
    let item: Shot

    var body: some View {
        let ticket = model.ticket
        let running = playback.playing || playback.waiting
        VStack(spacing:5) {
            if let problem = playback.failure {
                Text(problem).foregroundStyle(Color.rose).font(.system(size:12)).lineLimit(2).help(problem)
            }
            HStack(spacing:12) {
                Button { model.togglePlayback(ticket) } label: {
                    HStack(spacing:7) {
                        Image(systemName:running ? "pause.fill":"play.fill")
                        Text(running ? (playback.playing ? "Pause":"Cancel") : (playback.failure == nil ? "Play":"Retry"))
                    }.font(.system(size:13,weight:.semibold)).frame(width:88,height:32)
                }.buttonStyle(SurfaceStyle(background:.sea,ink:.canvas,radius:9)).help("Play or pause (Space)")
                Text(clockText(playback.position))
                Timeline(playback:playback,model:model,id:item.id).frame(minWidth:140).frame(height:22)
                Text(clockText(playback.duration))
                ToolButton(symbol: playback.muted ? "speaker.slash.fill":"speaker.wave.2.fill",
                           hint:playback.muted ? "Unmute video":"Mute video") { playback.mute() }
                if playback.waiting {
                    ProgressView().controlSize(.small)
                    Text(playback.fraction.map { "iCloud \(Int($0*100))%" } ?? "Loading…")
                } else {
                    Text("Space").font(.system(size:11,weight:.medium)).padding(.vertical,4).padding(.horizontal,7)
                        .background(.white.opacity(0.07),in:RoundedRectangle(cornerRadius:5))
                }
            }.font(.system(size:12,weight:.medium)).monospacedDigit().foregroundStyle(Color.secondaryText)
        }.frame(maxWidth:780).padding(.horizontal,18).padding(.top,8).disabled(model.ticket == nil)
    }
}
