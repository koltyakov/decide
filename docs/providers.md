# Providers and Jev versions

Provider references and public catalogs checked November 29, 2026. TypeSafe's [model changelog](https://docs.typesafe.ai/changelog.md) still lists **Jev 1.14.0**, released October 14, as the latest release. Image input and Box remain experimental. Each gateway has its own model IDs and request contract.

## Version policy

| Provider | Default | Explicit stable pin | Published scope |
| --- | --- | --- | --- |
| TypeSafe official | `jev-latest` | `jev-1.14.0` | Current stable; images, Box, long-context opt-in |
| OpenRouter | `~typesafe/jev-latest` | `typesafe/jev-1.14` | Current Jev; images and Box through Decisions |
| OpenCode Go | `jev-1.14` | Same | Subscription; Jev, GPT and Gemini text decisions in Decide |
| OpenCode Console | `jev-1.14` | Same | Pay as you go; also lists `jev-1.13` and `jev-1.13-free` |
| LLM Gateway | `jev-latest` | `jev-1.14.0` | Native System One route; inline images and Box on 1.14 |
| ngrok AI Gateway | `jev-latest` | `jev-1.13.0` documented at launch | Native text decisions; log the resolved version |
| Vercel AI Gateway | `typesafe-ai/jev-1.14.0` | Same | Explicit current model route; image/Box integration not documented for this adapter |
| AI/ML API | `typesafe/jev` | `typesafe/jev-1.14` | Latest alias; native inline assets and Box |
| DigitalOcean | `typesafe-jev-1.13.0` | Same | Its current catalog still lists 1.13; text/JSON only |
| Cloudflare Jev | `typesafe/jev` | No versioned route documented | Jev 1.13; beta inline images, no Box |

Prefer official, OpenRouter, or AI/ML API for the current full Jev image/Box contract. The CLI does not invent newer model IDs for lagging providers, silently downgrade after an error, or change provider credentials as a fallback.

TypeSafe's `jev-preview` currently points to 1.14.0 too, but can advance ahead of stable. Select it explicitly with `--model jev-preview`; it is not the default. Aliases follow upstream updates without a CLI release, whereas explicit pins stay fixed. Log the response's `model`, and retune acceptance thresholds before changing a pin. Saved connection models and request models are not overwritten when built-in defaults change.

```sh
decide providers connect official --model jev-1.14.0
decide providers connect openrouter --model typesafe/jev-1.14
decide providers connect aimlapi --model typesafe/jev-1.14
decide noul --provider official --model jev-preview --instructions 'Urgent?' --state 'Please fix today.'
```

## Connection checks and discovery

All providers work through `decide providers connect/use/status/test/disconnect`. `list` and `status` report `family`, model settings, key source, and `capabilities`. `family: clef` is deliberately distinct from `family: jev`. Capabilities describe TypeSafe-style assets and opt-in headers, not unrelated media APIs. Omit the provider on `status`, `test`, or `disconnect` to use the selected provider. A blank provider name is an error.

`list` and `status` check local settings without contacting providers. In `list`, command-line overrides apply to the selected row. Other rows use their own environment, saved settings, and built-in defaults.

- `configured` means the store has connection settings. `keyStored` means it contains a non-empty key for that provider.
- `keyAvailable` and `ready` mean the configuration resolves and a key is available for the effective endpoint. `keySource` is `store`, `environment`, or an empty string when unavailable.
- If the saved key belongs to another endpoint, `keyStored` stays true. Without an environment override, `keyAvailable` is false and `keyError` explains the mismatch. With an environment key, `keySource` is `environment` and the saved binding stays intact.

Decide binds a saved key to the exact decision URL it verified, including the path. Catalog requests use the binding for the decision URL from which their route is derived. A different endpoint requires a replacement key via `providers connect PROVIDER --endpoint URL --key-stdin`. An environment key can override a saved key for one-off requests, but `connect` cannot use it to move a saved key to another endpoint. Failed verification keeps the previous binding. `status` omits invalid endpoints and reports `ready: false`.

