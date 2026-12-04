//
//  SampleHighlightStore.swift
//  WeDoBooksSDKSample
//
//  Created by Kristoffer Frank on 10/11/2026.
//  Copyright © 2026 WeDoBooks A/S. All rights reserved.
//

import Foundation
import WeDoBooksSDK

/// Shows a banner for every highlight callback from the reader. Returning `nil` from
/// `loadHighlights` lets the SDK load the user's highlights and bookmarks from its own storage,
/// so they show up on every device the user signs in on.
actor SampleHighlightStore: HighlightCallback {
    static let shared = SampleHighlightStore()

    private init() {}

    func loadHighlights(materialId: String) async throws -> [Highlight]? {
        EventBanner.show("Highlights loaded by the SDK for \(materialId)")
        return nil
    }

    func didSave(_ highlight: Highlight) async throws {
        EventBanner.show("Highlight saved: \(highlight.selectionText.prefix(40))")
    }

    func didDelete(_ highlight: Highlight) async throws {
        EventBanner.show("Highlight deleted: \(highlight.selectionText.prefix(40))")
    }
}
