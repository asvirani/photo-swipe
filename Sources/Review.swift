import SwiftUI

struct Review: View {
    @ObservedObject var model: Session
    let input: Input
    var body: some View {
        VStack(spacing: 0) {
            Header(model: model)
            GeometryReader { geo in
                ZStack {
                    switch model.phase {
                    case .fetching:
                        busy("Finding photos and videos…")
                    case .loading:
                        VStack(spacing: 18) {
                            busy("Loading preview…")
                            SmallButton(text:"Skip for now") { model.skip() }
                        }
                    case .unavailable(let error):
                        VStack(spacing: 20) {
                            Empty(symbol: "photo.badge.exclamationmark", title: "Preview unavailable", text: error)
                            HStack {
                                SmallButton(text:"Skip for now") { model.skip() }
                                SmallButton(text:"Reload item",primary:true) { model.retry() }
                            }
                        }
                    case .libraryError(let error):
                        VStack(spacing: 20) {
                            Empty(symbol:"exclamationmark.icloud",title:"Couldn’t open Photos",text:error)
                            SmallButton(text:"Refresh",primary:true) { model.refresh() }
                        }
                    case .done:
                        summary
                    case .ready, .deleting:
                        if let frame = model.preview {
                            PhotoView(model:model,input:input,frame:frame,size:geo.size)
                        }
                    default: EmptyView()
                    }
                }.frame(width: geo.size.width, height: geo.size.height)
            }
            .clipped()
            .overlay(alignment:.top) {
                if let tip = model.notice {
                    HStack(spacing: 10) {
                        Image(systemName:tip.warning ? "exclamationmark.triangle.fill" : "info.circle")
                            .foregroundStyle(tip.warning ? Color.rose : .sea)
                        Text(tip.text).fixedSize(horizontal: false,vertical: true)
                        if tip.warning { ToolButton(symbol:"xmark",hint:"Dismiss") { model.dismissNotice() } }
                    }.font(.system(size: 14,weight: .medium))
                        .padding(.horizontal,16).padding(.vertical,10).background(.black.opacity(0.9),in: RoundedRectangle(cornerRadius:13))
                        .overlay(RoundedRectangle(cornerRadius:13).strokeBorder(.white.opacity(0.2)))
                        .shadow(radius:12).frame(maxWidth:600).padding(.top,10)
                }
            }
            if let frame = model.preview, frame.item.video {
                Transport(model:model,playback:model.playback,item:frame.item).id(frame.item.id)
            }
            Footer(model:model,input:input)
        }
        .onChange(of: model.ticket) { _, _ in input.cancel() }
    }

    func busy(_ text: String) -> some View {
        VStack(spacing: 13) { ProgressView().controlSize(.regular); Text(text).foregroundStyle(Color.secondaryText) }
    }

    var summary: some View {
        VStack(spacing: 23) {
            if model.total == 0 {
                Empty(symbol:"rectangle.stack",title:"No matching items",text:"Try another filter or refresh to check for new items.")
            } else {
                Empty(symbol: "checkmark.circle", title:model.pendingHere > 0 ? "Batch pending" : (model.skipped > 0 ? "End of this set" : "All caught up"),
                      text:"\(model.keptCount) kept    ·    \(model.deletedCount) deleted    ·    \(model.pendingHere) pending    ·    \(model.skipped) skipped" + (model.demo ? "\nDemo only. Your library is untouched." : ""))
            }
            HStack(spacing:10) {
                if model.canReviewBatch { SmallButton(text:"Review batch (\(model.pending.count))",primary:true) { model.openBatch() } }
                if model.demo { SmallButton(text:"Restart demo") { model.leave(); model.start(Samples()) } }
                if model.canReset { SmallButton(text:"Review Kept") { model.resetPrompt = true } }
                SmallButton(text:"Refresh",primary:true) { model.refresh() }
            }
        }
    }
}

