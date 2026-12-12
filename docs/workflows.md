# Workflow controls

Jev request and response fields retain their API meanings. These features are client-side controls around a native System One call.

## Offline preflight

Every primitive, `systemone`, and `batch` accepts `--dry-run`. Preflight uses the same request and image encoder as execution. It resolves provider settings, validates questions and policies, and reports the actual encoded body size without a network call or key requirement.

```sh
decide systemone examples/triage.json --dry-run
decide batch examples/triage.json --states examples/states.jsonl --dry-run
```

Preview fields include `provider`, `endpoint`, `model`, `request`, `headers`, `bodyBytes`, `uncompressedBodyBytes`, `compression`, `uploads`, and `policy`. `bodyBytes` is the transmitted size after optional compression; `uncompressedBodyBytes` includes the encoded JSON or multipart framing before compression. The request remains a readable JSON object, not compressed bytes. Headers omit authorization. Upload metadata contains reference, format, and bytes, not file contents. Inline base64 assets remain in the CLI preview's request by default. `--preview-images summary` replaces inline image bytes, including OpenRouter data URLs, with `[omitted: N image bytes]` while keeping every other member and the encoded sizes. MCP `dryRun` always uses the summary, because the caller already holds the bytes. Supplied state and instructions are printed, so don't send previews to public logs.

Official/custom calls accept `--compression gzip`, `--compression x-gzip`, or `--compression zstd`; the default is `none`. Preflight and execution use the same compressed body. Both sizes must fit 32 MiB. Compression cannot bypass native limits and never enables an automatic fallback or retry. Batches reuse the invocation's compression setting independently for each record.

A successful preflight is not a guarantee of server acceptance, model availability, context fit, or accuracy. Processed-image expansion and token budgets remain server checks. Nothing is uploaded during preflight.

## Acceptance policy

Policies are optional. No default threshold is applied. An explicit policy must contain at least one rule. Empty arrays, empty objects, and policies containing only `answer` fail before a provider call. A policy selects one question and combines its rules with AND:

| CLI flag | MCP policy field | Applies to |
| --- | --- | --- |
| `--answer NAME` | `answer` | Explicit question selection; required with multiple questions |
| `--at-least N` | `atLeast` | Minimum Noul probability or Score level |
| `--at-most N` | `atMost` | Maximum Noul probability or Score level |
| `--is KEY`, repeatable | `is`, a string or array | A declared Choice option; with several keys, any one of them |
| `--min-confidence N` | `minConfidence` | Choice, Score, or Box confidence |

`atLeast` and `atMost` together form a closed range and `atLeast` must not exceed `atMost`. Use `atMost` for a low-risk gate instead of inverting the question.

To gate several answers, pass a policy array. The CLI takes it as literal JSON in `--policy`; MCP takes it as `policy`. Every rule of every policy must pass. Each policy in an array needs at least one rule, and there are at most 64 policies. `--policy` replaces `--at-least`, `--at-most`, `--is`, and `--min-confidence`. With `--policy`, `--answer` only selects `--output value`. Policy members are matched exactly, so a misspelled rule such as `atleast` is an input error, never a silently disabled gate:

```sh
decide systemone examples/triage.json \
  --policy '[{"answer":"urgent","atMost":0.2},{"answer":"team","is":["billing","technical"]}]'
```

Confidence is not probability. Noul has no confidence gate; use its probability. A confidence gate fails when the value is missing, null, non-numeric, non-finite, or outside 0 to 1. This remains true for `minConfidence: 0`.

Thresholds must fit the question's range. A score with three levels supports 0 to 2; a Noul supports 0 to 1. Omit policy members you don't use. An explicit `null`, an unknown Choice key, a missing question selection, or a policy for the wrong primitive fails before an API call.

The native response is unchanged except for explicit client metadata when a gate is requested. One policy adds `_decide.policy` and `_decide.gate`:

```json
{
  "model": "jev-latest",
  "answers": {"urgent": {"type": "noul", "noul": 0.8}},
  "_decide": {
    "policy": {"answer": "urgent", "atLeast": 0.9},
    "gate": {
      "answer": "urgent",
      "passed": false,
      "checks": [{"rule": "atLeast", "passed": false}]
    }
  }
}
```

