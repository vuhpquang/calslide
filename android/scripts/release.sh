#!/usr/bin/env bash
# Release CalSlide for Android: test, build the signed APK, verify its signer and permissions, tag, GitHub release.
#
#   android/scripts/release.sh X.Y.Z notes.md          # push main + tag, GitHub release (not Latest)
#   PUBLISH=0 android/scripts/release.sh X.Y.Z notes.md  # commit + tag locally only (office)
#
# Afterwards publish to the catalog from the hub: scripts/depot-publish.sh calslide-android
set -euo pipefail

ANDROID_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REPO_ROOT="$(cd "$ANDROID_DIR/.." && pwd)"
REPO="vuhpquang/calslide"
BRANCH="main"
PUBLISH="${PUBLISH:-1}"
export JAVA_HOME="${JAVA_HOME:-/Users/quangvu/Library/Java/JavaVirtualMachines/corretto-17.0.13/Contents/Home}"
SDK="${ANDROID_HOME:-$HOME/Library/Android/sdk}"

die() { echo "release: $*" >&2; exit 1; }
step() { echo "==> $*"; }

VERSION="${1:-}"
NOTES_FILE="${2:-}"
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "usage: scripts/release.sh X.Y.Z notes.md"
[[ -f "$NOTES_FILE" ]] || die "notes file not found: ${NOTES_FILE:-<missing>}"
NOTES_FILE="$(cd "$(dirname "$NOTES_FILE")" && pwd)/$(basename "$NOTES_FILE")"
TAG="android-v${VERSION}"
APK_OUT="$ANDROID_DIR/build/CalSlide-${VERSION}-android.apk"
EXPECTED="$(tr -d '[:space:]' < "$ANDROID_DIR/scripts/release-signer.sha256")"
[[ "$EXPECTED" =~ ^[0-9a-f]{64}$ ]] || die "scripts/release-signer.sha256 is not a SHA-256 hex digest"
APKSIGNER="$(ls -d "$SDK"/build-tools/*/apksigner 2>/dev/null | sort -V | tail -1)"
[[ -x "$APKSIGNER" ]] || die "apksigner not found under $SDK/build-tools"

step "Preflight"
cd "$REPO_ROOT"
# Branch: `main`, or any branch whose HEAD is exactly origin/main (a worktree branch while main is checked out elsewhere).
CURRENT_BRANCH="$(git branch --show-current)"
[[ -z "$(git status --porcelain)" ]] || die "working tree not clean"
git rev-parse -q --verify "refs/tags/$TAG" >/dev/null && die "tag $TAG already exists"
if [[ "$PUBLISH" != "0" ]]; then
  gh auth status >/dev/null 2>&1 || die "gh is not logged in"
  git fetch -q origin "$BRANCH" --tags
  [[ "$(git rev-parse HEAD)" == "$(git rev-parse "origin/$BRANCH")" ]] \
    || die "HEAD is not origin/$BRANCH (on '$CURRENT_BRANCH'; pull, push or rebase first)"
else
  [[ "$CURRENT_BRANCH" == "$BRANCH" || "$(git rev-parse HEAD)" == "$(git rev-parse "origin/$BRANCH" 2>/dev/null)" ]] \
    || die "release from '$BRANCH' or a branch at origin/$BRANCH"
fi

CURRENT="$(tr -d '[:space:]' < "$ANDROID_DIR/VERSION")"
newest="$(printf '%s\n%s\n' "$CURRENT" "$VERSION" | sort -t. -k1,1n -k2,2n -k3,3n | tail -1)"
[[ "$newest" == "$VERSION" ]] || die "$VERSION is older than $CURRENT"
# The very first release is allowed to equal VERSION (no tag exists yet); later ones must be newer.
if [[ "$VERSION" == "$CURRENT" ]] && git tag -l 'android-v*' | grep -q .; then
  die "$VERSION must be newer than $CURRENT"
fi

undo() { git -C "$REPO_ROOT" checkout -q -- android/VERSION 2>/dev/null || true; }
trap undo EXIT

step "Bumping VERSION to $VERSION"
echo "$VERSION" > "$ANDROID_DIR/VERSION"

step "Tests and release build"
cd "$ANDROID_DIR"
./gradlew -q :app:testDebugUnitTest :app:assembleRelease
BUILT="$ANDROID_DIR/app/build/outputs/apk/release/app-release.apk"
[[ -f "$BUILT" ]] || die "release APK not found at $BUILT"

step "Verifying the signer"
ACTUAL="$("$APKSIGNER" verify --print-certs "$BUILT" | sed -n 's/^.*certificate SHA-256 digest: //p' | head -n 1 | tr -d '[:space:]')"
[[ "$ACTUAL" == "$EXPECTED" ]] || die "APK signer $ACTUAL differs from the CalSlide release cert $EXPECTED (is ~/.config/calslide-android-signing present?)"

step "Checking that it can only read calendars"
AAPT="$(dirname "$APKSIGNER")/aapt2"
[[ -x "$AAPT" ]] || die "aapt2 not found next to $APKSIGNER"
PERMISSIONS="$("$AAPT" dump permissions "$BUILT")"
grep -q "android.permission.READ_CALENDAR" <<<"$PERMISSIONS" || die "the APK doesn't ask for READ_CALENDAR"
! grep -q "WRITE_CALENDAR" <<<"$PERMISSIONS" || die "the APK asks for WRITE_CALENDAR; CalSlide is read-only"
mkdir -p "$ANDROID_DIR/build"
cp "$BUILT" "$APK_OUT"
echo "    signer OK, $APK_OUT"

step "Committing and tagging $TAG"
cd "$REPO_ROOT"
git add android/VERSION
if ! git diff --cached --quiet; then
  git commit -q -m "release: $TAG

Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>"
else
  echo "    VERSION already $VERSION, no release commit needed"
fi
trap - EXIT
git tag -a "$TAG" -m "CalSlide (Android) $VERSION"

if [[ "$PUBLISH" != "0" ]]; then
  step "Pushing and creating GitHub release $TAG"
  git push -q origin "HEAD:$BRANCH" "$TAG"
  gh release create "$TAG" "$APK_OUT" -R "$REPO" --title "CalSlide (Android) $VERSION" \
    --notes-file "$NOTES_FILE" --latest=false
  # The Mac app's updater reads Latest, so it has to stay a macOS release.
  LATEST="$(gh release view -R "$REPO" --json tagName -q .tagName)"
  [[ "$LATEST" =~ ^v[0-9] ]] || die "GitHub's Latest is now $LATEST; mark the newest macOS release Latest again"
  echo "    Latest is still $LATEST"
  echo "    https://github.com/$REPO/releases/tag/$TAG"
fi

if [[ "$PUBLISH" != "0" ]]; then
  step "Removing the local build"
  # The published APK lives on GitHub. Never after PUBLISH=0: that APK is uploaded later.
  rm -rf "$ANDROID_DIR/build" "$ANDROID_DIR/app/build" || true
fi

step "Released CalSlide (Android) $VERSION"
echo "    Catalog: from the hub run  scripts/depot-publish.sh calslide-android"
