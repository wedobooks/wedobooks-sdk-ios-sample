//
//  SampleHighlightStore.swift
//  WeDoBooksSDKSample
//
//  Created by Kristoffer Frank on 10/11/2026.
//  Copyright © 2026 WeDoBooks A/S. All rights reserved.
//

import Foundation
import WeDoBooksSDK

/// Shows a banner for every highlight callback from the reader.
///
/// `sdkStorage` returns `nil` from `loadHighlights`, which lets the SDK load the user's highlights
/// and bookmarks from its own storage, so they show up on every device the user signs in on.
/// `customStorage` keeps the highlights in memory and hands them to the reader itself.
actor SampleHighlightStore: HighlightCallback {
    static let sdkStorage = SampleHighlightStore(keepsHighlights: false)
    static let customStorage = SampleHighlightStore(keepsHighlights: true)

    private let keepsHighlights: Bool
    private var highlights: [Highlight] = []

    private init(keepsHighlights: Bool) {
        self.keepsHighlights = keepsHighlights
    }

    func loadHighlights(materialId: String) async throws -> [Highlight]? {
        guard keepsHighlights else {
            EventBanner.show("Highlights loaded by the SDK for \(materialId)")
            return nil
        }
        let bookHighlights = highlights.filter { $0.materialId == materialId }
        EventBanner.show("Highlights loaded: \(bookHighlights.count) for \(materialId)")
        return bookHighlights
    }

    func didSave(_ highlight: Highlight) async throws {
        if keepsHighlights {
            highlights.removeAll { $0.id == highlight.id }
            highlights.append(highlight)
        }
        EventBanner.show("Highlight saved: \(highlight.selectionText.prefix(40))")
    }

    func didDelete(_ highlight: Highlight) async throws {
        if keepsHighlights {
            highlights.removeAll { $0.id == highlight.id }
        }
        EventBanner.show("Highlight deleted: \(highlight.selectionText.prefix(40))")
    }
}
