import AppKit
import Photos
import AVFoundation

struct Preview {
    let item: Shot
    let image: NSImage
}

enum PreviewResult {
    case image(Preview)
    case failure(String)
}

enum ListResult {
    case ids([String]), failure(String)
}

// All callbacks arrive on the main queue. Demo sessions never create an AppleLibrary.
protocol Library: AnyObject {
    var demo: Bool { get }
    func list(_ filter: Filter, completion: @escaping (ListResult) -> Void)
    func load(_ id: String, next: [String], completion: @escaping (PreviewResult) -> Void)
    func cancel()
    func remove(_ displayed: [Shot], completion: @escaping (Deletion) -> Void)
    func video(_ item: Shot, request: ClipRequest)
    func thumbnail(_ item: Shot, completion: @escaping (NSImage?, String?) -> Void)
}

enum Access {
    static func usable(_ status: PHAuthorizationStatus) -> Bool {
        status == .authorized || status == .limited
    }
    static func ask(_ reply: @escaping (PHAuthorizationStatus) -> Void) {
        let current = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard current == .notDetermined else { reply(current); return }
        PHPhotoLibrary.requestAuthorization(for: .readWrite) { result in
            DispatchQueue.main.async { reply(result) }
        }
    }
}

final class AppleLibrary: Library {
    let demo = false
    private let worker = DispatchQueue(label: "local.photoswipe.photokit", qos: .userInitiated)
    private let manager = PHCachingImageManager()
    private let size = CGSize(width: 2560, height: 2000)
    private var requestID = PHInvalidImageRequestID
    private var generation = UUID()

    private static func check() -> String? {
        guard Access.usable(PHPhotoLibrary.authorizationStatus(for: .readWrite)) else {
            return "Photos access changed. Return to the welcome screen and reconnect."
        }
        if let error = PHPhotoLibrary.shared().unavailabilityReason {
            return "The System Photo Library is unavailable. " + error.localizedDescription
        }
        return nil
    }

