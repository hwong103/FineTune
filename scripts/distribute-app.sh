#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Distribute a FineTune fork build.

Usage:
  scripts/distribute-app.sh install <artifact.zip>
  scripts/distribute-app.sh send <artifact.zip> <tailscale-device>
  scripts/distribute-app.sh install-latest [github-run-id]

install-latest downloads the artifact from the latest successful main build
using gh. install installs to /Applications/FineTune.app. send uses Tailscale
Taildrop; run install on the recipient Mac after accepting the transfer.
USAGE
}

die() { echo "error: $*" >&2; exit 1; }

verify_zip() {
  local zip="$1" listing app_path tmp
  [[ -f "$zip" ]] || die "artifact not found: $zip"
  listing="$(unzip -Z1 "$zip")"
  app_path="$(printf '%s\n' "$listing" | awk -F/ 'NF == 3 && $1 ~ /\.app$/ && $2 == "Contents" && $3 == "Info.plist" { print $1; exit }')"
  [[ -n "$app_path" ]] || die "zip does not contain an .app bundle"
  tmp="$(mktemp -d)"
  trap 'rm -rf "$tmp"' RETURN
  ditto -x -k "$zip" "$tmp"
  APP_TO_CHECK="$tmp/$app_path"
  [[ -d "$APP_TO_CHECK" ]] || die "could not extract app bundle"
  codesign --verify --deep --strict "$APP_TO_CHECK" || die "code signature validation failed"
  /usr/libexec/PlistBuddy -c 'Print :FineTuneBuildFlavor' "$APP_TO_CHECK/Contents/Info.plist" 2>/dev/null | grep -qx dev || die "artifact is not a dev fork build"
  VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP_TO_CHECK/Contents/Info.plist")"
  BUILD="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$APP_TO_CHECK/Contents/Info.plist")"
  echo "Validated FineTune $VERSION-dev build $BUILD (signature valid; ad-hoc builds may be rejected by Gatekeeper)."
}

install_zip() {
  local zip="$1" tmp app_path
  verify_zip "$zip"
  tmp="$(mktemp -d)"
  trap 'rm -rf "$tmp"' RETURN
  ditto -x -k "$zip" "$tmp"
  app_path="$(find "$tmp" -maxdepth 4 -type d -name FineTune.app -print -quit)"
  [[ -n "$app_path" ]] || die "FineTune.app not found in extracted artifact"
  if [[ -e /Applications/FineTune.app ]]; then
    local backup="/Applications/FineTune.app.backup.$(date +%Y%m%d%H%M%S)"
    ditto /Applications/FineTune.app "$backup"
    echo "Previous app backed up to $backup"
  fi
  local staged="/Applications/FineTune.app.new.$$"
  ditto "$app_path" "$staged"
  codesign --verify --deep --strict "$staged"
  rm -rf /Applications/FineTune.app
  mv "$staged" /Applications/FineTune.app
  codesign --verify --deep --strict /Applications/FineTune.app
  echo "Installed /Applications/FineTune.app"
}

[[ $# -ge 1 ]] || { usage; exit 2; }
action="$1"; shift
case "$action" in
  install)
    [[ $# -eq 1 ]] || { usage; exit 2; }
    install_zip "$1"
    ;;
  send)
    [[ $# -eq 2 ]] || { usage; exit 2; }
    verify_zip "$1"
    command -v tailscale >/dev/null || die "Tailscale CLI is required"
    tailscale file cp --verbose "$1" "$2:"
    ;;
  install-latest)
    [[ $# -le 1 ]] || { usage; exit 2; }
    command -v gh >/dev/null || die "gh CLI is required"
    run_id="${1:-}"
    if [[ -z "$run_id" ]]; then
      run_id="$(gh run list --repo hwong103/FineTune --workflow build-app.yml --branch main --status success --limit 1 --json databaseId --jq '.[0].databaseId')"
    fi
    [[ -n "$run_id" && "$run_id" != null ]] || die "no successful main build found"
    download_dir="$(mktemp -d)"
    gh run download "$run_id" --repo hwong103/FineTune --dir "$download_dir"
    zip="$(find "$download_dir" -type f -name '*.zip' -print -quit)"
    [[ -n "$zip" ]] || die "download contained no zip artifact"
    install_zip "$zip"
    rm -rf "$download_dir"
    ;;
  *) usage; exit 2 ;;
esac
