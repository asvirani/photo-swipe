import AppKit
import Photos

// Deliberately asynchronous. Tests supply out-of-order, duplicate and erroneous replies.
final class FakeLibrary: Library {
    let demo = true
    var lists: [(ListResult)->Void] = []
    var images: [(PreviewResult)->Void] = []
    var deletes: [(Deletion)->Void] = []
    var requested: [String] = []
    var targets: [Shot] = []
    func cancel() {}
    func list(_ filter: Filter, completion: @escaping (ListResult) -> Void) { lists.append(completion) }
    func load(_ id: String, next: [String], completion: @escaping (PreviewResult) -> Void) {
        requested.append(id)
        images.append(completion)
    }
    var videoRequests: [ClipRequest] = []
    var transactions = [[Shot]]()
    func video(_ item:Shot,request:ClipRequest) { videoRequests.append(request) }
    func thumbnail(_ item:Shot, completion:@escaping (NSImage?,String?) -> Void) { completion(nil,nil) }
    func remove(_ displayed: [Shot], completion: @escaping (Deletion) -> Void) {
        transactions.append(displayed)
        targets.append(contentsOf:displayed)
        deletes.append(completion)
    }
}

func shot(_ id:String, _ date:Date? = Date(timeIntervalSince1970:42), protected:Bool = false, screen:Bool = false) -> Shot {
    Shot(id:id,date:date,revision:Date(timeIntervalSince1970:735),width:400,height:800,screenshot:screen,
         live:false,favorite:false,protection:protected ? "Protected" : nil)
}
func photo(_ id:String, protected:Bool = false) -> PreviewResult {
    .image(Preview(item:shot(id,protected:protected),image:NSImage(size:CGSize(width:40,height:80))))
}

@main enum Tests {
    static var count = 0
    static func expect(_ value:@autoclosure () -> Bool,_ name:String) {
        guard value() else { fatalError("Failed: " + name) }
        count+=1
        print("PASS",name)
    }
    static func main() {
        connections()
        fetchQueries()
        filters()
        batches()
        safety()
        library()
        errors()
        print("PASS: \(count) checks with isolated fixtures")
    }
    static func connections() {
        let fast = FakeLibrary()
        var factories = 0
        var asks = 0
        let connected = Session(authorize: { reply in
            asks += 1
            reply(.authorized)
            reply(.denied)
        }, library: { factories += 1; return fast }, store: { ProgressStore() })
        connected.connect()
        expect(connected.phase == .fetching && !connected.busy && fast.lists.count == 1, "already authorized starts exactly one fetch")
        expect(connected.canClose, "close and quit during list fetch")
        connected.connect(); connected.start(FakeLibrary())
        expect(factories == 1 && asks == 1 && fast.lists.count == 1, "connection cannot be replaced during listing")
        fast.lists[0](.ids(["first","second"]))
        fast.lists[0](.ids(["incorrect"]))
        expect(connected.phase == .loading && fast.requested == ["first"], "preauthorized fetch reached preview request")
        expect(connected.canClose, "close and quit during preview loading")
        fast.images[0](photo("first"))
        expect(connected.phase == .ready && connected.preview?.item.id == "first" && connected.ticket != nil, "preauthorized preview displayed")

        let delayed = FakeLibrary()
        var callbacks = [(PHAuthorizationStatus) -> Void]()
        var now = 100.0
        let model = Session(now:{now}, authorize:{ callbacks.append($0) }, library:{ delayed }, store:{ ProgressStore() })
        model.connect(); model.connect(); model.refresh(); model.start(FakeLibrary()); model.leave()
        expect(model.phase == .authorizing && callbacks.count == 1 && !model.active && delayed.lists.isEmpty, "locked while awaiting permission")
        expect(model.canClose, "close and quit during pending authorization")
        // Match Access.ask's asynchronous main-queue delivery.
        DispatchQueue.main.async { callbacks[0](.authorized) }
        let deadline = Date().addingTimeInterval(1)
        while model.phase == .authorizing && Date()<deadline { RunLoop.main.run(until:Date().addingTimeInterval(0.01)) }
        expect(model.phase == .fetching && !model.busy && delayed.lists.count == 1, "async grant reaches fetch")
        callbacks[0](.authorized); callbacks[0](.denied)
        expect(model.phase == .fetching && delayed.lists.count == 1, "duplicate permission replies ignored")
        delayed.lists[0](.ids(["async"]))
        expect(model.phase == .loading && delayed.requested == ["async"], "async grant requests first preview")
        delayed.images[0](photo("async"))
        expect(model.phase == .ready && model.ticket?.id == "async" && model.preview?.item.id == "async", "async grant shows preview")
        now += 1
        model.act(.delete, on:model.ticket!, started:now)
        expect(!model.canClose, "prevent interruption of a deletion")
        callbacks[0](.authorized); model.connect(); model.start(FakeLibrary()); model.refresh()
        expect(model.phase == .deleting && callbacks.count == 1 && delayed.lists.count == 1, "permission retries cannot interrupt deletion")
        delayed.deletes[0](.cancelled)
        model.leave()
        model.connect()
        callbacks[1](.denied)
        expect(model.phase == .denied && !model.active && !model.busy, "denied does not create a library")
        model.connect()
        callbacks[1](.authorized); callbacks[0](.restricted)
        expect(model.phase == .authorizing && delayed.lists.count == 1, "previous callback cannot complete retry")
        callbacks[2](.limited)
        expect(model.phase == .fetching && model.limited && delayed.lists.count == 2, "limited retry starts list")
        delayed.lists[1](.ids(["retry"]))
        delayed.images.last!(photo("retry"))
        expect(model.phase == .ready && model.preview?.item.id == "retry", "retry preview displayed")
        model.leave(); model.connect(); callbacks[3](.authorized)
        delayed.lists[2](.failure("offline"))
        expect(model.phase == .libraryError("offline") && !model.busy, "list error surfaces after successful connection")
        model.refresh(); delayed.lists[3](.ids([]))
        expect(model.phase == .done && !model.busy, "empty list exits loading")
    }

