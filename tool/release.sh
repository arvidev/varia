#!/usr/bin/env bash
# Releases a Varia version: checks, version commit, tag, push and pub.dev.
#
#   tool/release.sh 0.0.2
#
# Before running: set the version in every packages/*/pubspec.yaml and add an
# entry for it to every packages/*/CHANGELOG.md. The history holds only
# version commits, so everything pending becomes the "v<version>" commit,
# authored by arvidev. Nothing is pushed if a check or a dry run fails.
set -euo pipefail

VERSION="${1:?usage: tool/release.sh <version>   (e.g. tool/release.sh 0.0.2)}"
PACKAGES=(varia varia_generator varia_flutter varia_cli varia_lints)
cd "$(dirname "$0")/.."

fail() { echo "✗ $*" >&2; exit 1; }
step() { printf '\n==> %s\n' "$*"; }

step "Checks"
[ "$(git branch --show-current)" = "main" ] || fail "not on main"
[ "$(git config user.name)" = "arvidev" ] || fail "git user.name is not arvidev"
[ "$(git config user.email)" = "78921545+arvidev@users.noreply.github.com" ] ||
  fail "git user.email is not arvidev's"
if git rev-parse -q --verify "refs/tags/v$VERSION" >/dev/null; then
  fail "tag v$VERSION already exists"
fi
for pkg in "${PACKAGES[@]}"; do
  grep -qx "version: $VERSION" "packages/$pkg/pubspec.yaml" ||
    fail "packages/$pkg/pubspec.yaml is not $VERSION"
  grep -q "^## $VERSION" "packages/$pkg/CHANGELOG.md" ||
    fail "packages/$pkg/CHANGELOG.md has no $VERSION entry"
done
git fetch -q origin main
[ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] ||
  fail "local main differs from origin/main"

step "Package READMEs, analysis and tests"
dart run tool/sync_readmes.dart
dart run tool/build_site.dart
flutter pub get >/dev/null
(cd packages/varia_lints && dart pub get >/dev/null)
dart analyze --fatal-infos packages/varia packages/varia_generator packages/varia_cli tool
(cd packages/varia_flutter && flutter analyze --fatal-infos)
(cd packages/varia && dart test)
(cd packages/varia_cli && dart test)
(cd packages/varia_flutter && flutter test)
(cd packages/varia_lints && dart test)
(cd example && dart run build_runner build && flutter test)

step "Commit v$VERSION"
git add -A
git commit -q -m "v$VERSION"
git tag "v$VERSION"

step "Publish dry run"
for pkg in "${PACKAGES[@]}"; do
  if ! (cd "packages/$pkg" && dart pub publish --dry-run); then
    git tag -d "v$VERSION" >/dev/null
    git reset -q --soft HEAD~1
    fail "$pkg dry run failed; commit and tag undone, nothing was pushed"
  fi
done

step "Push to GitHub"
git push origin main
git push origin "v$VERSION"

step "Publish to pub.dev"
for pkg in "${PACKAGES[@]}"; do
  echo "--> $pkg"
  (cd "packages/$pkg" && dart pub publish --force)
  # The next packages depend on varia: give pub.dev time to index it.
  if [ "$pkg" = "varia" ]; then sleep 60; fi
done

printf '\n✓ v%s released: https://pub.dev/packages/varia\n' "$VERSION"
