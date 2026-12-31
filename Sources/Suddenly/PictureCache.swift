import AppKit
import ComicCore

/// Inks pictures in the background and remembers them. While one is on its way, the last version of it
/// is stretched into place so dragging and zooming never wait.
final class PictureCache: @unchecked Sendable {
    private final class Box {
        let image: CGImage
        init(_ i: CGImage) { image = i }
    }

    let store: AssetStore
    /// Called on the main thread when a new picture is ready.
    var ready: (() -> Void)?
    private let done = NSCache<NSString, Box>()
    private var recent: [String: (job: PictureJob, image: CGImage)] = [:]
    private var pending: [String: Operation] = [:]
    private var failed = Set<String>()
    private let lock = NSLock(), queue = OperationQueue()

    init(_ store: AssetStore) {
        self.store = store
        done.totalCostLimit = 700 << 20
        queue.maxConcurrentOperationCount = 3
        queue.qualityOfService = .userInitiated
    }

    private func slot(_ j: PictureJob) -> String { "\(j.asset)|\(j.look.rawValue)|\(j.cutout)|\(j.flipped)|\(j.owner?.uuidString ?? "")" }

    var isBusy: Bool {
        lock.lock()
        defer { lock.unlock() }
        return !pending.isEmpty
    }

    func image(for job: PictureJob) -> CGImage? {
        let key = job.key
        if let hit = done.object(forKey: key as NSString) { return hit.image }
        lock.lock()
        if failed.contains(key) {
            lock.unlock()
            return nil
        }
        let last = recent[slot(job)]
        if pending[key] == nil {
            // Only the newest version of a picture is worth finishing.
            for (k, op) in pending where !op.isExecuting && op.name == slot(job) {
                op.cancel()
                pending[k] = nil
            }
            let op = BlockOperation()
            op.name = slot(job)
            op.addExecutionBlock { [weak self, weak op] in
                guard let self, op?.isCancelled != true else { return }
                let image = Inker.shared.render(job, from: self.store)
                self.lock.lock()
                self.pending[key] = nil
                if let image { self.recent[self.slot(job)] = (job, image) } else { self.failed.insert(key) }
                self.lock.unlock()
                if let image { self.done.setObject(Box(image), forKey: key as NSString, cost: image.bytesPerRow * image.height) }
                DispatchQueue.main.async { self.ready?() }
            }
            pending[key] = op
            queue.addOperation(op)
        }
        lock.unlock()
        return standIn(job, last)
    }

    private func standIn(_ job: PictureJob, _ last: (job: PictureJob, image: CGImage)?) -> CGImage? {
        let raw = job.cutout ? nil : store.openedImage(job.asset)
        guard last != nil || raw != nil else { return nil }
        let s = min(job.scale, 2)
        let r = job.region
        let w = Int((r.width * s).rounded(.up))
        let h = Int((r.height * s).rounded(.up))
        guard w > 0, h > 0, w * h < 40_000_000,
            let c = CGContext(
                data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        c.interpolationQuality = .low
        c.translateBy(x: 0, y: CGFloat(h))
        c.scaleBy(x: s, y: -s)
        c.translateBy(x: -r.minX, y: -r.minY)
        if let raw, !(last.map { $0.job.region.width >= r.width && $0.job.placed == job.placed } ?? false) {
            c.saveGState()
            if job.flipped {
                c.translateBy(x: job.placed.midX * 2, y: 0)
                c.scaleBy(x: -1, y: 1)
            }
            c.translateBy(x: job.placed.minX, y: job.placed.maxY)
            c.scaleBy(x: 1, y: -1)
            c.draw(raw, in: CGRect(origin: .zero, size: job.placed.size))
            c.restoreGState()
        }
        if let last {
            let k = job.placed.width / last.job.placed.width
            let o = last.job.region
            let to = CGRect(
                x: job.placed.minX + (o.minX - last.job.placed.minX) * k, y: job.placed.minY + (o.minY - last.job.placed.minY) * k,
                width: o.width * k, height: o.height * k)
            c.translateBy(x: to.minX, y: to.maxY)
            c.scaleBy(x: 1, y: -1)
            c.draw(last.image, in: CGRect(origin: .zero, size: to.size))
        }
        return c.makeImage()
    }
}

/// Small pictures of pages for the sidebar, redrawn shortly after a page changes.
@MainActor
final class PageThumbs: ObservableObject {
    @Published private(set) var images: [UUID: NSImage] = [:]
    private var drawn: [UUID: (page: Page, style: ComicStyle, size: PageSize)] = [:]
    private var task: Task<Void, Never>?
    let width: CGFloat = 150

    func refresh(_ comic: Comic, _ store: AssetStore) {
        task?.cancel()
        let stale = comic.pages.filter { p in drawn[p.id].map { $0.page != p || $0.style != comic.style || $0.size != comic.size } ?? true }
        guard !stale.isEmpty else { return }
        let first = images.isEmpty
        let width = width
        task = Task {
            if !first { try? await Task.sleep(for: .milliseconds(350)) }
            for page in stale {
                guard !Task.isCancelled else { return }
                let image = await Task.detached(priority: .utility) {
                    Exporter(comic, store: store).bitmap(page, scale: width * 2 / comic.size.width)
                }.value
                guard !Task.isCancelled, let image else { continue }
                images[page.id] = NSImage(cgImage: image, size: NSSize(width: width, height: width * comic.size.height / comic.size.width))
                drawn[page.id] = (page, comic.style, comic.size)
            }
            let live = Set(comic.pages.map(\.id))
            images = images.filter { live.contains($0.key) }
            drawn = drawn.filter { live.contains($0.key) }
        }
    }
}
