// This diagnostic build draws only its own NSHostingView into memory.
import AppKit
import SwiftUI
import AVFoundation

// Local AppKit event fixtures. They go only to the sample PhotoSurface.
final class TrackpadSample: NSEvent {
    var dx: CGFloat = 0
    var dy: CGFloat = 0
    var swipePhase: NSEvent.Phase = []
    var momentum: NSEvent.Phase = []
    var position: NSPoint = .zero
    var natural = true
    override var type: NSEvent.EventType { .scrollWheel }
    override var hasPreciseScrollingDeltas: Bool { true }
    override var scrollingDeltaX: CGFloat { dx }
    override var scrollingDeltaY: CGFloat { dy }
    override var isDirectionInvertedFromDevice: Bool { natural }
    override var momentumPhase: NSEvent.Phase { momentum }
    override var phase: NSEvent.Phase { swipePhase }
    override var modifierFlags: NSEvent.ModifierFlags { [] }
    override var timestamp: TimeInterval { ProcessInfo.processInfo.systemUptime }
    override var locationInWindow: NSPoint { position }
}

@MainActor enum Capture {
    static func run(window:NSWindow,model:Session,router:Input) {
        let root = window.contentView!
        func shot(_ name:String) {
            root.layoutSubtreeIfNeeded()
            guard let rep = root.bitmapImageRepForCachingDisplay(in:root.bounds) else { fatalError() }
            root.cacheDisplay(in:root.bounds,to:rep)
            try! rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:CommandLine.arguments[1]+"/"+name+".png"))
            print(name,root.bounds,model.phase,model.preview?.item.id ?? "-")
        }
        func after(_ t:Double,_ f:@MainActor @escaping () -> Void) { DispatchQueue.main.asyncAfter(deadline:.now()+t, execute:{ f() }) }
        if CommandLine.arguments.contains("--input-test") || CommandLine.arguments.contains("--media-test") {
            exercise(window:window, model:model)
            return
        }
        after(0.9) { shot("welcome"); model.start(Samples()) }
        after(1.35) { shot("review"); model.choose(Filter(group:.screenshots)) }
        after(1.75) { shot("portrait"); window.setContentSize(NSSize(width:820,height:555)) }
        after(2.2) { shot("compact"); model.choose(Filter(group:.videos)) }
        after(2.7) { shot("video"); model.setMode(.batch) }
        after(3.2) { model.act(.delete,on:model.ticket!,started:ProcessInfo.processInfo.systemUptime); model.choose(Filter()) }
        after(3.9) { model.act(.delete,on:model.ticket!,started:ProcessInfo.processInfo.systemUptime); model.openBatch() }
        after(4.7) {
            if let sheet = window.attachedSheet?.contentView {
                let bitmap = sheet.bitmapImageRepForCachingDisplay(in:sheet.bounds)!
                sheet.cacheDisplay(in:sheet.bounds,to:bitmap)
                try! bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:CommandLine.arguments[1]+"/batch.png"))
            }
            model.closeBatch()
        }
        after(5.3) { shot("pending"); model.leave() }
        after(6.1) { shot("welcomeSmall"); NSApp.terminate(nil) }
    }

    static func exercise(window:NSWindow,model:Session) {
        let activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiatedAllowingIdleSystemSleep,.latencyCritical],reason:"Fixture input checks")
        let bounds = window.contentView!.bounds
        let center = bounds.midX
        var failures = 0
        var steps = [(Double, @MainActor () -> Void)]()
        func after(_ t:Double, _ f:@MainActor @escaping () -> Void) {
            steps.append((t, f))
        }
        func next() {
            guard !steps.isEmpty else { return }
            let (t, f) = steps.removeFirst()
            DispatchQueue.main.asyncAfter(deadline:.now()+t) { f(); next() }
        }
        func key(_ code:UInt16, _ text:String, _ flags:NSEvent.ModifierFlags = [], repeatKey:Bool = false, up:Bool = false) {
            let event=NSEvent.keyEvent(with:up ? .keyUp : .keyDown, location:.zero, modifierFlags:flags,
                timestamp:ProcessInfo.processInfo.systemUptime, windowNumber:window.windowNumber, context:nil,
                characters:text, charactersIgnoringModifiers:text, isARepeat:repeatKey,keyCode:code)!
            NSApp.postEvent(event,atStart:false)
        }
        func arrow(_ left:Bool, repeatKey:Bool = false, up:Bool = false) {
            key(left ? 123:124, left ? "\u{f702}":"\u{f703}", [.numericPad,.function],repeatKey:repeatKey,up:up)
        }
        func move(_ type:NSEvent.EventType, _ x:CGFloat, y:CGFloat? = nil, clicks:Int = 1) {
            let event=NSEvent.mouseEvent(with:type, location:NSPoint(x:x,y:y ?? bounds.midY),modifierFlags:[],
                timestamp:ProcessInfo.processInfo.systemUptime, windowNumber:window.windowNumber, context:nil,
                eventNumber:1,clickCount:clicks,pressure:1)!
            NSApp.postEvent(event, atStart:false)
        }
        func check(_ text:String, _ value:Bool) {
            print(value ? "PASS" : "FAIL",text,model.phase,model.preview?.item.id ?? "-", model.notice?.text ?? "")
            if !value { failures += 1 }
        }
        func surface(_ view:NSView) -> PhotoSurface? {
            if let target=view as? PhotoSurface { return target }
            for child in view.subviews {
                if let target=surface(child) { return target }
            }
            return nil
        }
        func scroll(_ phase:NSEvent.Phase,_ dx:CGFloat, natural:Bool=true, inertia:Bool=false, outside:Bool=false) {
            guard let area=surface(window.contentView!) else { check("missing surface",false); return }
            let event=TrackpadSample()
            event.dx=dx
            event.swipePhase=phase
            event.natural=natural
            if inertia { event.momentum = .changed }
            event.position = outside ? .zero : NSPoint(x:bounds.midX,y:bounds.midY)
            area.scrollWheel(with:event)
        }
        if CommandLine.arguments.contains("--media-test") {
            let player = model.playback
            func space() { key(49," "); key(49," ",up:true) }
            func videoDisplay(_ view:NSView) -> VideoCanvas? {
                if let target=view as? VideoCanvas { return target }
                for child in view.subviews { if let target=videoDisplay(child) { return target } }
                return nil
            }
            model.connect()
            after(0.40) {
                check("fresh upgrade defaults",model.filter == Filter(group:.library,period:.all) && model.total==6 && !model.batching)
                model.choose(Filter(group:.videos))
            }
            after(0.6) {
                check("video poster and duration",model.ticket?.id=="Swing" && model.preview?.item.video==true && player.duration==6)
                space()
            }
            after(1.35) {
                check("AVPlayer starts with Space",player.playing && player.player?.currentItem?.status == .readyToPlay && player.position > 0.1)
                let display=videoDisplay(window.contentView!)
                check("AVPlayerLayer attached",display?.picture.player === player.player && player.showLayer)
                print("elapsed",player.position,"layer frame",display?.picture.isReadyForDisplay as Any,"failure",player.failure as Any)
                space()
            }
            after(0.40) {
                check("pause by Space",!player.playing && player.player?.rate==0)
                player.mute()
                check("unmute paused video", player.player?.isMuted==false)
                player.mute()
                check("mute",player.player?.isMuted==true)
                player.beginScrub()
                player.scrub(to:3.25)
                arrow(true); arrow(true,up:true)
            }
            after(0.21) {
                check("no decision during scrub", model.phase == .ready && model.ticket?.id=="Swing")
                model.finishScrub("Swing")
            }
            after(0.60) {
                check("seek",abs((player.player?.currentTime().seconds ?? 0)-3.25) < 0.2 && !player.scrubbing)
                space()
            }
            after(0.31) { arrow(false); arrow(false,up:true) }
            after(0.4) {
                check("right arrow keep and cleanup",model.phase == .done && model.keptCount==1 && player.player==nil && player.id==nil)
                model.undoKeep()
            }
            after(0.65) { space() }
            after(0.36) { model.choose(Filter(group:.screenshots)) }
            after(0.32) {
                check("switch stops playback",player.id==nil && player.player==nil && model.preview?.item.screenshot==true)
                model.choose(Filter(group:.videos))
            }
            after(0.60) { model.useDemoResult(.cancelled); arrow(true); arrow(true,up:true) }
            after(0.60) {
                check("left video direct cancel",model.ticket?.id=="Swing" && model.notice?.text.contains("canceled")==true)
                model.setMode(.batch)
            }
            after(0.60) { scroll(.began,-75) }
            after(0.11) { scroll(.changed,-180) }
            after(0.10) { scroll(.ended,0) }
            after(0.26) {
                check("left video swipe queues, no delete",model.pending.count==1 && model.pending.first?.item.video==true && model.deletedCount==0)
                model.undoKeep()
            }
            after(0.60) { check("undo queue",model.ticket?.id=="Swing" && model.pending.isEmpty); arrow(true) }
            after(0.60) { model.choose(Filter()); arrow(true,repeatKey:true); arrow(true,up:true) }
            after(0.55) { check("held left queued once",model.pending.count==1 && model.ticket?.id=="Scene0"); arrow(true); arrow(true,up:true) }
            after(0.52) { check("mixed queue",model.pending.count==2 && model.ticket?.id=="Scene3"); model.openBatch() }
            after(0.56) { check("batch sheet",model.batchOpen && window.attachedSheet != nil); arrow(false); arrow(false,up:true); model.commitBatch(model.chosen) }
            after(0.62) { check("mixed cancel",model.batchOpen && model.pending.count==2 && model.batchError != nil); model.useDemoResult(.success); model.commitBatch(model.chosen) }
            after(0.75) {
                check("mixed success",!model.batchOpen && model.pending.isEmpty && model.total==4 && model.ticket?.id=="Scene3")
                model.leave(); model.start(Samples()); model.choose(Filter(group:.videos))
            }
            after(0.70) { move(.leftMouseDown,center) }
            after(0.10) { move(.leftMouseDragged,center+92) }
            after(0.12) { move(.leftMouseDragged,center+220) }
            after(0.14) { move(.leftMouseUp,center+225) }
            after(0.34) {
                check("video mouse drag right",model.keptCount==1 && model.phase == .done)
                model.undoKeep()
            }
            after(0.70) { arrow(true); arrow(true,up:true) }
            after(0.65) {
                check("left video direct success",model.phase == .done && model.deletedCount==1)
                ProcessInfo.processInfo.endActivity(activity)
                if failures>0 { exit(1) }
                print("PASS complete media suite")
                NSApp.terminate(nil)
            }
            next()
            return
        }
        let first="Scene0", second="Scene3"
        model.connect()
        let delegate = NSApp.delegate as! PhotoSwipeApp
        check("can close during authorization", model.phase == .authorizing && delegate.windowShouldClose(window))
        check("can quit during authorization", delegate.applicationShouldTerminate(NSApp) == .terminateNow)
        after(0.65) { check("authorized sample preview",model.demo && model.ticket?.id==first); arrow(false) }
        after(0.25) { check("plain right arrow keeps and advances", model.ticket?.id==second && model.keptCount == 1) }
        after(0.45) { arrow(false,repeatKey:true); arrow(false,repeatKey:true); arrow(false) }
        after(0.20) { check("right held for multiple events",model.ticket?.id==second && model.keptCount == 1); arrow(false,up:true) }
        after(0.10) { key(6,"z",.command) }
        after(0.26) { check("undo",model.ticket?.id==first) }
        after(0.35) { move(.leftMouseDown,center) }
        after(0.09) { move(.leftMouseDragged,center+70) }
        after(0.09) { move(.leftMouseDragged,center+213) }
        after(0.12) { move(.leftMouseUp,center+224) }
        after(0.26) { check("right drag",model.ticket?.id==second); model.undoKeep() }
        after(0.55) { move(.leftMouseDown,center+90,y:71) }
        after(0.11) { move(.leftMouseUp,center+90,y:71) }
        after(0.30) { check("keep button",model.ticket?.id==second); model.undoKeep() }
        after(0.55) { model.useDemoResult(.cancelled); arrow(true) }
        after(0.13) { check("plain left arrow requests deletion",model.phase == .deleting); arrow(true,repeatKey:true) }
        after(0.45) { check("cancel stays on same item",model.ticket?.id==first && model.notice?.text.contains("canceled")==true); arrow(true,up:true) }
        after(0.45) { model.useDemoResult(.failure("Simulated failure")); move(.leftMouseDown,center-90,y:71) }
        after(0.10) { move(.leftMouseUp,center-90,y:71) }
        after(0.12) { check("delete button", model.phase == .deleting) }
        after(0.42) { check("failure stays on same item",model.ticket?.id==first && model.notice?.warning == true); model.dismissNotice() }
        after(0.72) { model.useDemoResult(.success); move(.leftMouseDown,center) }
        after(0.10) { move(.leftMouseDragged,center-88) }
        after(0.10) { move(.leftMouseDragged,center-189) }
        after(0.13) { move(.leftMouseUp,center-203) }
        after(0.12) { check("left drag",model.phase == .deleting); if model.phase == .deleting { arrow(true); arrow(true,up:true) } }
        after(0.46) { check("single removal",model.ticket?.id==second && model.deletedCount==1) }
        after(0.45) { move(.leftMouseDown,center-90,y:71,clicks:2) }
        after(0.10) { move(.leftMouseUp,center-90,y:71,clicks:2) }
        after(0.25) { move(.leftMouseDown,center) }
        after(0.10) { move(.leftMouseDragged,center-120) }
        after(0.12) { move(.leftMouseDragged,center-178) }
        after(0.13) { key(53,"\u{1b}") }
        after(0.10) { move(.leftMouseUp,center-192) }
        after(0.40) { check("ignore double click and escaped drag",model.ticket?.id==second && model.deletedCount==1) }
        let menu = NSMenu()
        after(0.10) { NotificationCenter.default.post(name:NSMenu.didBeginTrackingNotification,object:menu); arrow(true); arrow(false) }
        after(0.30) {
            NotificationCenter.default.post(name:NSMenu.didEndTrackingNotification,object:menu)
            check("ignore keys while menu tracking",model.ticket?.id==second)
            model.help = true
        }
        after(0.50) { arrow(true); arrow(false) }
        after(0.30) { check("ignore keys during sheet",model.position == 1 && model.phase == .ready); model.help=false }
        after(0.65) { arrow(true) }
        after(0.12) { check("left arrow after sheet",model.phase == .deleting); arrow(true,repeatKey:true) }
        after(0.68) { arrow(true,repeatKey:true); arrow(true,repeatKey:true); arrow(true) }
        after(0.52) { check("held left cannot delete successor",model.ticket?.id=="Scene2" && model.deletedCount==2); arrow(true,up:true) }
        after(0.16) { arrow(true); arrow(true,up:true) }
        after(0.55) {
            check("fresh left after key up",model.ticket?.id=="Scene1" && model.deletedCount==3)
            model.leave(); model.start(Samples())
        }
        after(0.60) { scroll(.began,-50,outside:true) }
        after(0.10) { scroll(.changed,-180) }
        after(0.12) { scroll(.ended,0) }
        after(0.18) { check("off-image trackpad ignored",model.ticket?.id==first); scroll(.began,-65) }
        after(0.11) { scroll(.changed,-171) }
        after(0.12) { scroll(.cancelled,0) }
        after(0.16) { check("trackpad cancel",model.ticket?.id==first); scroll(.began,-65,natural:false) }
        after(0.11) { scroll(.changed,-168,natural:false) }
        after(0.12) { scroll(.ended,0,natural:false) }
        after(0.60) { check("trackpad right with natural scrolling off",model.ticket?.id==second); scroll(.began,-114,inertia:true) }
        after(0.10) { scroll(.changed,-115,inertia:true) }
        after(0.12) { scroll(.ended,0,inertia:true) }
        after(0.21) { check("trackpad inertia ignored",model.ticket?.id==second); scroll(.began,-38) }
        after(0.12) { scroll(.changed,-140) }
        after(0.12) { scroll(.ended,0) }
        after(0.51) {
            check("trackpad left with natural scrolling on",model.ticket?.id=="Scene2" && model.deletedCount==1)
            ProcessInfo.processInfo.endActivity(activity)
            if failures>0 { exit(1) }
            print("PASS complete input suite")
            NSApp.terminate(nil)
        }
        next()
    }
}
