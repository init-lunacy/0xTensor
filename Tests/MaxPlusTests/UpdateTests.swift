import Foundation
import Testing

@testable import MaxPlus

@Test func releaseChannelsExcludeDraftsSupportFilesAndOlderVersions() {
    func release(_ tag: String, preview: Bool = false, draft: Bool = false) -> TensorRelease {
        TensorRelease(
            tag_name: tag, prerelease: preview, draft: draft, body: nil,
            assets: [.init(name: "0xTensor.dmg", size: 1024)])
    }
    let items = [
        release("v4.9.0"), release("v4.10.0"), release("components-1"),
        release("v5.0.0-beta.1", preview: true), release("v6.0.0", draft: true),
    ]
    #expect(TensorRelease.newest(in: items, preview: false, installed: "4.8.0")?.tag_name == "v4.10.0")
    #expect(
        TensorRelease.newest(in: items, preview: true, installed: "4.8.0")?.tag_name == "v5.0.0-beta.1")
    #expect(TensorRelease.newest(in: items, preview: true, installed: "5.0.0") == nil)
    #expect(TensorRelease.newest(in: items, preview: false, installed: "4.10.0") == nil)
}
