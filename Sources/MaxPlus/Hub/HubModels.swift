import Foundation

struct HubModel: Identifiable, Hashable, Codable, Sendable {
    let id: String
    var downloads: Int = 0
    var likes: Int = 0
    var tags: [String] = []
    var gated: Bool = false
    var pipeline: String? = nil
    var revision: String? = nil
}
struct HubFile: Identifiable, Hashable, Codable, Sendable {
    let path: String
    let bytes: Int64
    var sha256: String? = nil
    var gitBlobSHA1: String? = nil
    var id: String { path }
}
struct HubDetail: Sendable {
    let model: HubModel
    let files: [HubFile]
    let card: String
}

enum HubError: LocalizedError {
    case invalidIdentifier, invalidFile, unpinnedRevision
    case response(Int)
    case malformedResponse
    case oversized, insufficientSpace, integrity, unsafeDestination, busy
    var errorDescription: String? {
        switch self {
        case .invalidIdentifier: "Enter a Hugging Face model ID in owner/name format."
        case .invalidFile: "This file is not a supported top-level model or tokenizer file."
        case .unpinnedRevision: "Refresh model details before downloading a pinned revision."
        case .response(let status):
            switch status {
            case 401, 403:
                "Access requires a Hugging Face token and any required model license acceptance."
            case 404: "This model or file is unavailable."
            case 429: "Hugging Face is rate limiting requests. Try again later."
            default: "Hugging Face returned HTTP \(status)."
            }
        case .malformedResponse: "Hugging Face returned an unsupported response."
        case .oversized: "The response or model exceeds the local download limit."
        case .insufficientSpace: "There is not enough free space for this download."
        case .integrity: "The downloaded file did not match its pinned size and checksum."
        case .unsafeDestination: "The download destination contains an unsafe or existing file."
        case .busy: "This file is already being downloaded."
        }
    }
}

enum HubValidation {
    static let maximumFileBytes: Int64 = 128 * 1024 * 1024 * 1024
    static func identifier(_ id: String) -> Bool {
        let parts = id.split(separator: "/", omittingEmptySubsequences: false)
        return parts.count == 2
            && parts.allSatisfy { part in
                !part.isEmpty && part.count <= 96 && part != "." && part != ".."
                    && part.allSatisfy {
                        $0.isASCII && ($0.isLetter || $0.isNumber || "-_.".contains($0))
                    }
            }
    }
    static func digest(_ text: String?, count: Int) -> Bool {
        guard let text else { return false }
        return text.count == count && text.allSatisfy { $0.isASCII && $0.isHexDigit }
    }
    static func supportedPath(_ path: String) -> Bool {
        guard !path.isEmpty, path.count <= 200, !path.hasPrefix("."),
            path.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "-_.".contains($0)) })
        else { return false }
        if path.hasSuffix(".gguf") { return !path.contains("-of-") }
        if path.hasSuffix(".safetensors") { return true }
        return [
            "config.json", "tokenizer.json", "tokenizer_config.json", "special_tokens_map.json",
            "generation_config.json", "tokenizer.model", "vocab.json", "merges.txt",
            "model.safetensors.index.json", "chat_template.jinja", "chat_template.json",
            "preprocessor_config.json", "processor_config.json",
            "added_tokens.json", "tokenizer.model.v3",
        ].contains(path)
    }
    static func trustedURL(_ url: URL, cdn: Bool) -> Bool {
        guard url.scheme == "https", url.port == nil || url.port == 443,
            url.user == nil, url.password == nil, let host = url.host?.lowercased()
        else { return false }
        return host == "huggingface.co"
            || (cdn && (host.hasSuffix(".huggingface.co") || host.hasSuffix(".hf.co")))
    }
}