struct Header: View {
    @ObservedObject var model: Session

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing:7) {
                HStack(spacing: 7) {
                    ToolButton(symbol:"chevron.left",hint:model.demo ? "Leave demo" : "Return to welcome screen") { model.leave() }
                    Text("Photo Swipe").font(.system(size:17,weight:.bold,design:.rounded)).tracking(-0.5)
                    if model.demo || model.limited {
                        Text(model.demo ? "Demo" : "Limited").font(.system(size:11,weight:.bold))
                            .foregroundStyle(Color.sea).padding(.horizontal,8).padding(.vertical,4)
                            .background(Color.sea.opacity(0.12),in:Capsule())
                    }
                }
                Spacer(minLength:2)
                filters
                Spacer(minLength:2)
                HStack(spacing:4) {
                    ToolButton(symbol:"arrow.clockwise",hint:"Refresh library") { model.refresh() }
                    ToolButton(symbol:"questionmark.circle",hint:"How to use Photo Swipe") { model.help = true }
                    Menu {
                        Button(model.undoQueued ? "Undo Queue" : "Undo Keep") { model.undoKeep() }.disabled(!model.canUndo)
                        Button("Review Kept…") { model.resetPrompt = true }.disabled(!model.canReset)
                        if model.demo {
                            Divider()
                            Menu("Simulate Delete") {
                                Button(model.sampleResult == .success ? "✓ Success" : "Success") { model.useDemoResult(.success) }
                                Button(model.sampleResult == .cancelled ? "✓ Cancel" : "Cancel") { model.useDemoResult(.cancelled) }
                                Button(isFailure ? "✓ Error" : "Error") { model.useDemoResult(.failure("Simulated Photos error.")) }
                            }
                        }
                        Divider()
                        Button(model.demo ? "Leave Demo" : "Return to Welcome") { model.leave() }
                    } label: {
                        Image(systemName:"ellipsis.circle").font(.system(size:16,weight:.medium)).foregroundStyle(Color.secondaryText).frame(width:30,height:34)
                    }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("More options").accessibilityLabel("More options")
                }
            }.disabled(model.busy)
            HStack(spacing:12) {
                HStack(spacing:2) {
                    modeButton(.direct)
                    modeButton(.batch)
                }.padding(2).background(.white.opacity(0.06),in:RoundedRectangle(cornerRadius:9))
                    .disabled(model.busy)
                Text("\(model.reviewed.formatted()) reviewed")
                GeometryReader { geo in
                    ZStack(alignment:.leading) {
                        Capsule().fill(.white.opacity(0.10))
                        Capsule().fill(Color.sea).frame(width:geo.size.width * CGFloat(model.reviewed)/CGFloat(max(1,model.total)))
                    }
                }.frame(height:3)
                Text("\(model.remaining.formatted()) left")
                if model.batching || !model.pending.isEmpty {
                    Button { model.openBatch() } label: {
                        Label("Review batch · \(model.pending.count)",systemImage:"square.stack.3d.up")
                            .font(.system(size:12,weight:.semibold)).padding(.horizontal,10).frame(height:27)
                    }.buttonStyle(SurfaceStyle(background:.sea.opacity(0.12),ink:.sea,radius:8))
                        .disabled(!model.canReviewBatch)
                } else if model.canReset {
                    Button { model.resetPrompt = true } label: {
                        Label("Review Kept",systemImage:"arrow.counterclockwise")
                            .font(.system(size:12,weight:.semibold)).padding(.horizontal,10).frame(height:27)
                    }.buttonStyle(SurfaceStyle(ink:.secondaryText,radius:8))
                }
            }.font(.system(size:12,weight:.medium)).monospacedDigit().foregroundStyle(Color.subtle)
                .padding(.horizontal,8)
        }.padding(.horizontal,20).padding(.top,8).padding(.bottom,10)
    }

    func modeButton(_ choice:DeleteMode) -> some View {
        let selected = model.mode == choice
        let color:Color = choice == .direct ? .rose:.sea
        return Button { model.setMode(choice) } label: {
            Label(choice.rawValue,systemImage:choice == .direct ? "trash" : "square.stack")
                .font(.system(size:12,weight:.semibold)).padding(.horizontal,10).frame(height:25)
        }.buttonStyle(SurfaceStyle(background:selected ? color.opacity(0.14):.clear,
                                  ink:selected ? color:.secondaryText,radius:7,outline:.clear))
            .accessibilityAddTraits(selected ? .isSelected:[])
            .help(choice == .direct ? "Left requests deletion immediately" : "Left queues an item for batch review")
    }

    var filters: some View {
                HStack(spacing: 12) {
                    HStack(spacing:2) {
                        ForEach(Grouping.allCases, id:\.self) { group in
                            let selected = model.filter.group == group
                            Button {
                                model.choose(Filter(group:group, period:model.filter.period))
                            } label: {
                                Label(group.rawValue,systemImage:group == .library ? "photo.stack" : (group == .videos ? "film" : "camera.viewfinder"))
                                    .font(.system(size:13,weight:.semibold)).frame(height:29).padding(.horizontal,10)
                            }.buttonStyle(SurfaceStyle(background:selected ? .white.opacity(0.14):.clear,
                                                       ink:selected ? .white:.secondaryText, radius:8,outline:selected ? .white.opacity(0.06):.clear))
                                .accessibilityAddTraits(selected ? .isSelected : [])
                        }
                    }.padding(3).background(.white.opacity(0.06),in:RoundedRectangle(cornerRadius:11))
                    Menu {
                        ForEach(Period.allCases,id:\.self) { period in
                            Button {
                                model.choose(Filter(group:model.filter.group, period:period))
                            } label: {
                                if model.filter.period == period { Label(period.rawValue,systemImage:"checkmark") }
                                else { Text(period.rawValue) }
                            }
                        }
                    } label: {
                        HStack(spacing:7) {
                            Image(systemName:"calendar")
                            Text(model.filter.period.rawValue)
                            Image(systemName:"chevron.down").font(.system(size:10,weight:.bold)).foregroundStyle(Color.subtle)
                        }.font(.system(size:13,weight:.medium)).padding(.horizontal,10).frame(height:35)
                            .background(.white.opacity(0.065),in:RoundedRectangle(cornerRadius:11))
                    }.menuStyle(.borderlessButton).menuIndicator(.visible).fixedSize()
                }
    }

    var isFailure: Bool { if case .failure = model.sampleResult { return true }; return false }
}

