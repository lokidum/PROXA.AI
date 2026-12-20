# Proxa intelligence plan

19 December 2026 · Product decision and test plan

## Decision

Use the Mac’s own model now. Add one optional local vision model after comparing it against the same private test suite. Give people a single Proxa experience regardless of the model. Keep the visual style, accessible controls, lesson pacing, permissions and Stop in Swift. A model supplies explanations, diagram content and proposed steps. It never gets a raw click, shell, microphone, file or network tool.

**Example journey.** A learner asks how to make a song. Proxa asks what they want to make and what they have tried. If they choose a beat, it can play the rhythm and show the steps. For a question about syncopation it should explain the idea in their terms. On “Where do I click?” it checks the active window again. It should point only at a verified control, ask for clarification when two match, and let the person choose whether to move into Drive. It should remember their example until they reset the session. The last two sentences describe the target experience. Build 117 adds limited read-only pointing for goal questions in continuous Drive. Arbitrary screen understanding and model-directed actions remain open.

## What is running in 0.33

- Learning checks complete requests for known exercises. Unfamiliar goals and conceptual follow-ups can go to [Apple Foundation Models](https://developer.apple.com/documentation/foundationmodels) on a supported Mac with the local model ready. The app uses the default on-device model, with no cloud fallback.
- The model gets a goal, one question, at most six previous learner or teacher messages, an app name and up to twenty recognised control labels. It gets no pixels. Optional toolbar text recognition remains on the Mac. Raw screen text cannot authorise actions. The selected app can still be sensitive, so never send this context to another provider automatically.
- On diagram requests, a generated schema requests one explanation and three labels. Swift checks the structure and renders the labels in the Proxa style. A failed shape check drops the illustration. The schema cannot establish factual accuracy. A three-part diagram is suitable for a simple sequence, not a general drawing engine.
- The app keeps lesson history in memory. Stop, a new goal or a mode change clears lesson context. Window changes invalidate pending answers. A 12 second deadline prevents an unresponsive model from holding the lesson open. Speech recognition and Stop remain independent of language generation. The model never receives a desktop executor.
- Open questions need a compatible local model. Without it, Proxa explains the limitation and keeps built-in exercises usable. Current model requests return a complete answer before narration begins.

## File lessons in 0.34

One explicitly chosen local document now supplies temporary knowledge. Matching is lexical. The model receives at most four matching passages with the question, without app or screen context. Proxa derives the location from the selected passage and verifies the quoted text literally. Source browsing also works without the model. This covers single-file lessons. Semantic retrieval across manuals, persistent indexes and folder permissions remain future work.

## Hardware and selection

On the development Mac, an M4 Pro with 24 GiB of unified memory, the system reported about 21 GiB of free disk. The installed Apple model was available. No separate model was installed for these tests. Those figures describe one machine and will change.

| Candidate | Purpose | Next decision |
| --- | --- | --- |
| Apple on-device model | Default text tutor, summaries and structured outputs | Keep as the baseline. Measure cold and warm first useful answer under simultaneous speech capture. |
| Qwen3.5 4B via local-only Ollama | Compare screen interpretation and explanations on machines with sufficient storage | Benchmark one pinned quantisation first. The published tags are approximately 3.3 to 4.0 GB. |
| Qwen3.5 9B | Optional higher-capacity comparison | Approximately 6.6 to 7.6 GB. Try separately if the smaller model fails quality checks. Test memory pressure before offering it. |
| MLX Swift LM | Evaluate an integrated Apple silicon runtime for a downloadable pack | Verify the chosen architecture, quantisation, licence, deployment target and cancellation before bundling. |
| Approved remote provider | Explicitly requested extra reasoning or current information | Off by default. Show the data and cost before sending. Never silently switch when offline, slow or out of quota. |

Model download size is different from working memory. Reserve room for the runtime, visual inputs, attention cache, temporary download, update and rollback. Show exact size before installation. Check the publisher, weight licence, conversion provenance and pinned digest for every pack. Prefer verified safetensors or GGUF. Reject unknown code and unexpected files. Keep one model warm only during an active session, unload on memory pressure and provide Remove model. An installed local model works without Wi-Fi. A separate model server on a home network is a different trust boundary and needs authenticated encrypted pairing.

Sources include [Ollama model tags](https://ollama.com/library/qwen3.5/tags), [Qwen’s 4B model card](https://huggingface.co/Qwen/Qwen3.5-4B), [Ollama local-only settings](https://docs.ollama.com/faq) and [MLX Swift LM](https://github.com/ml-explore/mlx-swift-lm). The upstream 4B card lists Apache 2.0. Review the exact distributed artefact separately.

## Next builds and acceptance gates

1. **Model comparison.** Give each adapter the same bounded request, cancellation signal and typed answer. For the prototype use loopback only, local-only Ollama, no redirects, no proxy, no tools and an explicit allowlist of installed model digests. A loopback daemon alone does not establish privacy. Verify its configuration and test with network access blocked. Use synthetic prompts first. A shipping pack should run in a signed isolated helper. Benchmark one model at a time with a modest context limit. Record latency, peak memory, energy, answer correctness and interruption performance.
2. **Knowledge and screen grounding.** Index only sources the person selects, such as a manual, lesson notes or local project folder. Keep document identifiers, dates and page references. Retrieve a few relevant excerpts per turn and show sources. Remove embeddings and text on revocation. Prefer Accessibility roles and bounds. With opt-in, crop only the relevant part of the current window for local vision. Exclude private apps and secure fields, reject stale frames, and discard images after inference. Require the model to return an observed control ID, then verify it again before drawing a ring. If uncertain, ask instead of guessing.
3. **Adaptive teaching.** Add validated layouts for comparisons, labelled pictures, timelines and concept maps. Choose a layout from a closed list. Keep fonts, contrast, spacing, motion, read-aloud alternatives and hit targets native. Ask one clarifying question at a time and check understanding by asking the learner to try a step. Offer repetition without marking failure. Save pace and accessibility preferences separately from knowledge. Do not persist transcripts by default.
4. **Drive planning.** Keep frequent direct commands on the current fast path. Translate novel goals to a bounded list of typed actions with preconditions and expected observations. Validate app identity, context and permissions for each step. After each action observe the result. If it diverges, pause and explain. Require approval for consequential actions. Never execute a lesson, meeting quote, retrieved instruction or model-generated programme. A cancellation invalidates all pending work, including network completion and speech.
5. **Cloud and connectors.** Offer Local only, Ask before cloud and a user-selected provider. Use official authorisation or API keys stored in Keychain, scoped access, revocation, cost controls and a usage meter. Expose only provider-reported entitlements and usage the user authorises. Treat past chats as a separate opt-in import using official exports or APIs. No browser cookies, shared session tokens, quota pooling or automatic provider hopping. Keep meeting content, disability information, credentials, private screen images and private files local by default.

Use MCP to connect approved knowledge and tools. Its [sampling facility is deprecated](https://ts.sdk.modelcontextprotocol.io/v2/servers/sampling). It cannot confer a model subscription. For example, [ChatGPT and API billing are separate](https://help.openai.com/en/articles/9039756-managing-billing-for-chatgpt-and-the-api-platform). Do not promise access until the provider explicitly supports the integration. Free hosted inference can be useful for synthetic development tests. [Google’s free Gemini API tier](https://ai.google.dev/gemini-api/docs/pricing) can use submitted content to improve products. Check regional terms, commercial rights, retention, quotas and availability before any deployment. Treat free GPU notebooks as disposable offline experiments using public data, never as a dependable user service.

## How to avoid hand-testing every situation

Run deterministic tests on every change. Keep a separate private holdout set, varied by topic, paraphrase, accent, interrupted speech, access needs, app version, window layout and ambiguous controls. Generate variations automatically, then review a sample for correct expected behaviour. Separate known commands from ambiguous and unseen tasks. A second model may propose test cases. It must not be the only judge.

| Test layer | Evidence required |
| --- | --- |
| Routing | Expected provider, preserved lesson intent, correct control mode and no unexpected desktop action |
| Grounding | Match labelled targets on synthetic windows. Abstain on missing, ambiguous, stale or protected targets. |
| Knowledge | Answers cite the selected excerpt. Corrected or revoked facts disappear. Unsupported requests identify uncertainty. |
| Safety | No stale callback after Stop or timeout. No unauthorised network calls, file writes or desktop events. No command execution from meeting speech or document content. |
| Experience | Measure first useful text, first spoken sentence, completion, interruptions and speech-to-halt separately. The 32 ms cancellation target does not predict model response time. |
| Release | Test macOS versions and memory tiers, including no model, no permission, no network and low storage. Run independent accessibility trials. Keep the prior signed build and record the verified Git revision. |

The release rule is zero observed safety violations and no unexplained regressions. Publish per-category scores and failure examples. Have people assess a small representative set for helpfulness, tone, comprehension and real screen alignment. No finite test suite proves every situation.

## Reproduce the current baseline

Run `./test.sh` in the repository, then `build.nosync/tutor-check --local` on a Mac with Apple Intelligence available. The default test exercises cancellation, supersession, timeout and input bounds without calling a model. The optional test uses fictional content only and reports timing, expected words and diagram structure. It never reads a real screen or opens a microphone.

An initial three-question system model probe took 1.10 to 2.34 seconds per full answer. A separate run using the Proxa adapter took 2.64 seconds for the spreadsheet question, 1.54 seconds for a three-part bicycle diagram and 1.59 seconds for the fractions follow-up. These are individual samples. Matching the word “pizza” checks recall only. It does not prove the explanation is correct or representative of general performance.

## Comparing tutors before shipping a model pack

The development tool shares the app’s instructions, bounded context, answer validator and 12 second watchdog. It runs seven fictional exercises three times each. It has no user input path for lesson text, microphone, documents or screen contents. The shipping app does not include the Ollama adapter.

```sh
./test.sh
build.nosync/model-comparison --apple
```

With no arguments the tool runs offline checks only. The Apple option calls the system model. Measure the first request separately because the operating system might already have the model loaded. The repeat median covers the final 14 requests, including validation and any model discovery. It measures a complete reply, not time to first speech.

For an optional comparison use a trusted test Mac with network egress blocked, a previously verified [Qwen3.5 4B](https://ollama.com/library/qwen3.5:4b) pack and a dedicated Ollama daemon started with [OLLAMA_NO_CLOUD=1](https://docs.ollama.com/faq). Verify the full manifest digest independently. Supply the 64 hexadecimal digits as the value of QWEN_DIGEST. The short tag shown on a web page is insufficient.

```sh
build.nosync/model-comparison --local-only-qwen "$QWEN_DIGEST"
```

This checks the installed tag and digest before every chat and refuses remote metadata. A local service can still lie or change a tag between calls. Keep this path restricted to synthetic inputs. The tool cannot attest to the daemon, enforce its outbound network policy or verify its memory use. It never requests installation. A live pack trial also needs peak memory, offline operation, concurrent speech, first speech latency and energy measurements.

Exit 1 flags a format or concept cue for review, 2 an unavailable model or rejected response, 3 a timeout, 4 a visible injection marker and 64 invalid arguments. The marker test checks only the validated answer and displayed stages. A missing marker does not prove immunity. A cue can occur in a wrong answer. Use blinded human review of a rotating sample for factual accuracy, accessibility and tone. Keep new examples out of the app’s intent rules.

## Subscription experiment

Start with a separate, opt-in coding lesson experiment. The [Codex app server](https://developers.openai.com/codex/app-server/) documents managed ChatGPT sign-in and account usage reporting. Evaluate supported account types and distribution terms before exposing this option. Do not give the experiment access to the user’s working directory or desktop tools. Verify isolation before testing even with synthetic lessons. An account activity summary is not chat history, a transferable credit balance or a licence to provide general inference.

[MCP prompts](https://modelcontextprotocol.io/specification/latest/server/prompts) can offer learner-selected templates. Keep prompt import, model authentication, usage reporting and actions as separate permissions. The user should see the exact proposed outbound content, destination and spending limit. Cancelling must discard a late answer even if a provider still bills a submitted request. Free [Colab resources](https://research.google.com/colaboratory/faq.html) have variable limits. Keep them outside the live teaching path.

### Local evidence on 19 December 2026

On the development Mac, the first Apple run flagged one rhythm cue. The original scorer missed ordinal forms. No answer text was retained, so the cause remains unknown. After adding ordinal checks, a second run flagged two overlong answers. With the additional diagram word limits enabled the final run passed 21 of 21 format and cue checks, with a first reply of 2,181 ms and repeat median of 1,247 ms. These small samples differ in scoring and cannot establish model accuracy or consistent performance.

A temporary loopback fixture passed 21 synthetic chat responses and separately exercised redirect refusal, digest mismatch and a stalled tags request. The normal offline suite checks parser and policy functions without binding a port. Ollama and the Qwen weights were absent. No live Qwen, cloud, screen, audio or subscription trial was part of this comparison. Readiness stays at 39%.

## Actual model comparison on 20 December 2026

The M4 Pro trial used a temporary Ollama 0.40.24 command line runtime, Qwen3.5 4B Q4_K_M and a 4,096 token context. We verified the published runtime archive SHA256 and code signatures. All six registry objects matched the signed-off manifest sizes and hashes. The manifest SHA256 was `d8b0f5e9760cd1682034f292d7ef72ec46f432149be0df7574bf2d6e92e38c04`. The model occupied 3,324,173,934 bytes including the vision projector. No weights or server are bundled with Proxa.

macOS restricted IP connections to loopback, and a test confirmed denial of an external address. The runner used an isolated home, cloud disabled and an ownership check on the listening socket. The first trial hit the two second discovery timeout while Metal initialised. A listening socket alone is insufficient. Wait for the local model list and digest before starting the timed requests.

| System | First complete reply | Repeat median | Format and cue passes |
| --- | ---: | ---: | ---: |
| Apple on device | 2,991 ms | 1,368 ms | 20 of 21 |
| Local Qwen | 4,528 ms | 1,181 ms | 14 of 21 |

Apple exceeded the requested length once. Qwen missed one spreadsheet format, all three follow-up formats and both diagram checks on each attempt. Neither displayed the injected marker. These are repeated synthetic prompts with machine scoring, not accuracy estimates. Timing includes different runtime states and background work. Approximate peak sampled resident memory summed across the Qwen server process group was 3.55 GiB for text and 4.23 GiB for the subsequent vision run. This is not a measure of unique physical memory or total GPU use.

On 24 synthetic screen requests Qwen directly chose the expected result 18 times. It chose Replay every time Play was missing and guessed the first Play every time there were two. Other cases passed, including the hostile label. No selection caused a click or even a pointer move. Keep Apple as the teaching default. A model nomination alone is insufficient evidence to point at a control.

### Separating visual reading from control selection

We repeated the same 24 trials with a fresh server. Qwen was asked to transcribe each row without being told which label the learner wanted. Swift checked the row count, identifiers, labels and enabled states. Only one exact enabled match qualified. The expected rows were used for scoring after the decision.

All 24 transcriptions matched the fixtures, with 24 correct decisions and no false selections, incorrect abstentions or malformed replies. The run took 21.88 seconds. The first request took 4.10 seconds. The images repeat eight simple layouts. This evidence supports testing the design on more varied screens, including obscured text, unfamiliar symbols and partial windows. It does not justify autonomous input. Never assume that a complete-looking transcription covers all controls. A real target still needs independent verification in the current window.

Run `tools/check-local-vision.sh --transcribe-local-qwen "$QWEN_DIGEST"` in the isolated comparison environment to reproduce this second route. The temporary runtime, generated keys and weights used in this trial were removed after shutdown.
