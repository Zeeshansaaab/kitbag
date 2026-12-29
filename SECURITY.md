# Security policy

Kitbag asks for powerful permissions: Accessibility, Screen Recording, and access to the clipboard. Security reports are taken seriously.

## Reporting a vulnerability

**Please don't open a public issue for a security problem.**

Report it privately through GitHub: open the repository's **Security** tab and click **Report a vulnerability**. Only the maintainer can see the report.

Please include:

- what the problem is and what an attacker could do with it
- steps to reproduce it
- the Kitbag version (the release you downloaded, or the commit if you built it yourself), your macOS version, and whether your Mac is Apple Silicon or Intel

You should get a first reply within 7 days. Once a fix is released, you'll be credited in the release notes unless you'd rather not be.

## Supported versions

Only the latest release gets security fixes. Please check that the problem still happens on the latest release before reporting it.

## What counts as a security issue

For example:

- clipboard history saving items that password managers mark as concealed or transient
- a way for another app or a web page to read Kitbag's clipboard history, screenshots or recordings
- Kitbag sending any data over the network (it should never make network requests)
- a way to make Kitbag run commands or AppleScript other than the power timer's sleep, shut down and restart
- a release zip whose contents don't match the source code for that tag

These are **not** vulnerabilities:

- clipboard history being stored as plain text in `~/Library/Application Support/Kitbag/clipboard.json`. This is documented, and the file is protected by your macOS user account like any other file in your home folder.
- macOS showing a Gatekeeper warning for a release that isn't notarized
- problems that need someone to already have full access to your unlocked user account

## Verifying a download

Every release is built by GitHub Actions from the tagged source, and ships with a `.sha256` checksum file. To check a download:

```sh
shasum -a 256 -c Kitbag-<version>-macOS-universal.zip.sha256
```
