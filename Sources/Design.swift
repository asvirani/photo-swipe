import SwiftUI
private typealias LocalState<Value> = SwiftUI.State<Value>

extension Color {
    static let canvas = Color(red: 0.060, green: 0.066, blue: 0.082)
    static let panel = Color(red: 0.105, green: 0.111, blue: 0.132)
    static let sea = Color(red: 0.43, green: 0.92, blue: 0.77)
    static let rose = Color(red: 1.0, green: 0.49, blue: 0.49)
    static let secondaryText = Color(white: 0.73)
    static let subtle = Color(white: 0.64)
}

struct SurfaceStyle: ButtonStyle {
    var background: Color = Color.white.opacity(0.075)
    var ink: Color = .white
    var radius: CGFloat = 12
    var outline: Color = Color.white.opacity(0.08)
    @Environment(\.isEnabled) private var enabled
    @LocalState private var hover = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(ink)
            .background(background)
            .background(hover && enabled ? Color.white.opacity(0.07) : .clear)
            .overlay { if hover && enabled { Color.white.opacity(0.07).allowsHitTesting(false) } }
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(outline))
            .contentShape(RoundedRectangle(cornerRadius: radius))
            .opacity(enabled ? (configuration.isPressed ? 0.66 : 1) : 0.35)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .onHover { hover = $0 }
    }
}

struct ToolButton: View {
    let symbol: String
    let hint: String
    var operation: () -> Void
    var body: some View {
        Button(action: operation) {
            Image(systemName: symbol).font(.system(size: 16,weight: .medium))
                .frame(width: 34, height: 34)
        }
        .buttonStyle(SurfaceStyle(background: .clear, ink: .secondaryText, radius: 9, outline: .clear))
        .help(hint).accessibilityLabel(hint)
    }
}

struct SmallButton: View {
    let text: String
    var primary = false
    var operation: () -> Void
    var body: some View {
        Button(action: operation) {
            Text(text).font(.system(size: 14, weight: .semibold)).padding(.horizontal, 20).frame(height: 39)
        }.buttonStyle(SurfaceStyle(background: primary ? .sea : .white.opacity(0.08), ink: primary ? .canvas : .white, radius: 10))
    }
}

struct Postcards: View {
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @LocalState private var appear = false
    func art(_ key: String, width: CGFloat, height: CGFloat, angle: Double, x: CGFloat, y: CGFloat) -> some View {
        let scene = Bundle.main.url(forResource: key, withExtension: "png").flatMap { NSImage(contentsOf: $0) }
        return Image(nsImage: scene ?? NSImage(size: NSSize(width: 1, height: 1))).resizable().scaledToFill().frame(width: width, height: height)
            .clipShape(RoundedRectangle(cornerRadius: 18))
            .padding(6).background(Color(white: 0.91), in: RoundedRectangle(cornerRadius: 24))
            .shadow(color: .black.opacity(0.55), radius: 28, x: 0, y: 17)
            .rotationEffect(.degrees(appear || reduceMotion ? angle : 0)).offset(x: x, y: y)
    }
    var body: some View {
        ZStack {
            Circle().fill(RadialGradient(colors: [.rose.opacity(0.18), .clear],center: .center,startRadius: 0, endRadius: 254))
                .frame(width: 550, height: 550).offset(x: 0,y: -36)
            art("Scene1", width: 241, height: 330, angle: -15, x: -44, y: -31)
            art("Scene0", width: 265, height: 345, angle: 8, x: 27, y: 11)
            Image(systemName: "checkmark").font(.system(size: 33, weight: .bold, design: .rounded))
                .foregroundStyle(Color.canvas).frame(width: 76, height: 76)
                .background(Color.sea, in: Circle()).overlay(Circle().strokeBorder(.white.opacity(0.3), lineWidth: 2))
                .shadow(color: .black.opacity(0.4),radius: 12,y: 8).offset(x: 126,y: 158)
        }
        .onAppear { withAnimation(.spring(response: 0.55, dampingFraction: 0.8)) { appear = true } }
        .accessibilityHidden(true)
    }
}

struct Welcome: View {
    @ObservedObject var model: Session

