#if DEBUG
import Foundation
import Testing
@testable import MaxPlus

    @MainActor @Test func galleryCancellationRejectsLateTicksAndKeepsPartialResults() throws {
        let session = DirectionSession()
        session.draft = "Chart memory use"
        session.send()
        let first = try #require(session.job)
        session.stop()
        #expect(session.current?.messages.last?.stopped == true)
        session.start(.benchmark)
        let next = try #require(session.job)
        session.advance(id: first.id, fraction: 1)
        #expect(session.job?.id == next.id)
        #expect(session.completion == nil)
        session.advance(id: next.id, fraction: 0.5)
        session.advance(id: next.id, fraction: 0.15)
        session.advance(id: next.id, fraction: .nan)
        #expect(session.runCount == 3)
        session.stop()
        session.advance(id: next.id, fraction: 1)
        #expect(session.runCount == 3)
        #expect(session.completion == nil)
        session.start(.benchmark)
        session.advance(id: try #require(session.job?.id), fraction: 1)
        #expect(session.runCount == 6 && session.chosen == 5)
    }

    @MainActor @Test func galleryPresentsBackgroundWorkWithoutDuplicatingForegroundActivity() throws {
        let session = DirectionSession()
        session.demo()
        let id = try #require(session.job?.id)
        #expect(!session.alertVisible)
        session.page = .settings
        #expect(session.alertVisible)
        session.page = .chat
        #expect(!session.alertVisible)
        session.advance(id: id, fraction: 1)
        #expect(session.alertVisible)
        session.showActivity = false
        #expect(!session.alertVisible)
        session.showActivity = true
        session.page = .studio
        session.start(.benchmark)
        #expect(!session.alertVisible)
        session.select(nil)
        #expect(session.alertVisible)
        session.stop()
        #expect(!session.alertVisible)
    }

    @MainActor @Test func precisionBloomKeepsTextureOutOfWork() throws {
        let variant = GalleryVariant.bloom
        let session = DirectionSession()
        #expect(variant.workspace == GalleryVariant.precision.workspace)
        #expect(variant.showsPetals(in: session))
        #expect(!GalleryVariant.precision.showsPetals(in: session))
        session.draft = "Draft"
        #expect(!variant.showsPetals(in: session))
        session.draft = ""
        for page in [DirectionSession.Page.studio, .settings] {
            session.page = page
            #expect(!variant.showsPetals(in: session))
        }
        session.select(try #require(session.chats.first?.id))
        #expect(!variant.showsPetals(in: session))
        session.select(nil)
        session.start(.benchmark)
        #expect(!variant.showsPetals(in: session))
        session.stop()
        #expect(variant.showsPetals(in: session))
    }

#endif
