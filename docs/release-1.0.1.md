# GeoPeek 1.0.1 release

GitHub, Homebrew, and the website were released on 2026-12-28, while 1.0.1 (6) was waiting for App Review. Step 1 follows when Apple approves it. The other steps do not depend on it.

- Commit: `343df59b9f4e8014c431724113a388834c50f30e`. The disk image and the App Store package were both built from it.
- Disk image: `GeoPeek-1.0.1.dmg`, 4233933 bytes, SHA-256 `2cd895147a27e43d5eeb37b4d7e9dcee8f0f5e8e49c1b20f8c76f7422904167f`, notarized and stapled.
- Do not run `scripts/release.sh` or `scripts/release-mas.sh` again. A new build has a different checksum.

## 1. App Store

In App Store Connect, release version 1.0.1, build 6. Its status is Pending Developer Release.

## 2. Changelog and this pull request

Set the release date in `CHANGELOG.md`, then merge the pull request that adds this file. The tag stays on the commit above.

## 3. Tag and GitHub release

From the repository root, with the disk image there:

```bash
shasum -a 256 GeoPeek-1.0.1.dmg
xcrun stapler validate GeoPeek-1.0.1.dmg
spctl -a -vv -t open --context context:primary-signature GeoPeek-1.0.1.dmg
```

The checksum matches the one above, `stapler` says the validate action worked, and `spctl` says accepted. Then:

```bash
git tag -a v1.0.1 343df59b9f4e8014c431724113a388834c50f30e -F docs/release-1.0.1-tag.txt
git push origin v1.0.1
gh release create v1.0.1 GeoPeek-1.0.1.dmg \
  --repo serifsadi/geopeek \
  --verify-tag \
  --title "GeoPeek 1.0.1" \
  --notes-file docs/release-1.0.1-notes.md
```

## 4. Homebrew

Merge the held 1.0.1 pull request in https://github.com/serifsadi/homebrew-geopeek. It needs the release from step 3.

## 5. Website

In https://github.com/serifsadi/geopeek-web/pull/7, set `released` in `src/site.ts` to the release date, then merge. The download button needs the release from step 3.

## 6. Check

```bash
curl -fL -o /tmp/GeoPeek-1.0.1.dmg "https://github.com/serifsadi/geopeek/releases/download/v1.0.1/GeoPeek-1.0.1.dmg"
shasum -a 256 /tmp/GeoPeek-1.0.1.dmg
brew update && brew info --cask serifsadi/geopeek/geopeek
```

The checksum matches, and Homebrew lists 1.0.1. On geopeek.app, check the download button, the new icon, and the column view video, in English and Turkish. On the App Store, check the version, the icon, and both videos.