struct PhotoView: View {
    @ObservedObject var model: Session
    @ObservedObject var input: Input
    let frame: Preview
    let size: CGSize
    @Environment(\.accessibilityReduceMotion) var reduced
    var body: some View {
        let image = frame.image
        let ratio = min((size.width-54)/max(1,image.size.width),(size.height-6)/max(1,image.size.height))
        let w = max(1,image.size.width*ratio), h = max(1,image.size.height*ratio)
        let drag = input.motion
        let distance = drag?.invalid == true ? 0 : (drag?.x ?? 0)
        let progress = min(1,abs(distance)/(drag?.threshold ?? 1))
        let offset = min(175,max(-175,distance*0.8))
        let left = distance < 0
        let color: Color = left ? .rose:.sea
        let blocked = left && model.protected != nil
        ZStack {
            MediaPicture(playback:model.playback,frame:frame).frame(width:w,height:h)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay {
                    RoundedRectangle(cornerRadius:10).strokeBorder(progress > 0.05 ? color.opacity(progress) : .white.opacity(0.07),
                                                                 lineWidth:progress > 0.05 ? 4:1)
                }
                .rotationEffect(.degrees(reduced ? 0 : offset/62))
                .offset(x:reduced ? 0 : offset)
                .animation(drag == nil && !reduced ? .easeOut(duration:0.14):nil,value:offset)
                .shadow(color:.black.opacity(0.35),radius:12,y:3)
                .accessibilityLabel("Current \(frame.item.kind)")
            if model.phase == .ready {
                TouchArea(input:input).frame(width:w,height:h)
            }
            if progress > 0.09 {
                let action = left ? (model.batching ? "queue" : "delete") : "keep"
                let message = blocked ? "Protected" : (drag?.armed == true ? "Release to \(action)" : "Swipe to \(action)")
                Label(message,systemImage:blocked ? "lock.fill" : (left ? "trash.fill":"checkmark"))
                    .font(.system(size:17, weight:.bold,design:.rounded)).foregroundStyle(Color.canvas)
                    .padding(.horizontal,22).padding(.vertical,14).background(color,in:Capsule())
                    .shadow(color:.black.opacity(0.5),radius:12,y:5)
                    .opacity(0.65+0.35*progress).allowsHitTesting(false)
            } else if model.phase == .deleting {
                HStack(spacing:12) {
                    ProgressView().controlSize(.small)
                    Text(model.demo ? "Simulating deletion…" : "Waiting for Photos…")
                }.padding(16).background(.black.opacity(0.85),in:RoundedRectangle(cornerRadius:14))
            }
        }
    }
}

