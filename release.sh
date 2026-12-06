#!/usr/bin/env bash
#
# release.sh — publish the local builds as GitHub Release assets under HijiDidi,
# then restore the previous gh account. Companion to push.sh (same account dance).
#
# Uses a SINGLE, fixed release tag and STABLE asset names, re-uploaded with
# --clobber every time, so the download URLs in your server DB never change —
# you just re-run this after each build and users always get the latest.
#
#   ./release.sh            publish the 4 builds found in this folder
#   ./release.sh -y         skip the confirmation prompt
#
# Overridable:
#   REL_TAG=builds          the release tag / download path segment
#   PUSH_ACCOUNT=HijiDidi   account to publish as
#   RESTORE_ACCOUNT=...     account to end on

set -euo pipefail

REL_TAG="${REL_TAG:-builds}"
PUSH_ACCOUNT="${PUSH_ACCOUNT:-HijiDidi}"
RESTORE_ACCOUNT="${RESTORE_ACCOUNT:-narendersaini32}"
REPO="HijiDidi/hiji"

ASSUME_YES=0
[ "${1:-}" = "-y" ] || [ "${1:-}" = "--yes" ] && ASSUME_YES=1

say()  { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m==>\033[0m %s\n' "$*"; }
die()  { printf '\033[1;31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

command -v gh >/dev/null 2>&1 || die "gh is not installed."
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

# ---- locate the 4 builds by pattern, map each to a STABLE asset name ----
# (source filenames carry a changing date/version; asset names stay constant)
pick() {  # pick <glob> ... -> first matching existing file
    local f
    for f in "$@"; do [ -f "$f" ] && { printf '%s' "$f"; return 0; }; done
    return 1
}
FF_APK="$(pick *FF*.apk)"                        || die "FF apk not found (*FF*.apk)"
PUBG_APK="$(pick *BGMI*.apk *Pubg*.apk *PUBG*.apk)" || die "PUBG/BGMI apk not found"
FF_SH="$(pick *FF*V*.sh *FF*.sh)"                || die "FF .sh not found"
# the non-FF kernel .sh
K_SH=""
for f in HijiDidiKernel_V*.sh HijiDidiKernel.sh; do
    [ -f "$f" ] && case "$f" in *FF*) ;; *) K_SH="$f"; break;; esac
done
[ -n "$K_SH" ] || die "kernel .sh not found (HijiDidiKernel_V*.sh)"

# stable_name  source-file
declare_assets() {
    echo "Hiji_FF.apk|$FF_APK"
    echo "Hiji_PUBG.apk|$PUBG_APK"
    echo "HijiDidiKernel_FF.sh|$FF_SH"
    echo "HijiDidiKernel.sh|$K_SH"
}

say "Will publish to $REPO  (tag: $REL_TAG)"
declare_assets | while IFS='|' read -r name src; do
    printf '    %-24s  <-  %s  (%s)\n' "$name" "$src" "$(du -h "$src" | cut -f1)"
done

if [ "$ASSUME_YES" -eq 0 ]; then
    printf 'Publish these as release assets? [y/N] '
    read -r reply < /dev/tty
    case "$reply" in [yY]|[yY][eE][sS]) ;; *) die "Aborted." ;; esac
fi

# ---- account switch with restore-on-exit (same pattern as push.sh) ----
active_account() { gh auth status --active 2>/dev/null | grep -m1 'Logged in to' | sed -E 's/.*account ([^ ]+).*/\1/'; }
ORIGINAL_ACCOUNT="$(active_account)"
restore_account() {
    local now; now="$(active_account)"
    if [ -n "$RESTORE_ACCOUNT" ] && [ "$now" != "$RESTORE_ACCOUNT" ]; then
        say "Switching back to $RESTORE_ACCOUNT"
        gh auth switch --user "$RESTORE_ACCOUNT" >/dev/null 2>&1 || warn "Could not switch back to $RESTORE_ACCOUNT"
    fi
}
trap restore_account EXIT INT TERM

if [ "$ORIGINAL_ACCOUNT" != "$PUSH_ACCOUNT" ]; then
    say "Switching to $PUSH_ACCOUNT"
    gh auth switch --user "$PUSH_ACCOUNT" >/dev/null || die "Could not switch to $PUSH_ACCOUNT. Run: gh auth login"
fi

# ---- ensure the release exists, then upload assets under clean names ----
if ! gh release view "$REL_TAG" -R "$REPO" >/dev/null 2>&1; then
    say "Creating release $REL_TAG"
    gh release create "$REL_TAG" -R "$REPO" -t "Hiji builds" -n "Latest builds (auto-updated)." --latest
fi

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"; restore_account' EXIT INT TERM
declare_assets | while IFS='|' read -r name src; do
    cp "$src" "$TMP/$name"
done
say "Uploading assets (--clobber)"
# shellcheck disable=SC2046
gh release upload "$REL_TAG" -R "$REPO" --clobber \
    "$TMP/Hiji_FF.apk" "$TMP/Hiji_PUBG.apk" "$TMP/HijiDidiKernel_FF.sh" "$TMP/HijiDidiKernel.sh"

say "Done. Stable download URLs (put these in your DB — they never change):"
for a in Hiji_FF.apk Hiji_PUBG.apk HijiDidiKernel_FF.sh HijiDidiKernel.sh; do
    echo "    https://github.com/$REPO/releases/download/$REL_TAG/$a"
done