    static func fetchOptions(_ filter: Filter) -> PHFetchOptions {
        let options = PHFetchOptions()
        options.includeHiddenAssets = false
        options.includeAllBurstAssets = false
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        var predicates: [NSPredicate] = []
        if let interval = filter.interval() {
            predicates.append(NSPredicate(format: "creationDate >= %@ AND creationDate < %@",
                                          interval.start as NSDate, interval.end as NSDate))
        }
        let photo = PHAssetMediaType.image.rawValue
        let video = PHAssetMediaType.video.rawValue
        switch filter.group {
        case .library:
            predicates.append(NSPredicate(format:"mediaType == %d OR mediaType == %d", Int32(photo), Int32(video)))
        case .videos:
            predicates.append(NSPredicate(format:"mediaType == %d",Int32(video)))
        case .screenshots:
            predicates.append(NSPredicate(format:"mediaType == %d",Int32(photo)))
            predicates.append(NSPredicate(format: "(mediaSubtypes & %d) != 0", Int32(PHAssetMediaSubtype.photoScreenshot.rawValue)))
        }
        if !predicates.isEmpty { options.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: predicates) }
        options.wantsIncrementalChangeDetails = false
        return options
    }

    func list(_ filter: Filter, completion: @escaping (ListResult) -> Void) {
        worker.async {
            if let message = Self.check() {
                DispatchQueue.main.async { completion(.failure(message)) }
                return
            }
            let options = Self.fetchOptions(filter)
            let fetched = PHAsset.fetchAssets(with: options)
            var ids = [String]()
            ids.reserveCapacity(fetched.count)
            fetched.enumerateObjects { asset, _, _ in ids.append(asset.localIdentifier) }
            let result = ListResult.ids(ids)
            DispatchQueue.main.async { completion(result) }
        }
    }

    private static func describe(_ asset: PHAsset) -> Shot {
        var protection: String?
        if asset.burstIdentifier != nil {
            protection = "Manage bursts in Photos to avoid deleting a group."
        } else if !asset.canPerform(.delete) {
            protection = "Photos does not allow deletion of this item."
        }
        return Shot(id: asset.localIdentifier, date: asset.creationDate, revision: asset.modificationDate,
                    width: asset.pixelWidth, height: asset.pixelHeight,
                    screenshot: asset.mediaSubtypes.contains(.photoScreenshot),
                    live: asset.mediaSubtypes.contains(.photoLive), favorite: asset.isFavorite,
                    protection: protection, video: asset.mediaType == .video,
                    duration: asset.duration.isFinite ? max(0,asset.duration) : 0,
                    screenRecording: asset.mediaSubtypes.contains(.videoScreenRecording))
    }

    private static func find(_ id: String) -> PHAsset? {
        let assets = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil)
        guard assets.count == 1, let asset = assets.firstObject, asset.localIdentifier == id,
              !asset.isHidden, asset.mediaType == .image || asset.mediaType == .video else { return nil }
        return asset
    }

    private func options(network: Bool) -> PHImageRequestOptions {
        let options = PHImageRequestOptions()
        options.isNetworkAccessAllowed = network
        options.version = .current
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .fast
        return options
    }

    func cancel() {
        generation = UUID()
        if requestID != PHInvalidImageRequestID { manager.cancelImageRequest(requestID) }
        requestID = PHInvalidImageRequestID
        manager.stopCachingImagesForAllAssets()
    }

    func load(_ id: String, next: [String], completion: @escaping (PreviewResult) -> Void) {
        let token = UUID()
        generation = token
        worker.async { [weak self] in
            guard let self else { return }
            if let message = Self.check() {
                DispatchQueue.main.async { completion(.failure(message)) }
                return
            }
            guard let asset = Self.find(id) else {
                DispatchQueue.main.async { completion(.failure("This item is no longer available. Refresh the library or skip it.")) }
                return
            }
            let item = Self.describe(asset)
            let upcoming = next.compactMap(Self.find)
            DispatchQueue.main.async { [self] in
                guard self.generation == token else { return }
                self.requestID = self.manager.requestImage(for: asset, targetSize: self.size, contentMode: .aspectFit,
                                                          options: self.options(network: true)) { [weak self] image, info in
                    let failure = info?[PHImageErrorKey] as? Error
                    let cancelled = (info?[PHImageCancelledKey] as? NSNumber)?.boolValue == true
                    let degraded = (info?[PHImageResultIsDegradedKey] as? NSNumber)?.boolValue == true
                    guard !degraded || cancelled || failure != nil else { return }
                    DispatchQueue.main.async {
                        guard let self, self.generation == token else { return }
                        self.requestID = PHInvalidImageRequestID
                        if let image, image.isValid, image.size.width > 0, image.size.height > 0, !cancelled, failure == nil {
                            completion(.image(Preview(item: item, image: image)))
                        } else {
                            completion(.failure(failure?.localizedDescription ?? "The full preview could not load. Check your iCloud connection and try again."))
                        }
                    }
                }
                self.manager.stopCachingImagesForAllAssets()
                if !upcoming.isEmpty {
                    self.manager.startCachingImages(for: upcoming, targetSize: self.size, contentMode: .aspectFit,
                                                    options: self.options(network: false))
                }
            }
        }
    }

    static func result(success: Bool, error: Error?) -> Deletion {
        if success && error == nil { return .success }
        guard let error = error as NSError? else { return .failure("Photos did not confirm the deletion.") }
        if (error.domain == PHPhotosErrorDomain && error.code == PHPhotosError.Code.userCancelled.rawValue)
            || (error.domain == NSCocoaErrorDomain && error.code == NSUserCancelledError)
            || (error.domain == NSOSStatusErrorDomain && error.code == -128) { return .cancelled }
        return .failure(error.localizedDescription)
    }

    func video(_ item: Shot, request: ClipRequest) {
        worker.async { [weak self] in
            guard let self else { return }
            guard item.video, Self.check() == nil, let asset = Self.find(item.id), Self.describe(asset) == item else {
                DispatchQueue.main.async { request.fail("Video changed or is unavailable. Refresh the library.") }
                return
            }
            DispatchQueue.main.async { [self] in
                guard request.active else { return }
                let options = PHVideoRequestOptions()
                options.version = .current
                options.isNetworkAccessAllowed = true
                options.deliveryMode = .automatic
                options.progressHandler = { fraction, _, _, _ in
                    DispatchQueue.main.async { request.report(fraction) }
                }
                let id = self.manager.requestPlayerItem(forVideo:asset,options:options) { playerItem, info in
                    let error = info?[PHImageErrorKey] as? Error
                    let cancelled = (info?[PHImageCancelledKey] as? NSNumber)?.boolValue == true
                    DispatchQueue.main.async {
                        if let playerItem, !cancelled, error == nil { request.receive(playerItem) }
                        else { request.fail(error?.localizedDescription ?? "Couldn’t load this video. Check your iCloud connection.") }
                    }
                }
                request.onCancel = { [weak self] in self?.manager.cancelImageRequest(id) }
            }
        }
    }

    func thumbnail(_ item: Shot, completion: @escaping (NSImage?, String?) -> Void) {
        worker.async { [weak self] in
            guard let self else { return }
            guard Self.check() == nil, let asset = Self.find(item.id), Self.describe(asset) == item else {
                DispatchQueue.main.async { completion(nil,"Changed or unavailable") }
                return
            }
            let options = self.options(network:false)
            self.manager.requestImage(for:asset, targetSize:CGSize(width:380,height:250),contentMode:.aspectFit,options:options) { image, info in
                guard (info?[PHImageResultIsDegradedKey] as? NSNumber)?.boolValue != true else { return }
                DispatchQueue.main.async { completion(image, image == nil ? "Preview unavailable" : nil) }
            }
        }
    }

    static func validSelection(_ expected:[Shot], _ actual:[Shot]) -> Bool {
        guard !expected.isEmpty, expected.count == actual.count,
              Set(expected.map(\.id)).count == expected.count, Set(actual.map(\.id)).count == actual.count,
              expected.allSatisfy({ !$0.id.isEmpty && $0.protection == nil }) else { return false }
        let byID = Dictionary(uniqueKeysWithValues:actual.map { ($0.id,$0) })
        return expected.allSatisfy { byID[$0.id] == $0 }
    }

    func remove(_ displayed: [Shot], completion: @escaping (Deletion) -> Void) {
        worker.async {
            if let message = Self.check() {
                DispatchQueue.main.async { completion(.failure(message)) }
                return
            }
            let ids = displayed.map(\.id)
            guard !ids.isEmpty else { DispatchQueue.main.async { completion(.stale) }; return }
            let result = PHAsset.fetchAssets(withLocalIdentifiers:ids,options:nil)
            var candidates: [PHAsset] = []
            result.enumerateObjects { asset,_,_ in
                if !asset.isHidden && (asset.mediaType == .image || asset.mediaType == .video) {
                    candidates.append(asset)
                }
            }
            // Reject the entire immutable selection before submitting if anything differs.
            guard Self.validSelection(displayed,candidates.map(Self.describe)) else {
                DispatchQueue.main.async { completion(.stale) }
                return
            }
            let assets = candidates
            PHPhotoLibrary.shared().performChanges({
                PHAssetChangeRequest.deleteAssets(assets as NSArray)
            }, completionHandler: { success, error in
                let outcome = Self.result(success: success, error: error)
                DispatchQueue.main.async { completion(outcome) }
            })
        }
    }
}

