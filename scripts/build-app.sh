#!/usr/bin/env bash
# RecFrame.app を組み立てて ad-hoc 署名する (docs/specs/recframe.md §14.2)。
#
# 使い方: scripts/build-app.sh
#   SWIFT_BUILD_FLAGS: swift build に追加で渡すフラグ (空白区切り)。
#     例: SWIFT_BUILD_FLAGS="--build-system native" scripts/build-app.sh
# 出力: .build/RecFrame.app
set -euo pipefail

cd "$(dirname "$0")/.."

APP=".build/RecFrame.app"

# 追加フラグは意図的に単語分割する。
read -r -a extra_flags <<<"${SWIFT_BUILD_FLAGS:-}"

# 古いファイルが残ってバンドルの署名と食い違わないよう、上書きではなく作り直す。
rm -rf "$APP"

swift build -c release ${extra_flags[@]+"${extra_flags[@]}"}
bin_path="$(swift build -c release ${extra_flags[@]+"${extra_flags[@]}"} --show-bin-path)"

version="$(sed -n 's/^let recframeVersion = "\(.*\)"$/\1/p' Sources/recframe/Version.swift)"
if [[ ! "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "error: Version.swift から recframeVersion を読み取れない (得られた値: '$version')" >&2
  exit 1
fi

mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$bin_path/recframe" "$APP/Contents/MacOS/RecFrame"
cp packaging/Info.plist "$APP/Contents/Info.plist"
plutil -replace CFBundleShortVersionString -string "$version" "$APP/Contents/Info.plist"
plutil -replace CFBundleVersion -string "$version" "$APP/Contents/Info.plist"
cp LICENSE "$APP/Contents/Resources/LICENSE"

# アイコン: packaging/AppIcon.png から iconset を作り、.icns に変換する。
# 一時ファイルは .build の下に置き、毎回作り直す。
icon_work=".build/AppIcon.iconset"
rm -rf "$icon_work"
mkdir -p "$icon_work"
for size in 16 32 128 256 512; do
  sips -z "$size" "$size" packaging/AppIcon.png --out "$icon_work/icon_${size}x${size}.png" >/dev/null
  sips -z "$((size * 2))" "$((size * 2))" packaging/AppIcon.png \
    --out "$icon_work/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$icon_work" -o "$APP/Contents/Resources/AppIcon.icns"

codesign --force --sign - "$APP"

plutil -lint "$APP/Contents/Info.plist"
codesign --verify --strict --verbose=2 "$APP"

echo "built: $APP (version $version)"
