# Hugging Face catalog and downloads

The native catalog sends the search query, chosen sort and result limit to `https://huggingface.co/api/models`. Opening a model requests its repository metadata with file sizes and hashes, then retrieves the optional Markdown model card from the returned commit. Model searches and access requests go directly to Hugging Face; no chat content or local files are sent. Repository names, tags and card text are remote publisher content, not endorsements.

`HubClient(token:)` accepts the token explicitly supplied by the app's account connection. It does not discover credentials from environment variables, command-line tools or other applications. Tokens appear only in an Authorization header on initial requests to `huggingface.co`. The transport uses ephemeral sessions without cookies, URL cache or shared credential storage. It does not log tokens, requests or signed download URLs. Public repositories work without a token. Gated/private downloads still require the user's existing repository access and any license acceptance; HTTP 401/403 explains this requirement. Rate limiting and missing repositories have separate errors.

Catalog and card requests allow only HTTPS on the standard port to `huggingface.co`. Weight downloads also permit Hugging Face CDN subdomains under `.huggingface.co` and `.hf.co`, including the Xet bridge. Every redirect strips Authorization, Cookie and Referer headers; credentials in URLs, other hosts, insecure protocols and nonstandard ports are rejected. Redirects are limited to six. TLS uses the system's normal certificate validation. The application never executes repository scripts.

## Pinning and supported files

Model details retain the repository's 40-character commit ID. Downloads require this revision and use `/owner/name/resolve/commit/file` rather than a moving branch. Both the model card and supporting configuration come from the same pinned commit. A supported file must have a positive declared size and either its LFS SHA256 or Git blob SHA1. Git blob verification includes the `blob <size>\0` prefix; it is not a raw file SHA1.

Only safe ASCII top-level filenames are accepted. Supported payloads are individual `.gguf` files and `.safetensors` files, plus an explicit set of model/tokenizer/generation/processor configs, vocabulary/merges, tokenizer models, safetensors index and chat template files. Sharded GGUF names containing `-of-`, nested paths, traversal, hidden names, Python, pickle and binary checkpoint files are excluded. Multiple alternative GGUF files may be listed; each download call retrieves one file. Selection of a complete MLX bundle, model compatibility, import and readiness belong to the catalog/import UI, not the downloader. Safetensors shards are supported individually; there is no automatic recursive repository snapshot.

Metadata is capped at 4 MiB, cards at 256 KiB, searches at 100 results and metadata file listings at 10,000 entries. An individual download is capped at 128 GiB, with a free-space check including 64 MiB of reserve before writing additional bytes. The transfer enforces the declared size even if the server omits Content-Length. Native format inspection and hardware suitability are separate import checks; a valid checksum alone does not establish that a model is useful, safe to trust, or compatible.

## Cancellation, recovery and integrity

The caller creates a trusted download directory. The downloader rejects symlinked destinations and opens regular files with `O_NOFOLLOW`, verifies ownership/link count and holds an exclusive lock. A hidden partial filename is derived from the repository, pinned commit, filename, size and expected checksum. Partial data never uses the final model filename. Progress reports cumulative bytes received, including a resumed prefix.

Cancelling the task keeps its partial file. Retrying the same pinned file issues an HTTP Range request. A valid partial response must match the exact offset and total size; a server that returns a full response instead restarts the partial from zero. No opaque URLSession resume data, credentials or signed URLs are persisted. Partial files consume disk until resumed or the containing staged download is removed. The client does not retry rate limits or network failures automatically.

Before promotion, incremental hashing verifies the entire file against the pinned digest and size. A corrupt completed partial is removed; an interrupted partial is preserved. Only successful verification renames the partial to the final filename. Existing final files are verified again before reuse; conflicting existing files are never overwritten. Cancellation during hashing preserves the partial for a later verification pass. This contract protects integrity of downloads within the caller's trusted directory; it does not claim isolation from an attacker who can replace that directory while the process runs.

## Verification

Run `swift test --filter hub` for identifier/path allowlists, credential stripping, origin checks, SHA256 and Git blob verification, symlink/lock rejection, unpinned download rejection, and fixture-driven cancellation/Range resume, verified promotion and corruption rejection. A test-only session factory exercises the production streaming delegate without a network service.

The opt-in `MAXPLUS_HUB_LIVE_TEST=1 swift test --filter hubLiveCatalogAndPinnedTinyConfig` searches the real Hub, opens `sshleifer/tiny-gpt2`, and downloads only its tiny pinned `config.json` into a temporary folder. The live test passed during development with network permission; it downloads no model weights. Gated access and multi-gigabyte transfer performance require separate account/network testing.