final class Samples: Library {
    let demo = true
    var outcome = Deletion.success
    private var removed: Set<String> = []
    private let samples: [Shot]
    init() {
        let now = Date()
        let start = Calendar.current.dateInterval(of: .year, for: now)!.start
        let sizes = [(1600,1140),(1000,1540),(1560,1060),(920,1640),(920,1640)]
        samples = [0,3,2,1,5,4].enumerated().map { ordinal, index in
            let date = index == 4 ? start.addingTimeInterval(-86400) : max(start,now.addingTimeInterval(-Double(ordinal+1)*89653))
            if index == 5 {
                return Shot(id:"Swing",date:date,revision:date,width:960,height:540,screenshot:false,live:false,
                            favorite:false,protection:nil,video:true,duration:6)
            }
            return Shot(id: "Scene\(index)", date: date, revision: nil, width: sizes[index].0, height: sizes[index].1,
                        screenshot: index >= 3, live: false, favorite: index == 1, protection: nil)
        }
    }
    func list(_ filter: Filter, completion: @escaping (ListResult) -> Void) {
        let interval = filter.interval()
        completion(.ids(samples.filter { !removed.contains($0.id) && filter.includes($0, within: interval) }.map(\.id)))
    }
    func load(_ id: String, next: [String], completion: @escaping (PreviewResult) -> Void) {
        guard let item = samples.first(where: { $0.id == id }), !removed.contains(id),
              let url = Bundle.main.url(forResource: id, withExtension: "png"),
              let image = NSImage(contentsOf: url) else {
            completion(.failure("Sample unavailable.")); return
        }
        completion(.image(Preview(item: item, image: image)))
    }
    func cancel() {}
    func video(_ item: Shot, request: ClipRequest) {
        guard item.video, let url = Bundle.main.url(forResource:"Swing",withExtension:"mp4") else { request.fail("Sample unavailable."); return }
        request.receive(AVPlayerItem(url:url))
    }
    func thumbnail(_ item: Shot, completion: @escaping (NSImage?, String?) -> Void) {
        load(item.id,next:[]) { result in
            if case .image(let frame) = result { completion(frame.image,nil) }
            else { completion(nil,"Unavailable") }
        }
    }
    func remove(_ displayed: [Shot], completion: @escaping (Deletion) -> Void) {
        let result = outcome
        if result == .success { removed.formUnion(displayed.map(\.id)) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.32) { completion(result) }
    }
}