    static func fetchQueries() {
        // PHFetchOptions and local predicate evaluation only. Never call PHAsset.fetchAssets in tests.
        let current = Date()
        let prior = Calendar.current.dateInterval(of:.year,for:current)!.start.addingTimeInterval(-2)
        let flag = Int(PHAssetMediaSubtype.photoScreenshot.rawValue)
        for group in Grouping.allCases {
            for period in Period.allCases {
                let filter = Filter(group:group,period:period)
                let options = AppleLibrary.fetchOptions(filter)
                let name = group.rawValue + " / " + period.rawValue
                expect(options.sortDescriptors?.first?.key == "creationDate" && options.sortDescriptors?.first?.ascending == false && !options.includeHiddenAssets && !options.includeAllBurstAssets, "PhotoKit options " + name)
                for date in [current, prior] {
                    for (type,subtypes) in [(1,0),(1,flag),(1,flag | 1),(2,0),(2,Int(PHAssetMediaSubtype.videoScreenRecording.rawValue)),(3,0)] {
                        let row:NSDictionary = ["creationDate":date as NSDate,"mediaSubtypes":subtypes,"mediaType":type]
                        let allowed = (group == .library && (type==1 || type==2)) || (group == .screenshots && type==1 && subtypes & flag != 0) || (group == .videos && type==2)
                        let wanted = (period == .all || date == current) && allowed
                        let matches = options.predicate?.evaluate(with:row) ?? true
                        expect(matches == wanted, "fetch predicate " + name)
                    }
                }
            }
        }
    }

