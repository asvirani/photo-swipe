import SwiftUI

private typealias CardState<Value> = SwiftUI.State<Value>

struct PendingCard: View {
    @ObservedObject var model: Session
    let row: Pending
    @CardState private var image: NSImage?
    @CardState private var status: String?
    @CardState private var requestID = UUID()

    var body: some View {
        VStack(alignment:.leading,spacing:6) {
            Button { model.setSelection(row.id,to:!row.selected) } label: {
                ZStack {
                    Color.black.opacity(0.6)
                    if let image { Image(nsImage:image).resizable().scaledToFit() }
                    else if let status { Text(status).font(.caption).foregroundStyle(Color.secondaryText) }
                    else { ProgressView().controlSize(.small) }
                }.frame(height:110).frame(maxWidth:.infinity)
                    .clipShape(RoundedRectangle(cornerRadius:10))
                    .overlay(alignment:.topLeading) {
                        Image(systemName:row.selected ? "checkmark.circle.fill":"circle")
                            .font(.system(size:21,weight:.semibold)).foregroundStyle(row.selected ? Color.sea:.white)
                            .background(.black.opacity(0.62),in:Circle()).padding(7)
                    }
                    .overlay(alignment:.bottomTrailing) {
                        if row.item.video {
                            Label(clockText(row.item.duration),systemImage:"play.fill").font(.caption)
                                .padding(.horizontal,6).padding(.vertical,3).background(.black.opacity(0.8),in:Capsule()).padding(6)
                        }
                    }.overlay(RoundedRectangle(cornerRadius:10).strokeBorder(row.selected ? Color.sea:.white.opacity(0.12),lineWidth:2))
            }.buttonStyle(.plain).accessibilityLabel((row.selected ? "Deselect " : "Select ") + row.item.kind)
            HStack(spacing:3) {
                VStack(alignment:.leading,spacing:2) {
                    Text(row.item.kind).font(.system(size:12,weight:.semibold))
                    Text(row.item.date?.formatted(date:.abbreviated,time:.omitted) ?? "Date unknown").font(.caption).foregroundStyle(Color.secondaryText)
                }.lineLimit(1)
                Spacer(minLength:0)
                ToolButton(symbol:"xmark",hint:"Remove from batch and return to review") { model.unqueue(row.id) }
            }
        }
        .onAppear {
            let token = UUID()
            requestID = token
            model.batchThumb(row.item) { picture, message in
                guard token == requestID else { return }
                image = picture
                status = message
            }
        }
        .onDisappear { requestID = UUID(); image = nil }
    }
}

struct BatchPanel: View {
    @ObservedObject var model: Session
    var body: some View {
        let chosen = model.chosen
        let verb = model.demo ? "Simulate delete" : "Delete from Photos"
        VStack(alignment:.leading,spacing:14) {
            HStack {
                Text("Review batch").font(.system(size:23,weight:.bold,design:.rounded))
                Text("\(model.pending.count) pending").font(.system(size:13,weight:.medium)).foregroundStyle(Color.secondaryText)
                Spacer()
                Button("Select all") { model.setSelection(nil,to:true) }
                Button("Deselect all") { model.setSelection(nil,to:false) }
            }.disabled(model.committing)
            Text("Click a preview to select or deselect it. Use × to return an item to review. Unselected items stay pending across filters.")
                .foregroundStyle(Color.secondaryText).font(.system(size:13)).fixedSize(horizontal:false,vertical:true)
            ScrollView {
                LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:14),count:4),spacing:13) {
                    ForEach(model.pending) { row in PendingCard(model:model,row:row) }
                }.padding(.vertical,4)
            }.frame(height:260).disabled(model.committing)
            if let message = model.batchError {
                Text(message).foregroundStyle(Color.rose).font(.system(size:13)).lineLimit(3).help(message)
            } else {
                Text(model.demo ? "Demo only. Your library won’t change." : "Deletion affects iCloud devices and Shared Library participants. Photos may ask for confirmation.")
                    .foregroundStyle(Color.secondaryText).font(.system(size:13)).fixedSize(horizontal:false,vertical:true)
            }
            HStack {
                SmallButton(text:"Back to review") { model.closeBatch() }
                Spacer()
                if model.committing { ProgressView().controlSize(.small); Text("Waiting for Photos…") }
                else {
                    Button { model.commitBatch(chosen) } label: {
                        Label("\(verb) (\(chosen.count))",systemImage:"trash")
                            .font(.system(size:14,weight:.semibold)).padding(.horizontal,18).frame(height:39)
                    }.buttonStyle(SurfaceStyle(background:.rose,ink:.canvas,radius:10)).disabled(chosen.isEmpty)
                }
            }.disabled(model.committing)
        }.padding(24).frame(width:735).background(Color.panel)
            .interactiveDismissDisabled(model.committing).onExitCommand { model.closeBatch() }
    }
}
