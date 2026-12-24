# Decide

<p align="center">
  <img src="./assets/logo.png" alt="Decide logo" width="220" />
</p>

A CLI and MCP server for typed decisions, written in [Blood](https://blood-lang.org). Classify, route, verify, or score evidence with TypeSafe Jev, GPT 6 Luna Decision, Gemini Decision 1, and other compatible decision models.

The command is `decide`. Inputs and answers keep Jev's native vocabulary and response format. Independent community project, not affiliated with TypeSafe AI.

> [!WARNING]
> Blood is a pre-alpha language whose TLS and cryptography have not been audited, and its authors advise against production use. Decide sends provider keys and request contents over that TLS. Use low-value keys you can revoke, or stay on [v0.2.3](https://github.com/koltyakov/decide/releases/tag/v0.2.3), the last Go release.

## What it does

- `noul` checks a statement and returns a probability from 0 to 1.
- `choice` selects one label from your declared options; `score` grades against an ordered rubric.
- `box` locates a target in an image, with explicit experimental opt-in.
- `systemone` asks several independent questions about shared evidence in one native request.
- Offline request previews, caller-defined acceptance gates, and ordered JSONL batches with bounded concurrency.
- Provider connections, MCP tools, and a bundled CLI skill for coding agents.

## Install the CLI

Linux or macOS:

```sh
curl -fsSL https://raw.githubusercontent.com/koltyakov/decide/main/scripts/install.sh | sh
```

Windows, from PowerShell, CMD, or Bash:

```powershell
powershell.exe -NoProfile -c "irm https://raw.githubusercontent.com/koltyakov/decide/main/scripts/install.ps1|iex"
```

Installers require published [GitHub releases](https://github.com/koltyakov/decide/releases) and verify SHA-256 checksums. Unix installs to `~/.local/bin`; add it to `PATH` if needed. On Windows, open a new terminal to reload PATH. Set `DECIDE_VERSION` to pin a release or `DECIDE_INSTALL_DIR` to choose a directory.

Installers do not configure credentials or agent integrations.

| Platform | Needs |
| --- | --- |
| macOS | Apple silicon, macOS 15 or newer |
| Linux | x86-64 or arm64, any distribution |
| Windows (experimental) | x86-64 |

Blood cannot build for Intel Macs or Windows on Arm yet. v0.2.3 is the last release for them: set `DECIDE_VERSION=v0.2.3`.

### Upgrade, verify, and uninstall

Rerun the installer to upgrade. It pins one release, checks the binary's SHA-256 against that release's `checksums.txt`, runs the binary once, and then replaces the old one. On Apple silicon it installs the native arm64 build even from a Rosetta shell. On Windows it moves a running `decide.exe`, such as an MCP server, aside rather than failing. It preserves the user `PATH` registry type and updates the current session. Installed skills are not changed automatically; refresh the ones Decide manages:

```sh
decide install-skill --refresh
decide version --json
```

`--refresh` rewrites existing skill files that carry Decide's managed marker, for every client, globally or with `--project DIR`. It never creates new integrations, follows symlinks, or touches unmanaged files. `version --json` reports the version, OS, architecture, and executable SHA-256 for diagnosing an install.

Installers verify checksums, not signatures. Release CI signs `checksums.txt` and `decide-manifest.json` with Sigstore. To verify a release by hand before trusting its checksums:

```sh
cosign verify-blob --bundle checksums.txt.sigstore.json \
  --certificate-identity-regexp '^https://github.com/koltyakov/decide/\.github/workflows/release\.yml@' \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com checksums.txt
```

To uninstall, run `scripts/uninstall.sh` or `scripts/uninstall.ps1` (the PowerShell script also removes the `PATH` entry); `make uninstall` runs the one for your platform. A build from an earlier `go install` lives in `GOBIN`; remove it there. Uninstalling keeps saved credentials, MCP entries, and skills; remove those by hand.

## Connect a provider

```sh
decide providers connect official
decide providers status
decide capabilities
```

`connect` uses an environment or saved key, or prompts for one. It verifies the connection before saving; failed verification leaves saved settings untouched. Saved keys are tied to the verified endpoint. To change it, pass `--key-stdin` to `providers connect` and supply a replacement key through stdin. Keep keys out of command arguments and agent chat.

Decide defaults to TypeSafe's `jev-latest`. Run `decide providers list` to see other providers. To choose a model when connecting, pass `--model MODEL_ID`. The [provider guide](docs/providers.md) lists model IDs, credentials, and which models support images and Box.

Use `decide providers use PROVIDER` to change the saved default. `providers list` and `providers status` distinguish a key in the store (`keyStored`) from one available for the effective endpoint (`keyAvailable`). These checks are offline. Official connection tests use model discovery; some other providers require a small billable decision.

## Install MCP and skills

Install either or both. MCP exposes tools; the skill teaches CLI usage. Both install globally by default.

```sh
decide install-mcp opencode
decide install-skill opencode
```

Replace `opencode` with `claude`, `codex`, `cursor`, `copilot`, `devin`, `windsurf`, `antigravity`, or `agents`. Add `--project .` for project-local installation, except legacy Windsurf MCP. Reload MCP in your host if needed.

Then ask your agent:

> Use Decide to classify these support tickets as billing, technical, or needs review.

MCP provides `noul`, `choice`, `score`, `box`, `systemone`, offline `capabilities`, and provider `models` discovery. Credentials stay outside agent configuration. For other MCP hosts, configure a stdio server running `/absolute/path/to/decide mcp`. See [client paths, discovery, and tool schemas](docs/agents.md).

To allow experimental images and Box, install MCP with `decide install-mcp opencode --experimental-images`. Tool calls cannot enable this permission or change the provider or endpoint.

## Run a decision

```sh
decide noul --instructions 'Does this message need attention today?' \
  --state 'The payment integration is down. Please fix it today.'

decide choice --instructions 'Which team should handle this?' \
  --state 'Please refund the duplicate charge.' \
  --criteria '{"billing":"Invoices, charges, refunds","technical":"Bugs and integrations","review":"Unclear"}'

decide score --instructions 'How severe is this incident?' \
  --state 'Checkout is unavailable for all customers.' \
  --criteria '["No service impact","Partial outage","Full outage"]'
```

`--state` is literal text. Use `--state-file PATH` for a file, `--state-file -` for stdin, and `--state-format json` for structured state. Instructions and criteria also have explicit file flags. Strings such as `@path` never trigger file reads. Omit a provider, file, or project argument to use its default where supported. An explicitly empty or whitespace-only argument is a usage error.

Output is native JSON on stdout; JSON errors go to stderr. Add `--pretty` for readability or `--output value` to extract one answer. Noul returns a probability, not a boolean; Score is zero-based and may be fractional. See the [CLI skill](skills/decide/SKILL.md) for image inputs and more examples.

## Preview, gate, and batch requests

From a checkout:

```sh
decide systemone examples/triage.json --dry-run
decide systemone examples/triage.json --answer urgent --at-least 0.9
decide batch examples/triage.json --states examples/states.jsonl --jobs 4
```

`--dry-run` validates and previews the encoded request without a key or API call. Preview output includes supplied content, so keep it private. It requires JSON output and does not predict model accuracy or server acceptance.

Gates use only thresholds you supply: `--at-least`, `--at-most`, repeatable `--is`, `--min-confidence`, or a `--policy` array to gate several answers. Exit `5` means a valid decision did not meet the gate, not an API failure. Probability and confidence are different; missing confidence fails a requested confidence gate. Multi-question gates and value output require `--answer NAME`.

Batch validates the recipe once, reuses it for each JSONL state, preserves input order, and reports record failures explicitly. Exit `6` means some records failed; `--from-index` and `--only-failed` resume without changing indices. See [workflow controls](docs/workflows.md) for policies, reusable requests, and batch limits.

## Build and test

Requires the Blood version pinned in [`package.blood`](package.blood) and Clang 16 or newer. Apple's Clang does not work with Blood 0.0.22, so on macOS install LLVM and point `BLOOD_CC` at it:

```sh
brew install llvm@20
export BLOOD_CC="$(brew --prefix llvm@20)/bin/clang"
```

Then:

```sh
make deps
make check lint test
make build
```

`make build` produces `bin/decide`; `make install` builds it and runs `bin/decide install-self --refresh-skills`, which copies the binary to the installers' location (`DECIDE_INSTALL_DIR`, `~/.local/bin`, or `%LOCALAPPDATA%\Programs\decide`) and refreshes existing managed skills. On Windows, only the PowerShell installer adds that directory to `PATH`. An existing destination is never executed: identical bytes are reused, and other files are replaced only when they are builds of `decide`, including the earlier Go releases. `make uninstall` runs the platform uninstall script. Tests use in-memory services and loopback servers, never live credentials. `make release-local` builds and verifies a bundle for your platform; `make ci` runs every local check and needs Docker. See `make help` and the [contributor guide](AGENTS.md).

## Documentation

- [CLI skill and scenarios](skills/decide/SKILL.md), [example payloads](examples).
- [Agent integrations and MCP](docs/agents.md), [providers and model support](docs/providers.md).
- [Workflow controls](docs/workflows.md), [architecture](docs/architecture.md), [design decisions](docs/design.md).
- [API references](docs/api-reference.md), [contributor guide](AGENTS.md).

## Limits and trust

Decision calls may be billed. Decide never automatically retries a request, downgrades a model, or switches providers. Endpoint overrides receive credentials, so use only trusted endpoints. HTTPS is required except on loopback, and redirects are disabled. Connections use IPv4 and ignore `HTTP_PROXY` and `HTTPS_PROXY`.

Connections need TLS 1.3 and a certificate that matches the host and chains to a system root. Blood does not check certificate revocation or use post-quantum key exchange, and its TLS is unaudited. On Linux, `SSL_CERT_FILE` names a PEM bundle that replaces the system roots; if it can't be read, HTTPS fails instead of falling back. On macOS and Windows, add a private CA to the system store. `localhost` always means `127.0.0.1`, whatever DNS or the hosts file says.

Saved keys are plain text in one file. On Linux and macOS it is created for its owner only, and a saved key is refused if other users can access the file: fix that with `chmod 600` and replace the key if others may have read it. On Windows the file relies on your profile folder's permissions. Provider environment keys are not tied to an endpoint, so they go to whatever endpoint you configure.

Images and Box are experimental and need explicit opt-in on a supporting provider. A Box has no not-found result; pair it with a presence question. Decide never acts on coordinates or treats a model answer as authorization for a downstream action.

## Licence

[MIT](LICENSE)