struct Footer: View {
    @ObservedObject var model: Session
    let input: Input
    var body: some View {
        VStack(spacing: 13) {
            ZStack {
                HStack {
                    if let item = model.preview?.item {
                        VStack(alignment:.leading,spacing:5) {
                            HStack(spacing:5) {
                                if item.favorite { Image(systemName:"heart.fill").foregroundStyle(Color.rose) }
                                Text(item.date?.formatted(date:.abbreviated,time:.omitted) ?? "Date unknown")
                            }.font(.system(size:14,weight:.semibold))
                            Text("\(item.kind)  ·  \(item.width) × \(item.height)")
                                .font(.system(size:12)).foregroundStyle(Color.subtle)
                        }.lineLimit(1)
                    }
                    Spacer()
                    Button { model.undoKeep() } label: {
                        Label(model.undoQueued ? "Undo queue" : "Undo keep",systemImage:"arrow.uturn.backward")
                            .font(.system(size:13,weight:.medium)).padding(.horizontal,11).frame(height:34)
                    }.buttonStyle(SurfaceStyle(background:.clear, ink:.secondaryText,radius:9,outline:.clear))
                        .disabled(!model.canUndo).help("Undo the last keep or queue action (⌘Z)")
                }
                HStack(spacing:16) {
                    actionButton(.delete, ticket:model.ticket)
                    actionButton(.keep, ticket:model.ticket)
                }
            }
            Text(hint).font(.system(size:12.5,weight:.medium)).foregroundStyle(Color.subtle)
                .multilineTextAlignment(.center)
        }.padding(.horizontal,28).padding(.top,18).padding(.bottom,17)
    }
    var hint: String {
        if let reason = model.protected { return reason }
        if model.batching { return "Left queues an item. Open Review batch to delete the selected items together." }
        if model.demo { return "Demo only   ·   Swipe left to simulate deletion or right to keep" }
        if model.preview?.item.live == true { return "Deleting a Live Photo removes the still image and its video." }
        return "Swipe left to delete from Photos or right to keep"
    }
    func actionButton(_ action: Action, ticket: Ticket?) -> some View {
        let remove = action == .delete
        let ink: Color = remove ? .rose : .sea
        return Button { input.button(action,ticket:ticket) } label: {
            HStack(spacing:10) {
                Image(systemName:remove ? (model.batching ? "square.stack" : "trash"):"checkmark").font(.system(size:17,weight:.semibold))
                Text(remove ? (model.batching ? "Queue":"Delete"):"Keep").font(.system(size:16,weight:.semibold))
                Text(remove ? "←":"→").font(.system(size:15,weight:.medium)).frame(minWidth:24,minHeight:22)
                    .padding(.horizontal,4).background(ink.opacity(0.10),in:RoundedRectangle(cornerRadius:6))
                    .accessibilityHidden(true)
            }.frame(width:164,height:50)
        }.buttonStyle(SurfaceStyle(background:ink.opacity(0.12),ink:ink,radius:15,outline:ink.opacity(0.21)))
            .disabled(remove ? !model.deletionAllowed : ticket == nil)
            .help(remove ? (model.batching ? "Add this item to the batch (←)" : "Delete this item (←)") : "Keep this item (→)")
    }
}