Multiple policies add `_decide.policies`, `_decide.gates` in the same order, and `_decide.passed`. A one-element array uses the single-policy shape above. CLI exit status is 5 for any valid rejection. There is no extra error on stderr. MCP returns this as a successful tool result, not a tool error. Invalid requests and provider failures still use their normal error channels.

`--output value` extracts the primitive value and retains gate exit behavior. With multiple questions, specify `--answer`. `--output raw` bypasses client metadata and cannot be combined with acceptance rules. JSON output preserves native answer keys; it does not replace them with a universal value field.

In shell code, distinguish exit 5 from other nonzero codes if an API failure must not be treated as an ordinary rejected decision. Decide does not run shell commands or change permissions based on an answer.

## Reusable native requests

`systemone` accepts the API's JSON request. `--state`, `--state-file`, and `--state-format` can replace its state while preserving questions, assets, and extension fields:

```sh
decide systemone examples/triage.json --state-file ticket.json --state-format json
```

A recipe may omit state only when a caller provides it. A request file with state works unchanged. The same recipe can be used by `batch`, where every JSONL row replaces state.

Model precedence is explicit `--model`, request `model`, custom-provider `DECIDE_MODEL`, saved connection model, provider default. Choice options and score criteria retain their declared structure and descriptions. No question DSL or template interpolation is added.

## JSONL batches

```sh
decide batch examples/triage.json --states examples/states.jsonl --jobs 4
```

Each non-empty line is a state string, object, or array. Scalars such as numbers and booleans are invalid native states and produce record errors. Local paths in records stay text. Batches don't interpret JSON members as filenames.

Each output line corresponds to one non-empty input line in the same order:

```jsonl
{"index":0,"ok":true,"response":{"answers":{"urgent":{"noul":0.8}}}}
{"index":1,"ok":false,"error":"API HTTP 429 (rate limited); not retried; retry-after 5s","code":4}
```

The command processes independent records after per-record errors. It reports all results, then exits 6 if any records failed, otherwise 5 if any gates were rejected, otherwise 0. A rejected record has `ok: true`, a valid response, and `code: 5`. No error is silently converted into a decision.

The default `--jobs 1` makes request spending serial and explicit. Values up to 16 use a sliding window: at most `--jobs` requests are in flight, and at most twice that many records are held for in-order output. When a record finishes, the next one starts even if an earlier record is still running. A slow record delays only its own output until the reorder buffer fills, so memory stays bounded. Each line is limited to 32 MiB; memory grows with the window and request bodies, not the entire input stream. Output is compact JSONL; `--pretty` and non-JSON output are rejected.

The recipe is validated once, before any state is read: its questions, provider rules, image opt-in, and inline assets, with each inline image decoded once. A recipe error is a usage error (exit 2), not one failure per record. Each record then validates only its state and the asset references the recipe's questions don't already contain. A stored key is read once per batch. If it is missing, every record still reports the authentication failure.

Records keep their original zero-based `index` when resuming. `--from-index N` skips earlier non-empty records. `--only-failed FILE` reads prior batch output and selects indices whose **last** record in that file has `ok: false`. Concatenate runs oldest first. A later success, including a rejected gate, clears an earlier failure. Each selected index runs once, in the order of the original states.

A blank `--only-failed` path or `-` is a usage error before any records run. If the states input ends before any of the selected indices, Decide emits the rows it processed, reports the missing indices, and exits 2. Indices below `--from-index` are excluded from this check. Billing for interrupted or failed requests depends on the provider.

Cancellation stops starting records and reaches in-flight HTTP requests. Completed calls can still be billed; no interrupted request is automatically retried. An unreadable or oversized input line stops scanning with an input error, after any already processed rows.

Batch supports native inline assets in the recipe and state references in each row. It does not accept file-attachment flags or read per-row image paths. Use a normal multipart `systemone` call for local image files, or construct native inline asset recipes for batch use.
