import SwiftUI
import AppKit

@main
final class PhotoSwipeApp: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var window: NSWindow!
    #if CAPTURE
    let model = Session(authorize: { callback in DispatchQueue.main.async { callback(.authorized) } },
                        library: { Samples() }, store: { ProgressStore() })
    #else
    let model = Session()
    #endif
    lazy var router = Input(model)

    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = PhotoSwipeApp()
        #if CAPTURE
        app.setActivationPolicy(.accessory)
        #else
        app.setActivationPolicy(.regular)
        #endif
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    @MainActor func applicationDidFinishLaunching(_ notification: Notification) {
        makeMenu()
        let visible = NSScreen.main?.visibleFrame ?? NSRect(x:0,y:0,width:1200,height:850)
        let w = min(1120,max(820,visible.width-80))
        let h = min(792,max(555,visible.height-95))
        #if CAPTURE
        let window = NSPanel(contentRect: NSRect(x:0,y:0,width:w,height:h),
                             styleMask:[.titled,.closable,.nonactivatingPanel],backing:.buffered,defer:false)
        window.alphaValue = 0
        window.ignoresMouseEvents = true
        window.hidesOnDeactivate = false
        #else
        let window = NSWindow(contentRect: NSRect(x:0,y:0,width:w,height:h),
                              styleMask:[.titled,.closable,.miniaturizable,.resizable],backing:.buffered,defer:false)
        #endif
        self.window = window
        window.title = "Photo Swipe"
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.appearance = NSAppearance(named:.darkAqua)
        window.backgroundColor = NSColor(srgbRed:0.060,green:0.066,blue:0.082,alpha:1)
        window.delegate = self
        let root = NSHostingView(rootView:Root(model:model,input:router))
        root.sizingOptions = []
        window.contentView = root
        window.contentMinSize = NSSize(width:820,height:555)
        window.center()
        router.install(on:window)
        let smoke = CommandLine.arguments.contains("--check-demo")
        if smoke || CommandLine.arguments.contains("--demo") { model.start(Samples()) }
        #if CAPTURE
        window.orderBack(nil)
        #else
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps:true)
        #endif
        if smoke {
            DispatchQueue.main.asyncAfter(deadline:.now()+1.0) { [self] in
                let ok = model.demo && model.phase == .ready && model.preview?.image.isValid == true && window.isVisible
                print(ok ? "PASS: Demo window visible, bundled fixture ready" : "FAIL: Demo window")
                if !ok { exit(1) }
                NSApp.terminate(nil)
            }
        }
        #if CAPTURE
        Capture.run(window:window, model:model, router:router)
        #endif
    }

    @MainActor func makeMenu() {
        let bar = NSMenu()
        let app = NSMenu(title:"Photo Swipe")
        app.addItem(withTitle:"About Photo Swipe",action:#selector(NSApplication.orderFrontStandardAboutPanel(_:)),keyEquivalent:"")
        app.addItem(.separator())
        app.addItem(withTitle:"Hide Photo Swipe",action:#selector(NSApplication.hide(_:)),keyEquivalent:"h")
        app.addItem(withTitle:"Quit Photo Swipe",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        let window = NSMenu(title:"Window")
        window.addItem(withTitle:"Close",action:#selector(NSWindow.performClose(_:)),keyEquivalent:"w")
        window.addItem(withTitle:"Minimize",action:#selector(NSWindow.performMiniaturize(_:)),keyEquivalent:"m")
        window.addItem(withTitle:"Zoom",action:#selector(NSWindow.performZoom(_:)),keyEquivalent:"")
        let full = window.addItem(withTitle:"Enter Full Screen",action:#selector(NSWindow.toggleFullScreen(_:)),keyEquivalent:"f")
        full.keyEquivalentModifierMask = [.command,.control]
        let help = NSMenu(title:"Help")
        help.addItem(withTitle:"Photo Swipe Help",action:#selector(guide),keyEquivalent:"?").target = self
        for menu in [app,window,help] {
            let item = NSMenuItem()
            item.submenu = menu
            bar.addItem(item)
        }
        NSApp.mainMenu = bar
        NSApp.windowsMenu = window
    }

    @objc func guide() { if !model.busy && !model.overlayOpen { model.help = true } }
    func windowWillMiniaturize(_ notification:Notification) { model.playback.pause() }
    func applicationWillTerminate(_ notification:Notification) { model.playback.stop() }
    func windowShouldClose(_ sender: NSWindow) -> Bool { model.canClose }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if !model.canClose { NSSound.beep(); return .terminateCancel }
        return .terminateNow
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        #if CAPTURE
        return false // Offscreen diagnostics use a nonactivating panel.
        #else
        return true
        #endif
    }
}
