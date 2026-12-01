// Copyright 2026 Readium Foundation. All rights reserved.
// Use of this source code is governed by the BSD-style license in LICENSE.

@testable import ReadiumNavigator
import UIKit
import XCTest

/// A page's location is queued behind the pages loaded before it. When one of
/// those is slow to load, a location queued for an earlier index used to stay
/// in the queue and be applied seconds later: a reader who had gone back into
/// the previous resource and turned pages there was thrown to its end.
@MainActor
final class PaginationStaleLocationTests: XCTestCase {
    func testALocationQueuedForAnEarlierIndexIsNotAppliedLater() async throws {
        let delegate = Pages()
        let pagination = PaginationView(frame: CGRect(x: 0, y: 0, width: 390, height: 700),
                                        preloadPreviousPositionCount: 1, preloadNextPositionCount: 1,
                                        isScrollEnabled: false)
        pagination.delegate = delegate
        // The next two resources are slow to load.
        delegate.slow = [1, 2]
        pagination.reloadAtIndex(0, location: .start, pageCount: 4, readingProgression: .ltr)
        try await settle()
        let first = try XCTUnwrap(delegate.pages[0])
        XCTAssertEqual(first.locations, ["start"])

        var moved = await pagination.goToIndex(1, location: .start, options: .none)
        XCTAssertTrue(moved)
        try await settle()

        // Back into the first resource, shown at its end.
        moved = await pagination.goToIndex(0, location: .end, options: .none)
        XCTAssertTrue(moved)
        try await settle()
        XCTAssertEqual(first.locations.last, "end", "The page gone to must get its location at once")
        let applied = first.locations.count

        // The reader turns pages inside the first resource, then the slow
        // resources finish loading.
        delegate.finishLoading()
        try await settle()
        XCTAssertEqual(first.locations.count, applied, "No queued location may reach the current page later")
    }

    private func settle() async throws {
        for _ in 0 ..< 20 {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
    }

    private final class Page: UIView, PageView {
        var locations: [String] = []
        var isSlow = false
        private var waiting: [CheckedContinuation<Void, Never>] = []

        func go(to location: PageLocation, animated: Bool) async {
            if isSlow {
                await withCheckedContinuation { waiting.append($0) }
            }
            switch location {
            case .start: locations.append("start")
            case .end: locations.append("end")
            case .locator: locations.append("locator")
            }
        }

        func finishLoading() {
            isSlow = false
            waiting.forEach { $0.resume() }
            waiting.removeAll()
        }
    }

    private final class Pages: PaginationViewDelegate {
        var pages: [Int: Page] = [:]
        var slow: Set<Int> = []

        func paginationView(_ paginationView: PaginationView, pageViewAtIndex index: Int) -> (UIView & PageView)? {
            MainActor.assumeIsolated {
                let page = Page()
                page.isSlow = slow.contains(index)
                pages[index] = page
                return page
            }
        }

        func finishLoading() {
            slow = []
            pages.values.forEach { $0.finishLoading() }
        }

        func paginationViewDidUpdateViews(_ paginationView: PaginationView) {}
        func paginationView(_ paginationView: PaginationView, positionCountAtIndex index: Int) -> Int { 1 }
    }
}
