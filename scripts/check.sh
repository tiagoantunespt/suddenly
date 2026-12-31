#!/bin/bash
# Checks how the code is written: layout, lint and types. Pull requests have to pass it.
# Usage: scripts/check.sh [--fix] [swift] [rust] [web] [shell]   (all of them by default; --fix puts right what a tool can put right)
set -uo pipefail
cd "$(dirname "$0")/.." || exit
# Fixed versions, so everybody's machine and GitHub agree on the layout. Swift's comes with Xcode 26, and Rust's is the one the server is built with.
rust="$(sed -n 's/^FROM rust:\([0-9.]*\).*/\1/p' Dockerfile)" biome=2.6.12 shellcheck=v0.11.0 actionlint=1.7.12
fix=
[ "${1:-}" = --fix ] && { fix=1; shift; }
[ $# -gt 0 ] || set -- swift rust web shell
bad=0
ok() { echo "== $1"; shift; "$@" || bad=1; }

for part in "$@"; do
  case "$part" in
    swift)
      code=(Package.swift Sources Tests Tools)
      [ "$fix" ] && ok "Swift: laying out" swift format format --in-place --parallel --recursive "${code[@]}"
      ok "Swift" swift format lint --strict --parallel --recursive "${code[@]}"
      ;;
    rust)
      cd server || exit
      [ "$fix" ] && ok "Rust: laying out" cargo "+$rust" fmt
      ok "Rust: layout" cargo "+$rust" fmt --check
      ok "Rust: lint" cargo "+$rust" clippy --all-targets --locked -- -D warnings
      cd ..
      ;;
    web)
      if [ "$fix" ]; then ok "TypeScript and CSS: laying out" npx --yes "@biomejs/biome@$biome" check --write
      else ok "TypeScript and CSS" npx --yes "@biomejs/biome@$biome" ci; fi
      for folder in web site video; do
        [ -d "$folder/node_modules" ] || ok "$folder: installing" npm ci --prefix "$folder" --no-fund --no-audit
        ok "$folder: types" npm exec --prefix "$folder" -- tsc --noEmit --project "$folder"
      done
      ;;
    shell)
      if command -v shellcheck >/dev/null; then check=(shellcheck)
      else check=(docker run --rm -v "$PWD:/mnt:ro" "koalaman/shellcheck:$shellcheck"); fi
      # shellcheck disable=SC2046 # No script has a space in its name.
      ok "Shell scripts" "${check[@]}" --severity=warning $(git ls-files '*.sh')
      if command -v actionlint >/dev/null; then check=(actionlint)
      else check=(docker run --rm -v "$PWD:/repo:ro" -w /repo "rhysd/actionlint:$actionlint"); fi
      ok "GitHub workflows" "${check[@]}"
      ;;
    *) echo "There is no $part. Usage: scripts/check.sh [--fix] [swift] [rust] [web] [shell]"; exit 1 ;;
  esac
done
[ $bad = 0 ] && echo "All fine."
exit $bad
