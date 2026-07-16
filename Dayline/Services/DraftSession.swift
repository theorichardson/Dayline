import Foundation
import SwiftUI

/// Shared create-event session so resizing the draft does not rebuild the day pager.
@MainActor
final class DraftSession: ObservableObject {
    @Published var draft: EventDraft?
    /// True while a timeline press-drag is adjusting the draft; suppresses the editor sheet.
    @Published private(set) var isAdjustingOnTimeline = false

    func begin(_ draft: EventDraft) {
        isAdjustingOnTimeline = false
        self.draft = draft
    }

    func update(_ draft: EventDraft) {
        guard self.draft?.id == draft.id else {
            self.draft = draft
            return
        }
        self.draft = draft
    }

    func setAdjustingOnTimeline(_ adjusting: Bool) {
        isAdjustingOnTimeline = adjusting
    }

    func clear() {
        draft = nil
        isAdjustingOnTimeline = false
    }
}
