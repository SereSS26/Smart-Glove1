#!/bin/bash
set -euo pipefail

# Xcode signs even simulator Flutter.framework copies. iCloud may reattach
# FinderInfo to bundles under Desktop; keep only generated iOS output outside it.
task_app_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
task_ios_output="$task_app_dir/build/ios"
task_ios_cache="${MANUSA_IOS_BUILD_DIR:-$HOME/Library/Caches/Manusa/ios-build}"
task_migrated=0

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "iOS builds require macOS and Xcode." >&2
  exit 1
fi

mkdir -p "$(dirname "$task_ios_cache")" "$task_app_dir/build"
if [[ -L "$task_ios_output" ]]; then
  # Preserve an existing developer-selected cache.
  task_ios_cache="$(cd "$task_ios_output" && pwd -P)"
elif [[ -e "$task_ios_output" ]]; then
  if [[ -e "$task_ios_cache" ]]; then
    echo "Both iOS output and cache exist; preserve them and choose an empty MANUSA_IOS_BUILD_DIR." >&2
    exit 1
  fi
  mv "$task_ios_output" "$task_ios_cache"
  task_migrated=1
  ln -s "$task_ios_cache" "$task_ios_output"
else
  mkdir -p "$task_ios_cache"
  ln -s "$task_ios_cache" "$task_ios_output"
fi

# Flutter stamps contain absolute output paths. Clear only iOS unpack stamps
# after a move so stale aliases cannot delete the newly copied engine binary.
if [[ "$task_migrated" == 1 ]]; then
  /usr/bin/find "$task_ios_cache" -name '.last_build_id' -type f -delete
  if [[ -d "$task_app_dir/.dart_tool/flutter_build" ]]; then
    /usr/bin/find "$task_app_dir/.dart_tool/flutter_build" -name '*_unpack_ios.stamp' -type f -delete
  fi
fi

# Previously generated bundles can retain Finder metadata after being moved.
# Limit cleanup to generated bundle directories; leave sources and other builds intact.
/usr/bin/find "$task_ios_cache" -type d \( -name '*.framework' -o -name '*.xcframework' -o -name '*.bundle' -o -name '*.app' \) \
  -exec /usr/bin/xattr -d com.apple.FinderInfo {} \; 2>/dev/null || true
/usr/bin/find "$task_ios_cache" -type d \( -name '*.framework' -o -name '*.xcframework' -o -name '*.bundle' -o -name '*.app' \) \
  -exec /usr/bin/xattr -d com.apple.ResourceFork {} \; 2>/dev/null || true
printf 'iOS build cache: %s\n' "$task_ios_cache"
