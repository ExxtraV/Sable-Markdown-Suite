#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
: "${RELEASE_VERSION:?}" "${SPARKLE_PRIVATE_KEY:?}" "${GITHUB_REPOSITORY:?}" "${RUNNER_TEMP:?}"
# SABLE_LIGHT=1 packages Sable Lightweight instead: its own names, notes, tags and feed file, stable channel only.
if [ "${SABLE_LIGHT:-0}" = 1 ]; then
    NAME="Sable Lightweight"; FILE=Sable-Lightweight; NOTES=docs/release-notes-lightweight.md
    TAG="lightweight-v$RELEASE_VERSION"; FEED=appcast-lightweight.xml; SCRATCH=.build-light
else
    NAME="Sable Markdown Writer"; FILE=Sable-Markdown-Writer; NOTES=docs/release-notes.md
    TAG="v$RELEASE_VERSION"; FEED=appcast.xml; SCRATCH=.build
fi
mkdir -p dist
if [ -e "dist/$FILE.zip" ] || [ -e dist/appcast.xml ] || [ -e "dist/$FEED" ]; then
    echo 'Use a fresh dist directory for each release.' >&2; exit 1
fi
CHANNEL="${RELEASE_CHANNEL:-stable}"
case "$CHANNEL" in stable|beta) ;; *) echo 'Unknown release channel.' >&2; exit 1 ;; esac
if [ "${SABLE_LIGHT:-0}" = 1 ] && [ "$CHANNEL" != stable ]; then echo 'Sable Lightweight has no beta channel.' >&2; exit 1; fi
APP="$PWD/build/$NAME.app"
case "${DISTRIBUTION_MODE:-community}" in
    notarized)
        KEYCHAIN="$RUNNER_TEMP/sable.keychain-db"
        ditto -c -k --keepParent "$APP" "$RUNNER_TEMP/Sable-notary.zip"
        xcrun notarytool submit "$RUNNER_TEMP/Sable-notary.zip" --keychain-profile sable-notary --keychain "$KEYCHAIN" --wait
        xcrun stapler staple "$APP"
        xcrun stapler validate "$APP"
        spctl --assess --type execute "$APP"
        ;;
    community)
        printf '\nCommunity build: not notarized by Apple. On first launch, macOS may require approval in System Settings → Privacy & Security → Open Anyway, or run `xattr -dr com.apple.quarantine "/Applications/%s.app"` in Terminal after moving the app to Applications. Update downloads are verified with Sable’s Sparkle signing key.\n' "$NAME" >> "$NOTES"
        ;;
    *) echo 'Unknown distribution mode.' >&2; exit 1 ;;
esac
codesign --verify --deep --strict "$APP"
ditto -c -k --keepParent "$APP" "dist/$FILE.zip"
NOTES="$NOTES" FILE="$FILE" python3 - <<'PYNOTES'
import html, os, pathlib
notes = pathlib.Path(os.environ['NOTES']).read_text()
pathlib.Path('dist/' + os.environ['FILE'] + '.html').write_text('<!doctype html><meta charset="utf-8"><pre>' + html.escape(notes) + '</pre>')
PYNOTES
# Betas are tagged with the beta channel; stable items carry no tag, so every user can see them.
set -- --ed-key-file - --maximum-deltas 0 --release-notes-url-prefix "https://github.com/$GITHUB_REPOSITORY/releases/download/$TAG/" --download-url-prefix "https://github.com/$GITHUB_REPOSITORY/releases/download/$TAG/"
if [ "$CHANNEL" = beta ]; then set -- "$@" --channel beta; fi
printf '%s' "$SPARKLE_PRIVATE_KEY" | "$SCRATCH/artifacts/sparkle/Sparkle/bin/generate_appcast" "$@" dist
# generate_appcast names the feed after the app's own SUFeedURL, so Sable Lightweight's comes out as $FEED already.
python3 scripts/check-appcast.py "dist/$FEED" "dist/$FILE.zip" "$CHANNEL"
# A stable release becomes "latest", so its appcast is the live feed: carry the previous stable items forward and
# drop superseded betas. A beta keeps its one-item appcast; publish-beta-feed.yml merges it into the live feed
# after you publish the prerelease, so nothing reaches opted-in users before you have reviewed the draft.
# Sable Lightweight works the same way, except publish-lightweight-feed.yml always does the merge, after you publish.
if [ "${SABLE_LIGHT:-0}" = 1 ]; then
    [ -s "dist/$FEED" ] || { echo "Expected dist/$FEED." >&2; exit 1; }
elif [ "$CHANNEL" = stable ] && [ -s "${LIVE_APPCAST:-/nonexistent}" ]; then
    python3 scripts/merge-appcast.py "$LIVE_APPCAST" dist/appcast.xml "$RUNNER_TEMP/merged-appcast.xml"
    cp "$RUNNER_TEMP/merged-appcast.xml" dist/appcast.xml
fi
# The disk image is for first-time installs from the website; updates keep using the zip. It is built only now,
# after the appcast, because the appcast generator would list a .dmg in dist/ as a second copy of this update.
DMG="dist/$FILE.dmg"
sh scripts/make-dmg.sh "$APP" "$DMG" "$NAME"
if [ "${DISTRIBUTION_MODE:-community}" = notarized ]; then
    KEYCHAIN="$RUNNER_TEMP/sable.keychain-db"
    codesign --force --sign "${SIGNING_IDENTITY:?}" --timestamp "$DMG"
    xcrun notarytool submit "$DMG" --keychain-profile sable-notary --keychain "$KEYCHAIN" --wait
    xcrun stapler staple "$DMG"
fi
hdiutil verify -quiet "$DMG"
# appcast.xml is left out: the live feed is rewritten when a beta is published, so its checksum would go stale.
(cd dist && shasum -a 256 "$FILE.zip" "$FILE.dmg" > SHA256SUMS)
