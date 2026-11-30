#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
# Generate SDK-owned files in an isolated temporary project.
flutter create --platforms=android --org vn.tando --project-name tando --no-pub "$tmp/tando"
mkdir -p android
cp -R "$tmp/tando/android/." android/
cp -R android_source/. android/
echo "Android scaffold ready (edit checked-in android_source, not generated android)."
