#!/bin/zsh
# Builds Dotfiles.app into app/build and installs it. Needs only the Xcode
# Command Line Tools, which Homebrew already requires.
#
#   app/build.sh            build
#   app/build.sh --install  build if anything changed, then copy to /Applications
set -euo pipefail

APP_DIR="${0:A:h}"
REPO="${APP_DIR:h}"
BUILD="$APP_DIR/build"
APP="$BUILD/Dotfiles.app"
CONTENTS="$APP/Contents"

# Somewhere to install that doesn't need sudo.
DEST="/Applications"
[[ -w "$DEST" ]] || DEST="$HOME/Applications"

# Everything that goes into the app, including where the repo is. Rebuilding only
# when this changes keeps `make` quick, and keeps macOS from asking for folder
# access again: it treats every new build as a new app.
STAMP="$(cd "$APP_DIR" && { print -r -- "$REPO"; cat build.sh Info.plist Sources/**/*.swift } | shasum | cut -d' ' -f1)"

if [[ "${1:-}" == "--install" && -d "$DEST/Dotfiles.app" &&
      "$(cat "$DEST/Dotfiles.app/Contents/Resources/stamp" 2>/dev/null)" == "$STAMP" ]]; then
  echo "Dotfiles.app is up to date"
  exit 0
fi

echo "Building Dotfiles.app..."
rm -rf "$APP"
mkdir -p "$CONTENTS/MacOS" "$CONTENTS/Resources"

swiftc -O -wmo -num-threads "$(sysctl -n hw.ncpu)" -parse-as-library -target "$(uname -m)-apple-macos14.0" \
  -o "$CONTENTS/MacOS/Dotfiles" "$APP_DIR"/Sources/**/*.swift

cp "$APP_DIR/Info.plist" "$CONTENTS/Info.plist"
plutil -insert DotfilesDirectory -string "$REPO" "$CONTENTS/Info.plist"

# The icon is drawn in Swift (Sources/UI/Icon.swift), so there are no image files.
rm -rf "$BUILD/AppIcon.iconset"
"$CONTENTS/MacOS/Dotfiles" --write-icon "$BUILD/AppIcon.iconset"
iconutil -c icns -o "$CONTENTS/Resources/AppIcon.icns" "$BUILD/AppIcon.iconset"

print -r -- "$STAMP" > "$CONTENTS/Resources/stamp"
codesign --force --sign - "$APP" 2>/dev/null

if [[ "${1:-}" == "--install" ]]; then
  mkdir -p "$DEST"
  rm -rf "$DEST/Dotfiles.app"
  cp -R "$APP" "$DEST/Dotfiles.app"
  echo "Installed $DEST/Dotfiles.app"
else
  echo "Built $APP"
fi
