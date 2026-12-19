# Search providers

[Documentation](README.md) · [Privacy and security](../SECURITY.md)

Open **Settings → Web search** or **Model Studio → Search**. Choose a provider, then select **Web** in the composer. Choosing a provider alone sends no request.

| Mode | Who receives the query |
| --- | --- |
| Local | The local Max Plus backend |
| Web with Exa | The existing backend sends search terms and public links to Exa |
| Web with Wikipedia | The English Wikipedia search API |
| Web with local SearXNG | Your service on 127.0.0.1, which can forward queries to other providers |
| Deep research | Exa, independently of the Web selection |
| Browser | A fresh browser session visits external links using Chrome Headless Shell in the managed installation |

![Web provider settings](Media/search.jpg)

## Native search bridge

[SearchBridge](../Sources/MaxPlus/Search/SearchBridge.swift) handles Wikipedia and SearXNG. It passes snippets to the local model as untrusted evidence. The local model can use completed turns from the current conversation. Saved memory and recall are omitted for these requests.

Wikipedia receives a GET search on `https://en.wikipedia.org/w/api.php`, using English MediaWiki search snippets. SearXNG receives `http://127.0.0.1:<port>/search?q=...&format=json&categories=general`; it must already run locally with JSON output enabled. Ports must be 1024–65535. Remote instance URLs, cookies, auth and startup/installation are unsupported. Provider selection itself never initiates a request.

For Wikipedia and SearXNG, only the first 1,200 characters of the trimmed current question go to the chosen search endpoint. Wikipedia also sees the public client IP and normal HTTPS metadata. A local SearXNG instance may forward this query to its configured engines. The bridge sends no history, memory, attachments, cookies or credentials. Its fixed User-Agent identifies MaxPlus as a native search client. Exa uses the existing backend's established data flow.

Each request has an ephemeral session without cookie/credential storage or cache; redirects are denied. Request timeout is 15 seconds, resource timeout 20 seconds, response size at most 512 KiB. Task cancellation cancels the session, and errors disclose no endpoint or question. No retries or redirects cause hidden additional requests. Result pages are never fetched or claimed as opened.

At most six unique results are returned, examining at most the first 30 rows. Citations require public-shaped HTTPS domain URLs with no credentials, nonstandard ports, numeric addresses, local suffixes or local schemes. This validates link structure rather than DNS reachability; links are not resolved or fetched. Titles (200 characters) and snippets (900) have HTML tags and control characters removed. Non-public result links are discarded.

`augmented` revalidates links and serializes a bounded six-source evidence array as JSON, explicitly identifying source material as untrusted third-party data and instructing the model to ignore embedded commands. This reduces prompt injection risk but does not claim perfect model isolation. The original question follows separately. Sources remain `opened: false`; snippets may be insufficient and the model is instructed to say so.

`SearchTests.swift` verifies destination/query encoding, bounds, link validation, evidence conversion and prompt construction offline. Set `MAXPLUS_PUBLIC_SEARCH=1` to enable the Wikipedia smoke test with the fixed public question “Swift programming language”; it does not read or send user conversations. No SearXNG instance is started by tests.
