#!/bin/bash
# Compila "Mac Optimizer.app". Servono i Command Line Tools di Xcode 12 o successivi.
#   ./build.sh            compila per il Mac in uso
#   ./build.sh universal  Intel + Apple Silicon (usato in CI)
set -euo pipefail
cd "$(dirname "$0")"

APP="build/Mac Optimizer.app"
rm -rf build
mkdir -p "$APP/Contents/MacOS"
SDK="$(xcrun --sdk macosx --show-sdk-path)"

compile() { # architettura, sistema minimo, file di uscita
  xcrun swiftc -O -swift-version 5 -sdk "$SDK" -target "$1-apple-macos$2" Sources/*.swift -o "$3"
}

if [ "${1:-}" = "universal" ]; then
  compile x86_64 10.15 build/x86_64
  compile arm64 11.0 build/arm64
  lipo -create build/x86_64 build/arm64 -output "$APP/Contents/MacOS/MacOptimizer"
else
  compile "$(uname -m)" 10.15 "$APP/Contents/MacOS/MacOptimizer"
fi

cp scripts/Info.plist "$APP/Contents/Info.plist"
codesign --force --sign - "$APP"
echo "Fatto: $APP"
