import SwiftUI

enum SearchProvider: String, CaseIterable, Identifiable, Sendable {
    case exa, wikipedia, searx
    var id: Self { self }
    var label: String {
        switch self {
        case .exa: "Exa"
        case .wikipedia: "Wikipedia"
        case .searx: "Local SearXNG"
        }
    }
    var symbol: String {
        switch self {
        case .exa: "sparkle.magnifyingglass"
        case .wikipedia: "books.vertical"
        case .searx: "server.rack"
        }
    }
    var help: String {
        switch self {
        case .exa:
            "Search across the public web."
        case .wikipedia:
            "Public English Wikipedia search. Useful for background knowledge and reference topics."
        case .searx:
            "Your SearXNG instance on this Mac. It must already be running with JSON search enabled."
        }
    }
}

struct SearchPreferences: View {
    @AppStorage("searchProvider") private var selected = SearchProvider.exa.rawValue
    @AppStorage("searxPort") private var port = 8080
    private var provider: SearchProvider { SearchProvider(rawValue: selected) ?? .exa }
    var body: some View {
        SettingsList {
            SettingsGroup(
                "Web provider",
                note: "Deep research uses Exa. Browser opens links in an isolated browser session."
            ) {
                ForEach(SearchProvider.allCases) { item in
                    if item != .exa { SettingDivider() }
                    Button {
                        selected = item.rawValue
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: item.symbol).font(.title3).frame(width: 22)
                                .foregroundStyle(Color.iris)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.label).fontWeight(.medium)
                                Text(item.help).font(.callout).foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer()
                            Image(systemName: item == provider ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(item == provider ? Color.iris : Color.secondary)
                        }.padding(13)
                    }.buttonStyle(SoftButton()).accessibilityAddTraits(
                        item == provider ? .isSelected : [])
                }
            }
            if provider == .searx {
                SettingsGroup(
                    "Local connection",
                    note: "SearXNG must listen on 127.0.0.1 with JSON search enabled."
                ) {
                    HStack {
                        Text("Port")
                        TextField("Port", value: $port, format: .number.grouping(.never))
                            .labelsHidden().frame(width: 90).textFieldStyle(.roundedBorder)
                        if !(1024...65535).contains(port) {
                            Label("Use 1024 to 65535", systemImage: "exclamationmark.triangle")
                                .foregroundStyle(.orange)
                        }
                    }.padding(13)
                }
            }
            SettingsGroup("What is shared", note: "Selecting a provider sends no request.") {
                Text(disclosure).font(.callout).lineSpacing(2).fixedSize(
                    horizontal: false, vertical: true
                ).padding(14)
            }
        }.animation(reduce ? nil : Motion.reveal, value: selected)
    }
    @Environment(\.accessibilityReduceMotion) private var reduce
    private var disclosure: String {
        switch provider {
        case .exa:
            "Exa receives search terms and public links derived from your message."
        case .wikipedia:
            "The first 1,200 characters of your current question are sent to en.wikipedia.org. Wikipedia receives your IP address and normal HTTPS metadata. This bridge sends no chat history, attachments, cookies or credentials."
        case .searx:
            "The first 1,200 characters of your current question are sent to your local SearXNG instance. That instance may forward the query to its configured search engines. This bridge sends no history, attachments, cookies or credentials."
        }
    }
}
