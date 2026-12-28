# Architecture

`src/main.blood` is the entry point: it provides the live system services and turns failures into exit codes. Other modules declare the services they need, so tests run them against in-memory files, captured output and a stubbed HTTP client. `src/net_tests.blood` uses real loopback servers for certificates, connection reuse, redirects, timeouts and cancellation.

| Path | Responsibility |
| --- | --- |
| `src/cli` | Native-field flags, explicit file/stdin inputs, System One recipes, bounded JSONL batches, and provider commands |
| `src/agent` | Validated MCP input/output schemas, offline capability discovery, model catalogs, embedded skill resource, and shared workflows |
| `src/decision.blood` | Answer selection, acceptance policy validation, dry runs, and gate metadata |
| `src/jev` | Provider resolution, native request/image validation, encoding, HTTP, and response validation |
| `src/net.blood` | Connection reuse, loopback pinning for `localhost`, and the `SSL_CERT_FILE` trust override on Linux |
| `src/credentials.blood` | Provider-isolated keys, connection settings, and saved default selection |
| `src/installation` | Client paths, JSONC/TOML merges, managed skill and executable installation |
| `src/store.blood` | Advisory locks and atomic private writes |
| `src/fault.blood` | Shared CLI error and decision status categories |
| `src/json.blood` | JSON values that keep number text |
| `src/skill.blood` | The skill from `skills/decide/SKILL.md`, embedded by `tools/embed_skill.blood` |
| `scripts` | Installers, version-stamped builds, release metadata, smoke tests, and macOS signing |

## Request flow

CLI and MCP call `decision.evaluate`. It resolves connection defaults, calls `jev.prepare`, and passes the result to `decision.run`, which validates the policies. Preparation copies the request, validates native questions, binds assets, translates provider-specific contracts, and encodes the bounded body. It does not require a key or contact the API.

`jev.prepare` is built on `jev.Recipe`, which holds everything except state. A recipe validates questions and provider rules, binds and decodes each image once, and records which asset references its questions already contain. `Recipe.prepare` then validates one state, checks the remaining references, translates, and encodes. Translation copies only the containers it changes, so a recipe is immutable and batch records share it concurrently. Asset references match as whole tokens, and a request has at most 256 assets.

A dry run returns a preview from this prepared request; the summary mode replaces inline image bytes with their size. Execution loads the selected key and calls `Client.execute` once. Response validation rejects missing decisions, invalid primitive values, unknown Choice keys, and malformed boxes. The workflow layer adds `_decide` metadata only when a policy was explicitly requested; it does not rename API answers.

Optional gzip/x-gzip/zstd compression runs after JSON or multipart encoding on official/custom routes only. Both original and transmitted bodies are bounded to 32 MiB, and zstd's window is at most 8 MiB. Preflight reports both sizes and uses the same prepared body as execution. Compression never triggers a retry or fallback.

MCP initialization and tool/resource listing use static embedded metadata. Input schemas are enforced before handlers. At most 16 tool calls run at once and the rest wait. JSON-RPC batches are rejected. Schema failures omit private input values. Handlers receive arguments with JSON numbers preserved. The seven tools share local inspection, model catalogs, and decision preparation with the CLI. `decide://skills/decide` serves embedded bytes without filesystem or API access. Capability inspection resolves local settings but never retrieves a key or probes a provider.

Single primitives use the question key `answer`. Multi-question calls require explicit question selection for gates or value output. Unknown native request members are preserved. JSON numbers retain their representation instead of passing through floating-point conversion before transmission.

## Provider connections

The private store holds per-provider keys, connection settings, and a default provider in one atomic document. `connect` tests an entered key in memory and commits only after success. Each stored key is read with its verified decision URL from the same snapshot. `connect` rechecks that binding under the write lock before keeping a stored key. Official and DigitalOcean verification use authenticated models GETs; other providers use a small decision POST. OpenRouter's public catalog is not used as proof of key validity. A failed verification doesn't mutate saved settings. Environment credentials aren't copied into the file. On Unix, a stored key is refused when group or other users have any access to the file; environment keys and entering a new key still work.

