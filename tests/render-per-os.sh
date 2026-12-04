#!/usr/bin/env bash
# Check that the source renders on the OS it runs on, and that each OS gets the
# files meant for it. Run from anywhere: it reads the source tree it lives in,
# writes nothing outside a temporary directory, and never applies anything.
#
# On Linux it expects the Linux-only files to be managed. On a Mac it expects
# them to be ignored, the scripts for systemd, the ssh agent, fontconfig and StumpWM to render empty, and
# the sync profile for ghost to be left out.
#
# Usage: tests/render-per-os.sh [CHEZMOI]
set -euo pipefail

src="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cz="${1:-${CHEZMOI_BIN:-$(command -v chezmoi || true)}}"
[ -n "$cz" ] || { echo "render-per-os: chezmoi is not installed" >&2; exit 2; }
tmp="$(mktemp -d "${TMPDIR:-/tmp}/render-per-os.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT

failures=0
pass() { echo "PASS: $1"; }
fail() { echo "FAIL: $1"; [ -z "${2:-}" ] || echo "      $2"; failures=$((failures + 1)); }

czx() {
    "$cz" --source "$src" --config "$tmp/chezmoi.toml" \
          --persistent-state "$tmp/state.boltdb" --cache "$tmp/cache" "$@"
}

os="$(czx execute-template '{{ .chezmoi.os }}' </dev/null)"
if managed="$(czx managed --path-style=relative </dev/null 2>&1)"; then
    pass "the ignore file renders on $os"
else
    fail "the ignore file renders on $os" "$managed"
    managed=""
fi

if czx execute-template < "$src/dot_zshrc.tmpl" >/dev/null 2>"$tmp/err"; then
    pass "the zsh configuration renders on $os"
else
    fail "the zsh configuration renders on $os" "$(cat "$tmp/err")"
fi

# is_managed PATH: PATH or anything below it is in the managed list.
is_managed() { grep -qxE -- "$1(/.*)?" <<< "$managed"; }

linux_only=(.config/systemd .config/xkb .config/foot .config/rhizome .config/swaylock
            .config/fontconfig)
for p in "${linux_only[@]}"; do
    case "$os" in
        darwin)
            if is_managed "$p"; then fail "$p is ignored on $os"; else pass "$p is ignored on $os"; fi ;;
        linux)
            if is_managed "$p"; then pass "$p is managed on $os"; else fail "$p is managed on $os"; fi ;;
    esac
done
# The StumpWM tree is dot_stumpwm.d, so its target is .stumpwm.d.
case "$os" in
    darwin) if is_managed .stumpwm.d; then fail ".stumpwm.d is ignored on $os"; else pass ".stumpwm.d is ignored on $os"; fi ;;
    linux)  if is_managed .stumpwm.d; then pass ".stumpwm.d is managed on $os"; else fail ".stumpwm.d is managed on $os"; fi ;;
esac

# The pacmanfile lists are ghost's package set: managed only on an Arch-family
# host named ghost. Each case is host name, os-release id, and the expected state.
for spec in ghost:cachyos:managed ghost:debian:ignored not-ghost:cachyos:ignored; do
    IFS=: read -r host osid want <<< "$spec"
    data="{\"chezmoi\":{\"hostname\":\"$host\",\"osRelease\":{\"id\":\"$osid\"}}}"
    if ! listed="$(czx --override-data "$data" managed --path-style=relative </dev/null 2>&1)"; then
        fail "the source renders for host $host on $osid" "$listed"
        continue
    fi
    if grep -qxE -- '\.config/pacmanfile(/.*)?' <<< "$listed"; then got=managed; else got=ignored; fi
    if [ "$got" = "$want" ]; then
        pass ".config/pacmanfile is $want for host $host on $osid"
    else
        fail ".config/pacmanfile is $want for host $host on $osid" "got: $got"
    fi
done

