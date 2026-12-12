#!/usr/bin/env bash
# Compila ScreenHoster y arma build/ScreenHoster.app (firmada ad-hoc).
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release

APP="build/ScreenHoster.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/ScreenHoster" "$APP/Contents/MacOS/ScreenHoster"
cp Resources/Info.plist "$APP/Contents/Info.plist"

# Firma ad-hoc: necesaria para notificaciones y para que macOS recuerde
# el permiso de Grabación de pantalla.
codesign --force --deep --sign - "$APP"

echo "Listo: $APP"
echo "Para instalarla:  cp -R $APP /Applications/"
