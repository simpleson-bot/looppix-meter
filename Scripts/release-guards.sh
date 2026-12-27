# Shared by build.sh and package.sh, and run with stand-in programs by Tests/check-release-scripts.py.
# Every function says what is wrong and returns 1. Nothing here changes a file.

# Changed or new files that are not committed. Ignored ones, such as dist, do not count.
uncommitted_files() { git status --porcelain --untracked-files=normal; }

require_clean_tree() {
  local changes
  changes="$(uncommitted_files)" || { echo 'Git could not say whether everything is committed.' >&2; return 1; }
  if [[ -n "$changes" ]]; then
    printf 'Commit or remove these files first. The source package holds the current commit only:\n%s\n' "$changes" >&2
    return 1
  fi
}

# refuse_text <text> <file>: grep says 0 for found, 1 for not found and more than 1 when it could not read.
refuse_text() {
  local code=0
  LC_ALL=C grep -aqF -- "$1" "$2" || code=$?
  case "$code" in
    1) return 0 ;;
    0) echo 'The program still contains a folder name of this Mac.' >&2 ;;
    *) echo "The program could not be searched for folder names (grep: $code)." >&2 ;;
  esac
  return 1
}

# require_app <app> <version> <build>
require_app() {
  local app="$1" found
  found="$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")" || found='unreadable'
  [[ "$found" == "$2" ]] || { echo "The app has version $found instead of $2. Run Scripts/build.sh again." >&2; return 1; }
  found="$(plutil -extract CFBundleVersion raw "$app/Contents/Info.plist")" || found='unreadable'
  [[ "$found" == "$3" ]] || { echo "The app has build $found instead of $3. Run Scripts/build.sh again." >&2; return 1; }
  found="$(lipo -archs "$app/Contents/MacOS/LooppixMeter")" || found='unreadable'
  [[ "$found" == 'arm64' ]] || { echo "The app is built for $found instead of arm64." >&2; return 1; }
  codesign --verify --strict "$app" || { echo 'The signature of the app is not valid.' >&2; return 1; }
}

# require_built_from <file written by build.sh> <commit>
require_built_from() {
  local built='unknown'
  if [[ -f "$1" ]]; then built="$(cat "$1")"; fi
  [[ "$built" == "$2" ]] || { echo "The app was built from $built, not from the current commit. Run Scripts/build.sh again." >&2; return 1; }
}