if [ "$os" = linux ]; then
    if is_managed Library; then fail "Library is ignored on linux"; else pass "Library is ignored on linux"; fi
    prf="$(czx execute-template < "$src/dot_unison/ghost.prf.tmpl")"
    if grep -q 'ignorecase' <<< "$prf"; then fail "the sync profile leaves case handling alone on linux"; else pass "the sync profile leaves case handling alone on linux"; fi
fi

if [ "$os" = darwin ]; then
    if is_managed .unison/ghost.prf; then pass ".unison/ghost.prf is managed on darwin"; else fail ".unison/ghost.prf is managed on darwin"; fi
    for p in .config/borg/include .config/borg/exclude .local/bin/dsmr-backup \
             Library/LaunchAgents/com.deepsky.dsmr-backup.plist \
             "Library/Application Support/iTerm2/DynamicProfiles/kitty.json"; do
        if is_managed "$p"; then pass "$p is managed on darwin"; else fail "$p is managed on darwin"; fi
    done
    prf="$(czx execute-template < "$src/dot_unison/ghost.prf.tmpl")"
    home="$(czx execute-template '{{ .chezmoi.homeDir }}' </dev/null)"
    if grep -qx "root = $home" <<< "$prf" && grep -qx 'root = ssh://fade@ghost//home/fade' <<< "$prf" \
       && grep -qx 'ignorecase = true' <<< "$prf" && ! grep -q mozilla <<< "$prf"; then
        pass "the sync profile has this Mac's root, ghost's root, and case-insensitive matching"
    else
        fail "the sync profile has this Mac's root, ghost's root, and case-insensitive matching"
    fi
    for f in run_onchange_after_60-load-backup-agent.sh.tmpl run_onchange_after_65-default-iterm-profile.sh.tmpl; do
        out="$(czx execute-template < "$src/$f")"
        if [ -n "${out//[[:space:]]/}" ]; then pass "$f runs on darwin"; else fail "$f runs on darwin"; fi
    done
    for f in run_onchange_after_50-enable-backup-timer.sh.tmpl \
             run_onchange_after_55-enable-ssh-agent.sh.tmpl \
             run_onchange_after_refresh-fontconfig-cache.sh.tmpl \
             run_once_before_40-clone-stumpwm-config.sh.tmpl; do
        out="$(czx execute-template < "$src/$f")"
        if [ -z "${out//[[:space:]]/}" ]; then pass "$f renders empty on darwin"; else fail "$f renders empty on darwin"; fi
    done
    zshrc="$(czx execute-template < "$src/dot_zshrc.tmpl")"
    if grep -q 'shellenv' <<< "$zshrc"; then
        pass "the zsh configuration loads the Homebrew environment on darwin"
    else
        fail "the zsh configuration loads the Homebrew environment on darwin"
    fi
    if grep -qF 'MANPATH="/opt/local/share/man:${MANPATH:-}"' <<< "$zshrc" &&
       grep -q '/opt/local/bin/port' <<< "$zshrc" && grep -q 'PATH="/opt/local/bin:/opt/local/sbin:' <<< "$zshrc" \
       && [ "$(grep -n 'shellenv' <<< "$zshrc" | head -1 | cut -d: -f1)" -lt "$(grep -n '/opt/local/bin/port' <<< "$zshrc" | head -1 | cut -d: -f1)" ]; then
        pass "the zsh configuration puts MacPorts ahead of Homebrew on darwin"
    else
        fail "the zsh configuration puts MacPorts ahead of Homebrew on darwin"
    fi
    if grep -qE 'sapps|journalctl|grub-mkconfig' <<< "$zshrc"; then
        fail "the zsh configuration leaves out Linux-only aliases on darwin"
    else
        pass "the zsh configuration leaves out Linux-only aliases on darwin"
    fi
fi

if [ "$failures" -ne 0 ]; then
    echo "$failures case(s) failed" >&2
    exit 1
fi
echo "all cases passed"
