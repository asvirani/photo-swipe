import SwiftUI
import AppKit

final class Input: ObservableObject {
    let model: Session
    @Published private(set) var motion: Motion?
    private var origin: NSPoint?
    private var mouseTicket: Ticket?
    private var pressedAt: TimeInterval = 0
    private var singleClick = false
    private weak var window: NSWindow?
    private var monitor: Any?
    private var observers: [NSObjectProtocol] = []
    private var held = Set<UInt16>()
    private var menus = Set<ObjectIdentifier>()
    private var acceptKeysAfter: TimeInterval = 0

    init(_ model: Session) { self.model = model }

    private var focused: Bool {
        #if !CAPTURE
        guard window?.isKeyWindow == true, NSApp.isActive else { return false }
        #endif
        return menus.isEmpty && window?.attachedSheet == nil && NSApp.modalWindow == nil
    }

    func install(on window: NSWindow) {
        self.window = window
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .keyDown, .keyUp]) { [weak self] event in
            guard let self else { return event }
            if event.type == .leftMouseDown {
                self.mouseTicket = nil
                self.singleClick = false
                self.cancel()
                if self.focused, event.window === window {
                    self.mouseTicket = self.model.ticket
                    self.singleClick = event.clickCount == 1
                    self.pressedAt = event.timestamp
                }
                return event
            }
            if event.type == .keyUp {
                self.held.remove(event.keyCode)
                return event
            }
            guard event.window === window, self.focused, self.model.active, event.timestamp >= self.acceptKeysAfter,
                  !self.model.overlayOpen, !self.model.playback.scrubbing else { return event }
            if event.keyCode == 53, self.motion != nil { self.cancel(); return nil }
            guard self.motion == nil else { return event }
            let flags = event.modifierFlags.intersection([.command,.control,.shift,.option])
            let action: Action
            switch (event.keyCode, flags) {
            case (49, []):
                guard self.model.preview?.item.video == true, let ticket = self.model.ticket else { return event }
                if !event.isARepeat, self.held.insert(49).inserted, self.model.gate.canStart(ticket,at:event.timestamp) {
                    self.model.togglePlayback(ticket)
                }
                return nil
            case (124, []): action = .keep
            case (123, []): action = .delete
            case (6, .command):
                if !event.isARepeat { self.model.undoKeep() }
                return nil
            default: return event
            }
            guard self.model.phase == .ready else { return event }
            // NSEvent flags hardware autorepeats. A key-up latch also rejects
            // duplicate down events with the repeat flag missing.
            guard !event.isARepeat, self.held.insert(event.keyCode).inserted else { return nil }
            if let ticket = self.model.ticket {
                _ = self.model.act(action, on: ticket, started: event.timestamp, repeated: event.isARepeat)
            }
            return nil
        }
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: NSWindow.didResignKeyNotification, object: window, queue: .main) { [weak self] _ in
            self?.model.playback.pause()
            self?.interrupt()
        })
        observers.append(center.addObserver(forName: NSWindow.didBecomeKeyNotification, object: window, queue: .main) { [weak self] _ in
            self?.acceptKeysAfter = ProcessInfo.processInfo.systemUptime
        })
        observers.append(center.addObserver(forName:NSMenu.didBeginTrackingNotification,object:nil,queue:.main) { [weak self] note in
            if let menu = note.object as? NSMenu { self?.menus.insert(ObjectIdentifier(menu)) }
            self?.interrupt()
        })
        observers.append(center.addObserver(forName:NSMenu.didEndTrackingNotification,object:nil,queue:.main) { [weak self] note in
            if let menu = note.object as? NSMenu { self?.menus.remove(ObjectIdentifier(menu)) }
            self?.acceptKeysAfter = ProcessInfo.processInfo.systemUptime
        })
    }

    private func interrupt() {
        cancel()
        mouseTicket = nil
        held.removeAll()
    }

    func button(_ action: Action, ticket: Ticket?) {
        guard focused, motion == nil, let ticket, ticket == model.ticket else { return }
        if let event = NSApp.currentEvent {
            if event.type == .leftMouseUp || event.type == .leftMouseDown || event.type == .leftMouseDragged {
                guard ticket == mouseTicket, singleClick, event.clickCount == 1 else { return }
                mouseTicket = nil
                model.act(action, on: ticket, started: pressedAt)
                return
            }
            if event.type == .keyDown || event.type == .keyUp {
                model.act(action, on: ticket, started: event.timestamp, repeated: event.isARepeat)
                return
            }
        }
        model.act(action, on: ticket, started: ProcessInfo.processInfo.systemUptime)
    }

    func cancel() {
        origin = nil
        if motion != nil { motion = nil }
    }

    func begin(_ event: NSEvent, in view: NSView, mouse: Bool) {
        cancel()
        guard focused, !model.playback.scrubbing, let ticket = model.ticket, model.gate.canStart(ticket, at: event.timestamp),
              view.bounds.contains(view.convert(event.locationInWindow, from: nil)),
              event.modifierFlags.intersection([.command,.option,.control,.shift]).isEmpty else { return }
        if mouse {
            guard event.clickCount == 1, ticket == mouseTicket else { return }
            origin = event.locationInWindow
        }
        motion = Motion(ticket: ticket, started: event.timestamp, width: view.bounds.width)
    }

    func drag(_ event: NSEvent) {
        guard let start = origin, var value = motion else { return }
        value.move(to: event.locationInWindow.x - start.x, event.locationInWindow.y - start.y, at: event.timestamp)
        motion = value
    }

    func scroll(_ event: NSEvent, in view: NSView) {
        guard origin == nil else { return }
        guard event.hasPreciseScrollingDeltas, event.momentumPhase.isEmpty, !event.phase.isEmpty else {
            cancel()
            return
        }
        if event.phase.contains(.cancelled) { cancel(); return }
        if event.phase.contains(.began) { begin(event, in: view, mouse: false) }
        guard var value = motion else { return }
        let dx = Motion.fingerDelta(event.scrollingDeltaX, inverted: event.isDirectionInvertedFromDevice)
        value.move(to: value.x + dx, value.y + event.scrollingDeltaY, at: event.timestamp)
        motion = value
        if event.phase.contains(.ended) { end(event, mouse: false) }
    }

    func end(_ event: NSEvent, mouse: Bool) {
        guard mouse == (origin != nil) else { return }
        if mouse { drag(event) }
        let completed = motion
        cancel()
        guard focused, let completed, let action = completed.finish(at: event.timestamp),
              event.modifierFlags.intersection([.command,.option,.control,.shift]).isEmpty else { return }
        model.act(action, on: completed.ticket, started: completed.started)
    }
}

final class PhotoSurface: NSView {
    #if CAPTURE
    // The test panel stays inactive. AppKit can otherwise swallow a posted
    // mouse-down as an activation click before the surface sees it.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    #endif
    weak var router: Input?
    override var mouseDownCanMoveWindow: Bool { false }
    override func mouseDown(with event: NSEvent) { router?.begin(event, in: self, mouse: true) }
    override func mouseDragged(with event: NSEvent) { router?.drag(event) }
    override func mouseUp(with event: NSEvent) { router?.end(event, mouse: true) }
    override func scrollWheel(with event: NSEvent) { router?.scroll(event, in: self) }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
}

struct TouchArea: NSViewRepresentable {
    let input: Input
    func makeNSView(context: Context) -> PhotoSurface {
        let view = PhotoSurface()
        view.router = input
        return view
    }
    func updateNSView(_ view: PhotoSurface, context: Context) { view.router = input }
}