    func row(_ symbol: String, _ title: String, _ detail: String, _ tint: Color) -> some View {
        HStack(spacing: 15) {
            Image(systemName: symbol).font(.system(size: 19,weight: .semibold))
                .foregroundStyle(tint).frame(width: 44,height: 44).background(tint.opacity(0.13),in: Circle())
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 16,weight: .semibold))
                Text(detail).font(.system(size: 14)).foregroundStyle(Color.secondaryText)
            }
        }
    }

    var body: some View {
        GeometryReader { proxy in
            let compact = proxy.size.width < 945 || proxy.size.height < 655
            HStack(spacing: compact ? 14 : 52) {
                Postcards().scaleEffect(compact ? 0.79 : 1).frame(width: compact ? 332 : 405)
                VStack(alignment: .leading, spacing: 0) {
                    Text("Photo Swipe").font(.system(size: compact ? 43 : 51, weight: .bold, design: .rounded)).tracking(-1.7)
                    Text("Review photos and videos one at a time from your Apple Photos library.").font(.system(size: 17))
                        .foregroundStyle(Color.secondaryText).lineSpacing(3).fixedSize(horizontal: false,vertical: true)
                        .padding(.top,7)
                    VStack(alignment: .leading, spacing: 16) {
                        row("arrow.right", "Swipe right or press → to keep", "Leave the item in your library and move on.", .sea)
                        row("arrow.left", "Swipe left or press ←", "Delete immediately, or queue in Batch Delete.", .rose)
                    }.padding(.vertical, compact ? 21 : 28)
                    Text("In Immediate mode, left deletes from Apple Photos. iCloud syncs deletions across devices and shared libraries. Items usually go to Recently Deleted.")
                        .font(.system(size: 14)).foregroundStyle(Color.secondaryText)
                        .lineSpacing(4).fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 12) {
                        Button { model.connect() } label: {
                            HStack(spacing: 9) {
                                if model.phase == .authorizing { ProgressView().controlSize(.small) }
                                else { Image(systemName: "photo.on.rectangle.angled") }
                                Text(model.phase == .authorizing ? "Connecting…" : "Connect Photos")
                            }.frame(maxWidth: .infinity).frame(height: 48)
                        }.buttonStyle(SurfaceStyle(background: .sea,ink: .canvas))
                        Button { model.start(Samples()) } label: {
                            Text("Try demo").frame(width: 124,height: 48)
                        }.buttonStyle(SurfaceStyle())
                    }.disabled(model.busy).font(.system(size: 15,weight: .semibold))
                        .padding(.top,compact ? 21 : 29)
                    Label("Progress stays on this Mac. No uploads.",systemImage:"lock")
                        .font(.system(size: 12)).foregroundStyle(Color.subtle).padding(.top,14)
                }.frame(width: compact ? 373 : 394,alignment: .leading)
            }.frame(maxWidth: .infinity,maxHeight: .infinity)
        }
        .overlay(alignment: .topTrailing) {
            ToolButton(symbol: "questionmark.circle",hint: "How to use Photo Swipe") { model.help = true }
                .disabled(model.busy).padding(.trailing, 18).padding(.top, 27)
        }
    }
}

struct Guide: View {
    @ObservedObject var model: Session
    func line(_ symbol: String, _ title: String, _ text: String, _ tint: Color = .secondaryText) -> some View {
        HStack(alignment: .top, spacing: 16) {
            Image(systemName:symbol).frame(width: 24).foregroundStyle(tint).font(.system(size: 19))
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 15,weight: .semibold))
                Text(text).font(.system(size: 13.5)).lineSpacing(3).foregroundStyle(Color.secondaryText).fixedSize(horizontal:false,vertical:true)
            }
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            Text("Using Photo Swipe").font(.system(size: 24,weight: .bold,design: .rounded))
            line("hand.draw","Swipe or use the arrows","Drag on the picture or swipe with two fingers. Wait for the release cue. Slide back or press Esc to cancel. Right keeps. Use ⌘Z to undo the last keep or queue action.")
            line("play.fill","Play videos with Space","Use the timeline to seek and the speaker to turn sound on. Photos can fetch previews and videos from iCloud.")
            line("trash","Immediate   ←","Left asks Photos to delete the entire item, including the video in a Live Photo. Cancel to stay on the item.",.rose)
            line("square.stack","Batch Delete   ←","Left queues the item on this Mac. Use Review batch to select and delete items together. Closing the app never submits a batch.",.sea)
            line("icloud","iCloud Photos","Deletion syncs across devices and affects Shared Library participants. Check Recently Deleted for recovery. Recovery is not guaranteed.")
            line("calendar","Review Kept","Library includes photos and videos. This year uses the capture date. Kept items are skipped across filters. Revisit them in More → Review Kept.")
            HStack { Spacer(); SmallButton(text:"Done",primary:true) { model.help = false }.keyboardShortcut(.defaultAction) }
        }.padding(25).frame(width: 565).background(Color.panel).onExitCommand { model.help = false }
    }
}

struct Empty: View {
    let symbol: String
    let title: String
    let text: String
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 34,weight: .medium)).foregroundStyle(Color.sea).padding(.bottom,6)
            Text(title).font(.system(size: 25,weight: .bold,design: .rounded))
            Text(text).font(.system(size: 15)).lineSpacing(4).foregroundStyle(Color.secondaryText)
                .fixedSize(horizontal:false,vertical:true).frame(maxWidth:445)
        }.multilineTextAlignment(.center)
    }
}

struct Root: View {
    @ObservedObject var model: Session
    let input: Input

    var body: some View {
        ZStack {
            Color.canvas.ignoresSafeArea()
            switch model.phase {
            case .welcome, .authorizing: Welcome(model: model)
            case .denied:
                VStack(spacing: 24) {
                    Empty(symbol: "lock", title: "Photos access is off", text: "In System Settings, open Privacy & Security → Photos and allow Photo Swipe to read and change your library. If access is restricted, you can still use the demo.")
                    HStack {
                        SmallButton(text:"Back") { model.leave() }
                        SmallButton(text:"Open Settings") {
                            if let url = URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Photos") { NSWorkspace.shared.open(url) }
                        }
                        SmallButton(text:"Try again",primary:true) { model.connect() }
                    }
                }
            default: Review(model: model, input: input)
            }
        }
        .frame(maxWidth:.infinity,maxHeight:.infinity)
        .preferredColorScheme(.dark)
        .sheet(isPresented:$model.help) { Guide(model:model) }
        .sheet(isPresented:Binding(get:{model.batchOpen},set:{ if !$0 { model.closeBatch() } })) {
            BatchPanel(model:model)
        }
        .alert("Review kept items in this filter?",isPresented:$model.resetPrompt) {
            Button("Cancel",role:.cancel) {}
            Button("Review again") { model.resetKept() }
        } message: {
            Text("Clears saved keeps for these items across filters on this Mac. It won’t change anything in Photos or restore deleted items.")
        }
    }
}
