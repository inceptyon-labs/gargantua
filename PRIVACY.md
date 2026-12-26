# Privacy

Last updated: 2026-12-26

Gargantua has no telemetry, no analytics and no crash reporting. Scans run on your Mac, and scan results stay there unless you use one of the optional features below. This page lists every case where the app sends something over the network.

## Requests the app makes by itself

| What | When | What is sent | To |
| --- | --- | --- | --- |
| Update check for Gargantua | Once a day in the official build. Turn it off in Settings → About → Automatic checks. | A plain download request for the update feed. | GitHub |
| License check | After you activate a license, at launch and every six hours. Builds from source don't do this. | Your license key and this Mac's activation ID. | [Polar](https://polar.sh), which sells the licenses |

Like any web request, these show your IP address to the server.

## Requests that follow something you do

**Activating or deactivating a license** sends Polar your license key. Activation also sends your Mac's name, the app version and the macOS version, so you can tell your Macs apart in Polar's customer portal. Polar returns the name and email from your purchase. The app keeps them with the key in your macOS Keychain and shows them in Settings.

**App Updates** checks other apps for new versions when you start a check or schedule one. It:

- requests each app's own update feed from its developer;
- downloads the public list of Homebrew casks from formulae.brew.sh;
- asks GitHub for the latest release of apps that publish there;
- sends Apple the bundle IDs of your App Store apps and your App Store region, to look up their current versions.

**Send Feedback** sends what you type, your email address if you enter one, the app and macOS versions, and whether the build is licensed. It goes through a Cloudflare Worker into a private GitHub repository, and a copy is emailed to the developer. The Worker uses your IP address to limit how many reports can be sent per minute.

**Downloading the local AI model** fetches it from Hugging Face. After that the model runs on your Mac.

## Optional AI features

Explanations come from the rules themselves by default and use no network.

**Cloud AI** is off until you turn it on. It sends file paths, sizes, dates and safety ratings to the provider you choose, using your own API key. Your home folder is shortened to `~`. Short excerpts of file contents are sent only if you turn that on separately. Before sending, the app masks email addresses and text that looks like a key, token or password. Masking works by pattern, so it can miss things.

**Claude Code and Codex.** Features that run these tools on your Mac give them details of the files involved. They send those to their own provider under your account with it.

**MCP.** An AI agent you connect to Gargantua's MCP server receives the scan results it asks for, including file paths. What happens to them next depends on that agent.

## What stays on your Mac

Scan history, settings and the audit log of cleanup actions are stored in your user Library. Audit entries are deleted after 90 days unless you choose another period in Settings → About. API keys and your license are in the macOS Keychain.

## Questions

Email <support@inceptyon.io>, including about feedback you've sent.

Every request listed here is in this repository's source, so you can check it.