For older stores, Decide uses the saved endpoint or the provider's fixed default. If neither exists, as with an account-derived Cloudflare URL, reconnect with `--key-stdin`. Changing a Clef model also changes its generated endpoint. When piping a key, close the writer to finish input. Ctrl+C interrupts a pending read before verification or saving.

- Official and DigitalOcean connection checks use an authenticated models GET. This tests catalog access, not inference availability for every model or account tier.
- Other connection checks send one Noul request with the selected model, which can incur charges. Public catalog access alone does not verify a key.
- `decide models` supports official/custom catalogs with `models[].name` and DigitalOcean, OpenCode Go/Console, LLM Gateway, and OpenRouter catalogs with `data[].id`. Responses retain provider metadata. OpenCode and LLM Gateway also list models for endpoints other than decisions.
- OpenRouter discovery requests `output_modalities=decisions`; the ordinary chat-model listing excludes Jev decision models.
- Discovery may list aliases rather than every accepted version pin. Use documented version identifiers when reproducibility matters.
- `decide capabilities` and the MCP `capabilities` tool inspect local provider/model capabilities and process permissions without a key or network call. They never verify live access. The MCP `models` tool exposes the same explicit catalog GET as `decide models`.

## Request compression

Official/custom routes support `--compression none|gzip|x-gzip|zstd`, default `none`. Both JSON and multipart bodies use one compression layer after validation and encoding. The client checks the original and compressed body against 32 MiB and limits zstd's window to 8 MiB. Compression does not increase image, expanded-request, or context limits. Custom proxies must implement the TypeSafe compression contract themselves.

Other gateway contracts do not establish request compression support, so the client rejects non-`none` compression before HTTP on those routes. No compression failure triggers a retry, fallback encoding, or provider switch. Catalog GETs are not compressed. MCP compression is set on the server process, not by tool arguments.

