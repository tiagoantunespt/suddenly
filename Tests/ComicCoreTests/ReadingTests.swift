import CoreGraphics
import XCTest

@testable import ComicCore

/// Vision used to wait for itself forever once as many tasks asked it something as there are cores.
final class ReadingTests: XCTestCase {
    // What comes after would wait forever too.
    override func setUp() { continueAfterFailure = false }

    private func atOnce(_ count: Int, _ priority: TaskPriority, _ look: @escaping @Sendable (Int) -> Void) {
        let all = expectation(description: "every picture is read")
        all.expectedFulfillmentCount = count
        for i in 0..<count {
            Task.detached(priority: priority) {
                look(i)
                all.fulfill()
            }
        }
        wait(for: [all], timeout: 120)
    }
    private var many: Int { ProcessInfo.processInfo.activeProcessorCount * 2 }

    func testManyPicturesAtOnce() {
        let pictures = [Player.grandpa, .hero].map { TestArt.cutOut($0) }
        for priority in [TaskPriority.high, .medium, .utility] {
            atOnce(many, priority) { i in
                let p = pictures[i / 3 % 2]
                switch i % 3 {
                case 0: _ = SceneReader.read(p)
                case 1: _ = SceneReader.figures(in: p)
                default: _ = SceneReader.subjectMask(p)
                }
            }
        }
    }

    /// As when a picture is selected, and every look shows a preview of it.
    func testOnePictureForEverybody() throws {
        let store = AssetStore()
        let id = try XCTUnwrap(store.add(SampleComic.swatch()))
        atOnce(max(many, Look.allCases.count), .userInitiated) { _ in _ = (store.scene(id), store.extent(id)) }
        XCTAssertEqual(store.knownScene(id), store.scene(id))
        XCTAssertFalse(store.scene(id).attention.isEmpty)
    }
}
