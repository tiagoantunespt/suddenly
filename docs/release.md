# Releasing the Mac app

```bash
scripts/release.sh 1.2 "What is new"
```

That tests the app, sets the version, builds it for Apple silicon and Intel Macs, signs it, has Apple check it, and puts it on GitHub as the newest release. The site links to the newest release. Copies people already have look for it once a day and offer to install it, with [Sparkle](https://sparkle-project.org); "Check for Updates…" in the app's menu looks at once. Version 1.0 can't do that yet.

It needs three things in the keychain, once per Mac:

- A "Developer ID Application" certificate from an Apple Developer account.
- A key for Apple's check, from App Store Connect, saved with `xcrun notarytool store-credentials suddenly`.
- The key that signs updates, account `suddenly`. `.build/artifacts/sparkle/Sparkle/bin/generate_keys --account suddenly` makes it, and with `-x file` or `-f file` takes it to another Mac. Its public half is `SUPublicEDKey` in `scripts/Info.plist`. Keep a copy somewhere safe: without it, updates get much harder.

`scripts/download.sh` only makes the zip. Without `SIGN_IDENTITY` and `NOTARY_PROFILE` the app is signed for the Mac that built it, and others refuse to open it. For a server of your own, add `SERVER=https://…`.

Only maintainers can do this: the script pushes to `main` and makes the tag `v…`, and both are protected.
