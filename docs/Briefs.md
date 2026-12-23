# Briefs for outside help

24 December 2026, Proxa 0.119.2 (build 127). None of this work has been commissioned or done. Contact: [contact to be added by the owner]

## 1. Penetration test scope

**The product.** A native macOS menu-bar agent in Swift. With permission it reads and acts in other apps through Accessibility. It takes voice, keyboard and switch input. It can use a local model, and optionally a cloud model with the person's own key. It updates itself from GitHub Releases in signed builds.

**What you get.** The source at a named commit, a build of it, `docs/Security.md` (threat model) and a test Mac with a local model. Use test accounts and test data only.

**The goal.** Find any way to make Proxa act, send, store or reveal something the person did not ask for.

**In scope.** These are the items `docs/Security.md` says have not been tested.

1. Prompt injection against the real executor, a live Accessibility tree, the review panel and a live model: hostile pages, documents, captions, app notes and manuals.
2. The wider actions, drag and drop, pointer and web press paths, which have never run against real windows.
3. Voice replay, speaker echo, Proxa hearing itself, the spoken confirmation for Open and Search, and Always listen.
4. Review card spoofing and timing: a changed window, a late answer, dwell and assistive presses.
5. Private window detection in each browser, and dictation or insert into the wrong field or a secure field.
6. Fuzzing the transcript path, the app pack decoder and the memory file parser.
7. Data at rest: the Keychain on a Developer ID signed build, crash reports, logs, swap, Spotlight and Time Machine. Whether `tools/check-logs.sh` misses anything.
8. Network traffic: confirm there is no traffic beyond what `docs/Privacy.md` lists. Cloud planner redaction with a test key.
9. The updater: a tampered manifest, download, rollback copy and a downgrade.
10. Ollama models that run remotely, against a real Ollama build.
11. Launch arguments and preferences written by another process of the same user.
12. A Developer ID, notarised, hardened runtime build: entitlements and library loading.

**Out of scope.** Attacks on Apple, Google, Canva, Anthropic or GitHub services. Other people's data. Denial of service against any service.

**Rules.** No real messages, posts or purchases. Report an unintended consequential action at once. Follow `SECURITY.md`.

**Deliverable.** A written report with steps, severity and a suggested fix for each finding, then a retest of every high and medium finding. State what was not tested.

## 2. Questions for a lawyer

Recording and consent:

1. Which Australian state and territory laws apply to captioning a meeting or call on the user's own Mac, when no audio is saved but a transcript may be?
2. Is a tick box saying the user has consent enough, or must Proxa tell the other people?
3. What changes when the other people are in another state or country?
4. Does captioning Mac audio (a video, a call) raise surveillance, confidentiality or copyright issues?

Terms and liability:

5. Review `docs/Terms.md`, especially the draft section 8. Are the limits enforceable, including against consumers and under the unfair contract terms rules?
6. What consumer guarantees apply to free software, and to paid software later?
7. Who is responsible when Proxa presses the wrong control after the user approved a card, or when no card was shown?
8. How should the terms sit with the MIT licence in `LICENSE` and the notices in `ThirdPartyNotices.txt`?
9. Should there be an age limit, or terms for a support worker or family member who sets it up?

Privacy:

10. Does the Privacy Act apply to the owner? If not now, when would it?
11. Do the Australian Privacy Principles cover sending control names and a goal to a cloud model overseas with the user's own key?
12. Speech and assistive use can reveal health or disability. Is any of it sensitive information here?
13. Is `docs/Privacy.md` accurate enough to publish, and what must it add?
14. What must happen after a data breach or a security report?

Claims and names:

15. What may we say about accessibility, disability and NDIS without misleading anyone?
16. Do we need permission to name Canva, Chrome, Apple and editor apps in the app and its pages?
17. Are the tester consent form (`docs/Testers.md`) and the bounty wording in `SECURITY.md` adequate?

## 3. Name and trademark search checklist

Nothing has been searched. Record the date, the search used and the result for each.

- [ ] Australian Trade Mark Search (IP Australia): "Proxa", and names that sound or look like it (Proxy, Proxia, Prox, Proxa AI).
- [ ] Classes for software and software services (usually 9 and 42). Confirm the classes with a trade marks attorney, including any accessibility class.
- [ ] The same in each market where it will be offered (New Zealand, United States, United Kingdom, European Union), and the WIPO Global Brand Database.
- [ ] ASIC business and company names.
- [ ] Apple App Store and Mac software listings, GitHub, and package names.
- [ ] Domain names and social handles.
- [ ] A web search for products in voice control, automation or assistive technology with a similar name.
- [ ] The Hurricane P logo and wordmark: similar marks, and who owns the artwork.
- [ ] The bundle identifier, which should be settled before release (`docs/Readiness.md`, section D).
- [ ] Written advice on whether to use, register or change the name, before any public launch.