    static func filters() {
        let calendar = Calendar(identifier:.gregorian)
        let filter = Filter(group:.screenshots,period:.year)
        let range = filter.interval(now:Date(timeIntervalSince1970:1719250000),calendar:calendar)!
        expect(filter.includes(shot("a",range.start,screen:true),within:range),"includes start of year")
        expect(!filter.includes(shot("a",range.end,screen:true),within:range),"excludes next year")
        expect(!filter.includes(shot("a",range.start.addingTimeInterval(-1),screen:true),within:range),"excludes prior year")
        expect(!filter.includes(shot("a",range.start),within:range),"screenshots filter rejects regular images")
        expect(!filter.includes(shot("a",nil,screen:true),within:range),"unknown date not this year")
        let all=Filter(group:.library,period:.all)
        expect(all.interval()==nil && all.includes(shot("x",nil),within:nil),"all time allows missing dates")
        let sample=Samples()
        var results:[Int]=[]
        for f in [Filter(period:.year),filter,all,Filter(group:.screenshots,period:.all),Filter(group:.videos),Filter(group:.videos,period:.year)] {
            sample.list(f) { if case .ids(let rows) = $0 { results.append(rows.count) } }
        }
        expect(results == [5,1,6,2,1,1],"six demo filter combinations")
        let suite="local.photoswipe.tests."+UUID().uuidString
        let defaults=UserDefaults(suiteName:suite)!
        defer { defaults.removePersistentDomain(forName:suite) }
        let store=ProgressStore(defaults)
        store.keep("a"); store.keep("b"); store.filter=filter
        let reopened=ProgressStore(defaults)
        expect(reopened.kept==["a","b"] && reopened.filter==filter,"persisted local keeps and selection")
        reopened.forget(["a"])
        expect(ProgressStore(defaults).kept==["b"],"reset selection leaves unrelated keeps")
        expect(ProgressStore().kept.isEmpty,"demo progress isolated")
    }
    static func safety() {
        let id=Ticket(id:"test",generation:1)
        func swipe(_ x:CGFloat,_ y:CGFloat = 4,finish:TimeInterval=1.4) -> Action? {
            var m=Motion(ticket:id,started:1,width:620)
            m.move(to:x/2,y/2,at:1.05)
            m.move(to:x,y,at:1.2)
            return m.finish(at:finish)
        }
        expect(swipe(-220) == .delete && swipe(220) == .keep,"deliberate left and right")
        expect(swipe(-92)==nil && swipe(0,380)==nil,"short and vertical ignored")
        expect(swipe(-181,140)==nil,"diagonal ignored")
        expect(swipe(-185,finish:1.21)==nil,"no blind flick through threshold")
        var motion=Motion(ticket:id,started:0,width:780)
        motion.move(to:-95,3,at:0.12)
        motion.move(to:-230,5,at:0.20)
        motion.move(to:-42,2,at:0.4)
        expect(motion.finish(at:0.5)==nil,"return to center cancels")
        motion.move(to:295,1,at:0.6)
        expect(motion.finish(at:0.8)==nil,"reversing direction cancels")
        expect(Motion.fingerDelta(-14,inverted:true) == -14 && Motion.fingerDelta(14,inverted:false) == -14,"trackpad direction normalization")
        var gate=Gate()
        gate.show("test",at:1)
        expect(!gate.consume(.delete,ticket:id,started:0.99,now:2),"queued event predating photo")
        expect(!gate.consume(.delete,ticket:id,started:1.01,now:1.1),"new photo guard")
        expect(!gate.consume(.delete,ticket:id,started:1.8,now:2,repeated:true),"repeat guard")
        expect(gate.consume(.delete,ticket:id,started:2,now:2.1),"armed ticket")
        expect(!gate.consume(.delete,ticket:id,started:3,now:3.2),"ticket cannot be reused")
        gate.show("next",at:2.15)
        let next=gate.ticket!
        expect(!gate.consume(.delete,ticket:next,started:2.37,now:2.54),"debounce a second deletion")
    }
    static func library() {
        var now:Double=10
        let model=Session(now:{now}), fake=FakeLibrary(), store=ProgressStore()
        store.keep("d")
        model.start(fake,store:store)
        expect(model.ticket==nil && model.phase == .fetching,"no actions during fetch")
        model.choose(Filter(group:.screenshots))
        fake.lists[0](.ids(["obsolete"]))
        expect(fake.images.isEmpty,"old filter result ignored")
        fake.lists[1](.ids(["a","b","c","d","b"]))
        expect(model.total==4 && model.remaining==3 && fake.requested==["a"],"deduplicate ids and skip keeps")
        let first=fake.images.last!
        first(photo("wrong"))
        expect(model.ticket==nil && model.preview==nil,"wrong preview cannot be acted on")
        model.retry()
        first(photo("a"))
        expect(model.phase == .loading && model.ticket==nil,"late preview dropped")
        fake.images.last!(photo("a"))
        let t=model.ticket!
        now+=1
        expect(model.act(.delete,on:t,started:now),"valid delete initiated")
        expect(fake.targets==[shot("a")] && model.phase == .deleting && model.preview?.item.id=="a","target exactly displayed asset")
        model.refresh(); model.leave(); model.choose(Filter()); model.undoKeep()
        expect(model.phase == .deleting && model.active && model.filter.group == .screenshots,"pending delete locks navigation")
        expect(!model.act(.keep,on:t,started:now) && !model.act(.delete,on:t,started:now) && fake.targets.count==1,"no other decisions while deleting")
        let cancelled=fake.deletes.last!
        cancelled(.cancelled)
        expect(model.ticket != t && model.preview?.item.id=="a" && model.position==0 && model.deletedCount==0,"cancel stays and re-arms")
        now+=1
        expect(!model.act(.delete,on:t,started:now),"stale ticket after cancel")
        model.act(.delete,on:model.ticket!,started:now)
        cancelled(.success)
        expect(model.phase == .deleting && model.position==0,"late completion from prior attempt ignored")
        fake.deletes.last!(.failure("offline"))
        expect(model.preview?.item.id=="a" && model.notice?.warning==true && model.ticket != nil && model.position==0,"failure shown and no advance")
        now+=1
        model.act(.delete,on:model.ticket!,started:now)
        fake.deletes.last!(.stale)
        expect(model.ticket==nil && model.preview==nil && model.position==0,"asset changed before commit blocks deletion")
        model.retry(); fake.images.last!(photo("a"))
        now+=1
        model.act(.delete,on:model.ticket!,started:now)
        let completed=fake.deletes.last!
        completed(.success); completed(.success)
        expect(model.position==1 && model.deletedCount==1 && model.preview==nil && fake.requested.last=="b","success advances once")
        fake.images.last!(photo("b",protected:true))
        now+=1
        expect(!model.act(.delete,on:model.ticket!,started:now) && fake.targets.count==4,"read-only or burst protection")
        expect(model.act(.keep,on:model.ticket!,started:now) && store.kept==["d","b"],"keep without Photos edits")
        let old=fake.images.last!
        model.undoKeep()
        old(photo("c"))
        expect(model.position==1 && store.kept==["d"] && model.ticket==nil && fake.requested.last=="b","undo and stale image drop")
        fake.images.last!(.failure("no preview"))
        expect(model.ticket==nil && !model.deletionAllowed,"preview failure disabled")
        model.skip()
        fake.images.last!(photo("c"))
        expect(model.skipped==1 && model.ticket?.id=="c" && store.kept==["d"],"skip without deciding")
        now+=1
        model.act(.keep,on:model.ticket!,started:now)
        expect(model.phase == .done && model.remaining==0 && model.ticket==nil,"completion state")
        model.resetKept()
        expect(store.kept.isEmpty && model.phase == .fetching,"review again")
        model.leave()
        fake.lists.last!(.ids(["x"]))
        expect(!model.active && model.phase == .welcome && model.preview==nil,"late callback after disconnect ignored")
    }

