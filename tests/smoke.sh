#!/usr/bin/env bash
set -Eeuo pipefail
repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
bash -n "$repo/install.sh"
output="$(bash "$repo/install.sh" --dry-run)"
grep -q 'NO WRITES, NO INSTALLATION' <<<"$output"
grep -q 'NO DISK FORMATTING' <<<"$output"
if grep -nE '^[[:space:]]*(sudo[[:space:]]+)?(mkfs([.[:space:]]|$)|wipefs[[:space:]]|sgdisk[[:space:]]|fdisk[[:space:]]|refind-install[[:space:]]|grub-install[[:space:]])' "$repo/install.sh"; then
  echo 'Dangerous disk/boot command in bootstrap.' >&2
  exit 1
fi
! grep -q '^source .*local.conf' "$repo/install.sh" || { echo 'Do not execute untrusted local config.' >&2; exit 1; }
echo 'PASS: syntax, dry run and no destructive disk/boot operations'
