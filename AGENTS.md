# Proxa app work

Use Australian English and avoid em and en dashes. Maintain a usable native Mac build. Keep speech and user data local. Do not remove the Stop controls, silently authorise a permission, expose a transcript in logs or auto-execute recovered text.

## Team and sequence

1. Astra (Fable) owns planning, architecture and research synthesis. Sol (Opus) reviews plans and owns security and difficult system code.
2. After the plan review, Terra (Sonnet) owns implementation, tests, integration and documentation. Luna (Haiku) owns reference lists, linting and focused data checks. Assign work by name. If a model is unavailable, disclose the substitute. Never attribute review to a model that did not run.
3. Run independent tasks concurrently. Use Dimillian's bug hunt and review swarms for separate read-only investigations. Resolve concrete findings and document limits.
4. Run ./test.sh, ./build.sh with a fresh non-synced app path, codesign verification and the native --smoke mode before each milestone commit. Keep local Git history with clear commits. Do not publish or push without direction. Preserve unsaved drafts during upgrades.

## Skill priority for app work

Read relevant SKILL.md files before use. In Codex look under ~/.codex/skills. Claude Code also has the axiom and apple-skills plugins. Recheck availability when starting a new session.

- Prefer Axiom axiom-macos for AppKit, nonactivating panels, hotkeys and SDK compatibility. Use rshankras macos-development for HIG, product and release checks. Prefer the SDK and observed behaviour when recommendations conflict.
- Prefer Paul Hudson swiftui-pro, swift-concurrency-pro and swift-testing-pro for modern SwiftUI, isolation and Swift Testing. Use swiftdata-pro only for explicitly authorised persistence. Current drafts are intentionally volatile.
- Use swift-accessibility-skill for accessible controls, then Axiom for Mac-specific APIs. Check keyboard, switch, VoiceOver, contrast and reduced motion. Document tests actually run.
- Use Dimillian review-swarm, bug-hunt-swarm, macos-menubar-tuist-app and macos-spm-app-packaging for inspection, packaging and lifecycle patterns. Preserve the working direct Swift build unless migration is explicitly planned.

The four sources are CharlesWiltgen/Axiom, rshankras/claude-code-apple-skills, Dimillian/Skills and twostraws/Swift-Agent-Skills. Record revisions in docs/Build.md.