Source: [TypeSafe request compression](https://docs.typesafe.ai/api/errors.md#compression).

## OpenCode Go and Console

| Decide provider | System One endpoint | Supported decision IDs |
| --- | --- | --- |
| `opencode-go` | `https://opencode.ai/inference/go/systemone/v1/systemone` | `jev-1.14`, `gpt-6-luna-decision`, `gemini-decision-1` |
| `opencode` | `https://opencode.ai/inference/systemone/v1/systemone` | The same three, plus `jev-1.13` and the limited-time `jev-1.13-free` |

Use `OPENCODE_API_KEY` or `decide providers connect PROVIDER`. The providers share the documented environment variable but keep their saved keys and model pins separate. Send the bare model ID. Decision requests do not need `x-opencode-session`. `decide models --provider opencode-go` reads the Go workspace catalog; look for entries with `type: decision`.

Decide supports text and structured JSON for Noul, Choice, and Score on all five models. OpenCode documents image parts for GPT and additional media for Gemini; this adapter does not send those parts or enable TypeSafe image assets, Box, long-context headers, or compression. Use representative examples to check thresholds when switching models.

Sources: [Go decision models](https://opencode.ai/docs/go#decision-models), [Console Jev and other decision models](https://opencode.ai/docs/console/models#jev), [model list API](https://opencode.ai/docs/console/api/models).

## LLM Gateway and ngrok

`llmgateway` uses `LLM_GATEWAY_API_KEY` and `https://api.llmgateway.io/v1/systemone`. This TypeSafe-compatible route accepts Jev aliases and pins, inline PNG/JPEG assets, and Box on 1.14. LLM Gateway calls this a [legacy route](https://docs.llmgateway.io/features/system-one); its newer `/v1/decisions` uses different request and answer fields. Decide uses the System One route and checks image opt-in locally.

`ngrok` uses `https://gateway.ngrok.ai/v1/systemone`. Supply an ngrok AI Gateway access key via `NGROK_AI_GATEWAY_API_KEY` or the saved connection. Decide uses a dedicated environment name because Vercel also uses `AI_GATEWAY_API_KEY`. The [ngrok Jev guide](https://ngrok.com/changelog/ai-gateway-typesafe-jev) documents text decisions and says the gateway removes fields other than `model`, `state`, and `questions`.

## Gateways with deployment-specific URLs

[Zuplo](https://zuplo.com/docs/ai-gateway/jev) accepts a gateway app key at the app's `/v1/systemone`, with a configured model name such as `jev/jev-latest`. [TrueFoundry](https://www.truefoundry.com/docs/ai-gateway/typesafe) uses a gateway key and `account-name/model-display-name` at its `/v1/systemone`. Use `custom` with your actual, trusted endpoint and model:

```sh
decide providers connect custom --endpoint "$SYSTEMONE_ENDPOINT" --model "$GATEWAY_MODEL"
```

The `custom` capability report describes the TypeSafe contract; it cannot discover which features a deployment forwards. Start with text decisions. Zuplo's separate model catalog requires a gateway-specific header and is not supported by `decide models --provider custom`.

## DigitalOcean

Endpoint: `https://inference.do-ai.run/v1/systemone`.

Use a Serverless Inference **model access key**, stored with `decide providers connect digitalocean` or supplied through `DIGITALOCEAN_MODEL_ACCESS_KEY`. The CLI uses this dedicated name to avoid accidentally picking up a broader account-management token.

Requests and responses use native System One JSON. Model discovery uses `https://inference.do-ai.run/v1/models`. Some subscription tiers cannot invoke Jev even if the key can access the catalog. Its published Jev contract is text/JSON, Noul/Choice/Score, no image/Box or TypeSafe long-context opt-in.

Sources: [System One API](https://docs.digitalocean.com/products/inference/how-to/use-system-one-api/), [available models](https://docs.digitalocean.com/products/inference/details/models/), [model discovery](https://docs.digitalocean.com/products/inference/how-to/retrieve-available-models/).

## Cloudflare Jev

Provider: `cloudflare`. Routing model: `typesafe/jev`.

Requires `CLOUDFLARE_ACCOUNT_ID`, 32 hexadecimal characters, and a Workers AI token from `CLOUDFLARE_API_TOKEN` or the saved provider key. The REST endpoint is `https://api.cloudflare.com/client/v4/accounts/ACCOUNT/ai/run`.

The adapter turns the native request into `{"model":"typesafe/jev","input":<native state/questions>}`. It doesn't copy the routing model into the inner Jev model field. The catalog shows a native decision response; Workers AI can also return `success`/`result` REST envelopes. Both are supported, but explicit failure, missing envelope success, or malformed results never fall back to apparent answers. Error messages from the service are not reflected.

The route exposes Noul, Choice, and Score. Cloudflare now documents beta image classification with inline `input.assets`; local image files use the same encoding. Pass `--experimental-images`. Box and TypeSafe's long-context header are unavailable on this route.

Source: [Cloudflare Jev](https://developers.cloudflare.com/ai/models/typesafe/jev/).

### Clef is a separate model family

`--provider clef` defaults to `clef-flash`. Use `--model clef` or `--model clef-omni` to select another family member. Endpoints include the model path, for example `/ai/run/@cf/cloudflare/clef-omni`, and responses must be successful Workers AI envelopes.

Clef is **not TypeSafe Jev**. Its token environment variable and account ID are shared with Cloudflare Jev, but saved provider keys/settings remain isolated. Its native `images` extension may be sent through a raw System One request; this CLI does not translate TypeSafe assets into Clef media.

Earlier development builds called the Clef adapter `cloudflare`. Reconnect explicitly as `clef` to keep using it. Saved Cloudflare settings with an explicit Clef model or endpoint are rejected with a migration hint; they are not silently reinterpreted as Jev or rewritten.

Sources: [Clef Flash](https://developers.cloudflare.com/workers-ai/models/clef-flash/), [Clef Omni](https://developers.cloudflare.com/workers-ai/models/clef-omni/).

## AI/ML API

Provider: `aimlapi`. Endpoint: `https://api.aimlapi.com/v1/decisions`. Key: `AIMLAPI_KEY` or the saved provider key.

The default `typesafe/jev` alias currently resolves to 1.14. Use `typesafe/jev-1.14` to pin it. Native question fields and response metadata, including `meta`, are preserved. This API requires instructions on each question and at least two Score levels; these constraints are checked locally.

Images use native `assets` with base64, not multipart. Local `--image` files are converted to inline assets, with the same generated references or explicit request references as other CLI calls. No TypeSafe opt-in header is added, but the CLI still requires `--experimental-images` to authorize the experimental feature. Its explicit 1.13 model pin disables Box. The provider documents a 262,144-token context without the TypeSafe long-context header.

Sources: [Jev 1.14 API](https://docs.aimlapi.com/api-references/decision-models/typesafe/jev-1.14), [model catalog](https://aimlapi.com/providers/typesafe-ai).

## OpenRouter

Provider: `openrouter`. Endpoint: `https://openrouter.ai/api/alpha/decisions`. Default: `~typesafe/jev-latest`; stable pin: `typesafe/jev-1.14`. Key: `OPENROUTER_API_KEY`.

TypeSafe-style `assets` are currently ignored by the Decisions API. The CLI therefore replaces each referenced image with OpenRouter's native `image_url` part and removes the asset map. Replacement works in state, structured instructions, and criterion values. A reference embedded in a string becomes an array of text/image parts in reading order. References match only as whole tokens: a reference whose edge is a letter, digit, `_`, or `-` doesn't match next to another such character, so `photo` is not replaced inside `photography`. At one position the longest reference wins. Whole-string references take precedence; object keys are never replaced. Each asset is validated and decoded once during preparation, including the 78,400-pixel minimum.

Validation and replacement use the same non-overlapping matches. If the assets are `photo` and `photo.jpg`, the text `photo.jpg` references only the latter. Include a separate `photo` occurrence or remove the unused asset. Each inline asset's declared format must match its bytes. Decide normalizes `jpg` to `jpeg` without re-encoding the image.

Direct native parts in state/instructions/criteria are supported too. They must contain inline PNG/JPEG data URLs; remote URLs are rejected and never fetched. Native parts cannot bypass opt-in, image validation, dimensions, or byte limits. Each occurrence counts toward a bounded image-reference expansion budget before encoding, so a repeated large image cannot create unbounded output.

Images and Box are experimental and need `--experimental-images`. Box is disabled for explicit 1.13 pins. OpenRouter controls long-context mode automatically, including for images; the CLI doesn't send TypeSafe's long-context header. Cost and provenance fields such as `usage.cost`, `provider`, and `id` are preserved.

Sources: [Jev guide and current IDs](https://openrouter.ai/docs/guides/community/jev), [multimodal Decisions contract](https://openrouter.ai/docs/guides/community/multimodal-decisions).

For text decisions, `--model` can also select another ID from `decide models --provider openrouter`, such as `google/gemini-decision-1`, `openai/gpt-6-luna-decisions` (plural on OpenRouter), or `cloudflare/clef-omni`. The same decision commands and gates apply. Some models require particular state shapes. Decide enables its OpenRouter image translation and Box only for known Jev routes; a new catalog entry does not inherit Jev capabilities. Other decision families without a specific local label report `family: decision`.

## Vercel, official, and custom

Vercel uses the explicit current `typesafe-ai/jev-1.14.0` model in the `ai-model-id` header. Native Noul questions are translated to its boolean evaluation type and normalized back to Noul answers. The generic `typesafe-ai/jev` alias includes a DigitalOcean route too; the explicit current pin avoids assuming that older route is already 1.14. Image/Box request handling is not inferred from model-version availability.

Vercel also publishes a [TypeSafe-compatible route and HTTP evaluation API](https://vercel.com/changelog/ai-gateway-now-supports-typesafe-clients-and-http-api-for-jev). The built-in `vercel` adapter continues to use the evaluation-model protocol described above.

The official default is `jev-latest`, currently `jev-1.14.0`. It accepts native inline assets, multipart files, and the experimental images and long-context headers. `custom` assumes this native contract at a user-supplied trusted endpoint; the actual proxy must implement it. Model IDs are not translated between providers automatically.

Sources: [TypeSafe models](https://docs.typesafe.ai/models.md), [Vercel Jev 1.14.0](https://vercel.com/ai-gateway/models/jev-1.14.0), [Vercel generic Jev route](https://vercel.com/ai-gateway/models/jev).
