# Reporting a security problem in Proxa

Proxa can read and act in other apps when you allow it, so security reports matter.

## How to report privately

Contact: [contact to be added by the owner]

Do not open a public issue, pull request or post about a problem that is not fixed yet.

## In scope

- The Proxa app: the Swift code in `apps/macos` and `core`.
- Anything that gets past a review card, Stop, a protected app rule, a private window rule or secure text entry.
- Text from a web page, document, meeting, app note or model that makes Proxa do something the person did not ask for.
- A voice, recording or Proxa's own speech approving an action.
- Stored data, Keychain use, redaction before anything is sent, and logging.
- The update check, download, verification and install path.
- The build, release and packaging scripts.

`docs/Security.md` lists the threats already known and what has not been tested. A report about a listed item is still welcome, especially with a working example.

## Out of scope

- Problems in macOS, browsers, Ollama, Anthropic, GitHub or other apps that Proxa did not make worse.
- Attacks that need someone who already controls your macOS account, unless Proxa gives them more than they had.
- Testing against other people's Macs, accounts or data, or anything that overloads a service.
- Tricking people into handing over access.

## What to include

- What happened and what you expected.
- Steps to repeat it, using test files and test accounts only.
- The Proxa version and build, macOS version, and how the copy was built or downloaded.
- Which experimental switches were on.
- Why it matters, and any suggested fix.

Do not include real passwords, keys or other people's information.

## What happens next

These are aims, not promises. The owner will try to confirm the report arrived, try to repeat it, tell you whether it is accepted, and decide whether to fix it or write the limit down. Please agree a date with the owner before you publish.

The owner has not set response times yet.

## No bounty

There is no paid bug bounty and no reward is promised.