    static func errors() {
        expect(AppleLibrary.result(success:true,error:nil) == .success,"only clear success")
        for (domain,code) in [(NSCocoaErrorDomain,NSUserCancelledError),(PHPhotosErrorDomain,3072),(NSOSStatusErrorDomain,-128)] {
            expect(AppleLibrary.result(success:false,error:NSError(domain:domain,code:code)) == .cancelled,"cancel in "+domain)
        }
        for result in [AppleLibrary.result(success:false,error:nil),AppleLibrary.result(success:false,error:NSError(domain:PHPhotosErrorDomain,code:3311)),AppleLibrary.result(success:true,error:NSError(domain:"unusual",code:42))] {
            if case .failure = result { expect(true,"uncertain success or operation failure") } else { fatalError("unexpected result") }
        }
        expect(!Access.usable(.denied) && !Access.usable(.notDetermined) && !Access.usable(.restricted),"no access before authorization")
        expect(Access.usable(.authorized) && Access.usable(.limited),"authorized and limited access")
    }

    static func batches() {
        var time: Double = 4000
        let name = "local.photoswipe.tests." + UUID().uuidString
        let defaults = UserDefaults(suiteName:name)!
        defer { defaults.removePersistentDomain(forName:name) }
        defaults.set("Screenshots",forKey:"group")
        defaults.set("This year",forKey:"period")
        defaults.set(["saved"],forKey:"kept.v1")
        let progress = ProgressStore(defaults)
        expect(progress.kept == ["saved"] && progress.mode == .direct && progress.filter == Filter(group:.library,period:.all),"upgrade defaults preserve previous keeps")
        let session = Session(now:{time}), fake = FakeLibrary()
        session.start(fake,store:progress)
        fake.lists[0](.ids(["v","b","c","saved"]))
        var clip = shot("v")
        clip.video = true
        clip.duration = 17.083333333333
        clip.screenRecording = true
        let videoFrame = PreviewResult.image(Preview(item:clip,image:NSImage(size:NSSize(width:120,height:60))))
        fake.images[0](videoFrame)
        expect(session.ticket?.id == "v" && session.preview?.item.kind == "Screen recording","screen recording supported")
        session.togglePlayback(session.ticket)
        let obsolete = fake.videoRequests.last!
        obsolete.report(0.34)
        expect(session.playback.waiting && session.playback.fraction == 0.34,"iCloud progress relay")
        obsolete.fail("offline")
        expect(session.playback.failure == "offline" && session.ticket?.id == "v","playback failure leaves retry on item")
        session.togglePlayback(session.ticket)
        let oldRequest = fake.videoRequests.last!
        var canceled = false
        oldRequest.onCancel = { canceled = true }
        let direct = session.ticket!
        session.setMode(.batch)
        time+=1
        expect(!session.act(.delete,on:direct,started:time),"mode change invalidates stale gesture")
        let queueTicket = session.ticket!
        expect(session.act(.delete,on:queueTicket,started:time),"queue displayed video")
        expect(fake.transactions.isEmpty && session.pending.count==1 && session.deletedCount==0 && session.position==1,"batch swipes never commit")
        expect(canceled && !oldRequest.active && session.playback.id==nil,"advance cancels loading video")
        oldRequest.report(0.90); oldRequest.fail("late callback")
        expect(session.playback.failure==nil && session.playback.fraction==nil,"late playback callback ignored")
        expect(!session.act(.delete,on:queueTicket,started:time),"no duplicate queue")
        fake.images.last!(photo("b"))
        time+=1
        session.act(.delete,on:session.ticket!,started:time)
        fake.images.last!(photo("c"))
        time+=1
        session.act(.delete,on:session.ticket!,started:time)
        expect(session.phase == .done && session.reviewed==4 && session.pending.count==3,"mixed pending count")
        session.undoKeep()
        expect(session.pending.map(\.id)==["v","b"] && session.position==2 && fake.requested.last=="c","undo queue restores item")
        fake.images.last!(photo("c"))
        time+=1
        session.act(.delete,on:session.ticket!,started:time)
        session.openBatch()
        let before = session.chosen
        session.setSelection("b",to:false)
        session.commitBatch(before)
        expect(fake.transactions.isEmpty,"changed selection cannot submit stale selection")
        session.setSelection(nil,to:false); session.commitBatch([])
        expect(fake.transactions.isEmpty,"empty selection blocked")
        session.setSelection(nil,to:true); session.setSelection("b",to:false)
        session.closeBatch()
        session.leave()
        let saved = ProgressStore(defaults)
        expect(saved.mode == .batch && saved.pending.count==3 && saved.pending[0].item == clip && !saved.pending[1].selected,"persist exact revision, video, mode and selection")
        expect(fake.transactions.isEmpty,"no commit on leaving")
        session.start(fake,store:saved)
        fake.lists.last!(.ids(["v","b","c","saved"]))
        expect(session.phase == .done && session.keptCount==1 && session.pendingHere==3 && session.pending.count==3,"restore without requeuing")
        session.setMode(.direct)
        expect(session.pending.count==3 && session.canReviewBatch,"switching to direct preserves queue")
        session.openBatch()
        let chosen = session.chosen
        session.commitBatch(chosen)
        expect(fake.transactions==[[clip,shot("c")]] && session.committing && !session.canClose,"one mixed request with only chosen items")
        session.commitBatch(chosen); session.setSelection(nil,to:false); session.unqueue("v"); session.leave(); session.closeBatch(); session.refresh()
        expect(session.batchOpen && session.chosen == chosen && fake.transactions.count==1,"selection locked while pending")
        let cancelled=fake.deletes.last!
        cancelled(.cancelled)
        expect(!session.committing && session.pending.count==3 && session.canClose && session.batchError != nil,"batch cancel retains all decisions")
        session.commitBatch(chosen); cancelled(.success)
        expect(session.committing && session.pending.count==3,"stale batch completion ignored")
        fake.deletes.last!(.failure("offline"))
        expect(session.pending.count==3 && session.batchError?.contains("offline")==true && !session.committing,"batch error retains pending")
        session.commitBatch(chosen)
        fake.deletes.last!(.stale)
        expect(session.pending.count==3 && session.batchError?.contains("Nothing was submitted")==true,"stale batch shows error")
        session.commitBatch(chosen)
        let reply = fake.deletes.last!
        reply(.success); reply(.success)
        expect(session.pending.map(\.id)==["b"] && !session.batchOpen && ProgressStore(defaults).pending==session.pending,"successful commit removes chosen only")
        fake.lists.last!(.ids(["b","saved"]))
        session.openBatch(); session.unqueue("b")
        fake.lists.last!(.ids(["b","saved"]))
        expect(session.pending.isEmpty && fake.requested.last=="b" && session.phase == .loading,"remove from batch returns to review")
        let batch = [clip, shot("c")]
        expect(AppleLibrary.validSelection(batch, [shot("c"),clip]),"stable request accepts reordered results")
        expect(!AppleLibrary.validSelection(batch,[shot("c")]),"missing asset prevents submission")
        expect(!AppleLibrary.validSelection(batch,[clip,shot("other")]),"substituted identity blocked")
        expect(!AppleLibrary.validSelection(batch,[clip,shot("c",protected:true)]),"changed protection blocked")
        expect(!AppleLibrary.validSelection([clip,clip],[clip,clip]),"duplicate identity blocked")
        expect(!AppleLibrary.validSelection([shot("z",protected:true)],[shot("z",protected:true)]),"read-only assets blocked")
        let changed = Shot(id:"c",date:shot("c").date,revision:Date(timeIntervalSince1970:736),width:400,height:800,screenshot:false,live:false,favorite:false,protection:nil)
        expect(!AppleLibrary.validSelection(batch,[clip,changed]),"changed revision blocks whole batch")
    }
}
