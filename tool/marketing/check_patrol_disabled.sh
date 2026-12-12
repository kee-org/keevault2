#!/usr/bin/env bash
# Fails if the patrol dependency is enabled in pubspec.yaml.
#
# Patrol must stay commented out (`#patrol: ^4.12.0`) except while tool/marketing/patrol.sh runs it,
# because https://github.com/leancodepl/patrol/issues/681 is still open. Run this before committing.
# It only looks at a `patrol:` dependency line under dependencies or dev_dependencies (two-space
# indent). The top-level `patrol:` configuration section is not a dependency and is ignored.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
PUBSPEC="${1:-$ROOT/pubspec.yaml}"

if [ ! -f "$PUBSPEC" ]; then
  echo "check_patrol_disabled: $PUBSPEC not found" >&2
  exit 2
fi

# Track the current top-level section. A dependency line is `  patrol:` (two spaces) directly
# under `dependencies:` or `dev_dependencies:`, not commented out.
hits=$(awk '
  /^[A-Za-z_]/ {
    section = $0
    sub(/:.*/, "", section)
    next
  }
  (section == "dependencies" || section == "dev_dependencies") && /^  patrol:/ {
    print FNR": "$0
  }
' "$PUBSPEC")

if [ -n "$hits" ]; then
  echo "check_patrol_disabled: the patrol dependency is enabled in $PUBSPEC:" >&2
  echo "$hits" >&2
  echo "Comment it out again (\`#patrol: ^4.12.0\`) or run tool/marketing/patrol.sh disable." >&2
  echo "Patrol stays disabled until https://github.com/leancodepl/patrol/issues/681 is fixed." >&2
  exit 1
fi

echo "check_patrol_disabled: patrol dependency is commented out"
