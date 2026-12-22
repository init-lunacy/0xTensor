#if DEBUG
    import Testing
    import Foundation
    @testable import MaxPlus

    @MainActor @Test func galleryReplyStaysWithOriginalChatThroughNavigation() throws {
        let session = DirectionSession()
        session.draft = "Unsent draft"
        session.demo()
        let job = try #require(session.job)
        let chat = try #require(session.selected)
        session.advance(id: job.id, fraction: 0.55)
        #expect(session.phase == 2)
        session.page = .settings
        session.tab = .activity
        session.select(nil)
        #expect(session.draft == "Unsent draft")
        session.advance(id: job.id, fraction: 1)
        #expect(session.selected == nil)
        #expect(session.completion?.outcome == .succeeded)
        session.select(chat)
        #expect(session.current?.messages.last?.chart == true)
        #expect(session.current?.messages.last?.answer == SampleChat.answer)
    }

    @MainActor @Test func galleryCancellationRejectsLateTicksAndKeepsPartialResults() throws {
        let session = DirectionSession()
        session.draft = "Chart memory use"
        session.send()
        let first = try #require(session.job)
        session.stop()
        #expect(session.current?.messages.last?.stopped == true)
        session.start(.load("Swift Imprint"))
        let next = try #require(session.job)
        session.advance(id: first.id, fraction: 1)
        #expect(session.job?.id == next.id)
        #expect(session.completion == nil)
        session.advance(id: next.id, fraction: 0.5)
        session.advance(id: next.id, fraction: 0.15)
        session.advance(id: next.id, fraction: .nan)
        #expect(session.progress == 0.5 && session.model == "Max Plus")
        session.stop()
        session.advance(id: next.id, fraction: 1)
        #expect(session.progress == 0.5 && session.model == "Max Plus")
        #expect(session.completion == nil)
        session.start(.load("Swift Imprint"))
        session.advance(id: try #require(session.job?.id), fraction: 1)
        #expect(session.progress == 1 && session.model == "Swift Imprint")
    }

    @MainActor @Test func galleryVoiceAndModelChangesAreScopedToThePreview() throws {
        let a = DirectionSession()
        let b = DirectionSession()
        let id = try #require(a.chats.first?.id)
        a.select(id)
        a.draft = "Hello"
        a.start(.voice)
        a.select(nil)
        a.draft = "Keep"
        a.advance(id: try #require(a.job?.id), fraction: 1)
        #expect(a.draft == "Keep")
        a.select(id)
        #expect(a.draft == "Hello " + SampleChat.question)
        #expect(b.drafts.isEmpty)
        a.start(.load("Swift Imprint"))
        a.stop()
        #expect(a.model == "Max Plus")
        a.start(.load("Swift Imprint"))
        a.advance(id: try #require(a.job?.id), fraction: 1)
        #expect(a.model == "Swift Imprint")
        #expect(b.model == "Max Plus")
        #expect(a.alertTitle == "Model ready")
    }

    @MainActor @Test func gallerySelectionAndReducedMotionStayConsistent() throws {
        let session = DirectionSession()
        for direction in ArtDirection.allCases {
            let style = DirectionStyle(direction: direction, dark: true, reduced: true)
            #expect(style.touch == nil && style.settle == nil)
            for chat in session.chats.reversed() {
                session.select(chat.id)
                session.draft = chat.title
                #expect(session.current?.title == chat.title)
            }
        }
        #expect(session.drafts.count == session.chats.count)
        for metric in SampleMetric.allCases {
            session.draft = metric.rawValue
            session.send()
            session.advance(id: try #require(session.job?.id), fraction: 1)
            #expect(session.current?.messages.last?.answer == metric.answer)
            #expect(session.current?.messages.last?.metric == metric)
        }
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
        session.page = .chat
        session.start(.reply(try #require(session.selected)))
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
        for page in [DirectionSession.Page.settings] {
            session.page = page
            #expect(!variant.showsPetals(in: session))
        }
        session.select(try #require(session.chats.first?.id))
        #expect(!variant.showsPetals(in: session))
        session.select(nil)
        session.start(.load("Swift Imprint"))
        #expect(!variant.showsPetals(in: session))
        session.stop()
        #expect(variant.showsPetals(in: session))
    }
#endif