Selection is explicit flag, process environment, saved default, then official. Endpoint and model overrides preserve request model precedence. CLI and MCP read the same connection settings. The store lives under `decide`, not another CLI's config directory, and there is no implicit credential migration.

The provider registry owns default model IDs, model family, and capabilities. Jev and Clef are separate entries. Current stable aliases are preferred where documented; Vercel uses its explicit current version, and lagging DigitalOcean/Cloudflare routes are not relabeled as latest. Explicit version pins are preserved. Capabilities reject unsupported media, Box, and opt-in headers before HTTP. Cloudflare's wrapper and envelope handling are isolated from native Jev payloads.

## Images and batches

Only explicit CLI file flags and request-file arguments read paths. Raw JSON and MCP arguments never trigger local file access. Single requests and batches share a cancellable input reader. On Unix it checks pipe and socket readiness so Ctrl+C can interrupt a read even while the writer remains open. Primitive image calls generate opaque references and named state; System One file attachments use references already in the request.

File attachments use multipart with JSON first on official/custom, inline base64 on AI/ML API, Cloudflare Jev, and LLM Gateway, and inline `image_url` parts on supported OpenRouter Jev models. OpenRouter's adapter replaces references in state/instructions/criteria because that API otherwise ignores the assets map. Direct native image parts are validated too. Reference expansion has a bounded safety budget before encoding; actual body sizes are checked afterward. Images are validated for each provider's dimensions, animation, bytes, references, and opt-in requirements. Bodies are buffered rather than uploaded by unowned pipe goroutines. Pixels are not resized or re-encoded. Server-side image processing and token limits can still reject a locally valid request.

Batch reads JSONL states independently of its output writer. Up to `jobs` workers process records concurrently. The writer receives their result channels in input order, so it can emit a completed row even while the reader waits for more input. The [batch workflow](workflows.md#jsonl-batches) describes the window bounds, resume behavior, and exit codes.

## Trust and release boundaries

- Keys remain outside agent configuration and tool arguments.
- MCP cannot change provider, endpoint, or experimental permissions.
- HTTPS is required except on loopback; redirects and automatic retries are disabled. `localhost` resolves to `127.0.0.1` without DNS or the hosts file, because plain HTTP is allowed for it.
- Batches and MCP servers reuse connections to the same origin. Each new connection checks the server's certificate, and one opened for a host name is never used for another. Idle connections close after 4 seconds, before common servers drop them. If a server closes one just as a decision is sent, that decision fails and is not sent again. Only a catalog GET that got no reply on a reused connection is repeated, once.
- Certificate failures have their own messages, separate from outages. The key is sent only after the server's certificate is accepted.
- Keys are not wiped from memory after use. Blood's HTTP client keeps its own copies, which Decide cannot clear.
- Certificate revocation, post-quantum key exchange, and an audit of the TLS code depend on Blood. A weekly workflow runs `scripts/check-upstream.sh`, which fails on Blood security advisories that affect the pinned version, or whose affected versions are unclear, and on a pin more than 30 days behind.
- Provider error bodies are not reflected because they can contain private input or credentials.
- Probability and confidence are distinct. A gate is not permission to perform a downstream action.
- Build and tests don't install agent configuration, services, or credentials.

Release CI builds and smoke-tests each of the four platforms on its own runner: macOS arm64, Linux x86-64 and arm64 as static musl executables, and Windows x86-64. After [Developer ID signing and notarization](macos-signing.md), the publish job checks the macOS binary against the signing job's digest, and `scripts/bundle.sh` writes the manifest and checksums, then regenerates them to verify the files. That job never runs the Blood toolchain. It signs the metadata with Sigstore and verifies the signatures before publishing. Install scripts resolve one release from its manifest, verify checksums, run the binary once, and then install `decide` or `decide.exe`. They don't verify signatures. Uninstall scripts remove the binary and, on Windows, the `PATH` entry.
