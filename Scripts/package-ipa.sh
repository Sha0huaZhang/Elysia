#!/bin/bash
#
# 把 iOS target 打包成可直接交给 TrollStore 安装的 .ipa。
#
# 用法：
#     Scripts/package-ipa.sh <scheme> [输出目录]
#
# 例：
#     Scripts/package-ipa.sh ElysiaProbe
#     Scripts/package-ipa.sh ElysiaiOS
#
# 为什么要自己去签名：TrollStore 不需要 Apple 开发者账号，它用自己的证书重签，
# 所以这里只要产出一个结构正确的 Payload/，二进制用 ldid 做一次 ad-hoc 签名
# 让文件本身看起来是签过的（部分设备/安装方式要求这个）。
#
# 注意：这里刻意不调用 codesign。codesign 对 iOS 应用要求证书与 provisioning
# profile，没有付费账号时会直接失败；ldid 的 ad-hoc 签名才是这条路线的正确做法。

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

if [[ $# -lt 1 ]]; then
    echo "用法: Scripts/package-ipa.sh <scheme> [输出目录]" >&2
    exit 1
fi

SCHEME="$1"
OUT_DIR="${2:-$REPO_ROOT/ipa}"
DERIVED_DATA="${DERIVED_DATA:-/tmp/elysia-ios-derived}"
APP_NAME="$SCHEME"

echo "==> building $SCHEME (Release, iphoneos)"

xcodebuild \
    -project "$REPO_ROOT/Elysia.xcodeproj" \
    -scheme "$SCHEME" \
    -configuration Release \
    -sdk iphoneos \
    -destination 'generic/platform=iOS' \
    -derivedDataPath "$DERIVED_DATA" \
    CODE_SIGNING_ALLOWED=NO \
    CODE_SIGNING_REQUIRED=NO \
    ONLY_ACTIVE_ARCH=NO \
    build

APP="$DERIVED_DATA/Build/Products/Release-iphoneos/$APP_NAME.app"
if [[ ! -d "$APP" ]]; then
    # 有些 scheme 名与产物名不同，兜底取目录里唯一的 .app
    APP="$(find "$DERIVED_DATA/Build/Products/Release-iphoneos" -maxdepth 1 -name '*.app' -type d | head -1)"
fi
if [[ -z "${APP:-}" || ! -d "$APP" ]]; then
    echo "error: 找不到 .app 产物" >&2
    exit 1
fi

BUNDLE_NAME="$(basename "$APP" .app)"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Info.plist")"
EXECUTABLE="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$APP/Info.plist")"

echo "==> app: $APP"
echo "==> version: $VERSION"
echo "==> architectures: $(lipo -archs "$APP/$EXECUTABLE")"

# TrollStore 会重签，这里只是让产物自身具备 ad-hoc 签名
if command -v ldid >/dev/null 2>&1; then
    echo "==> ldid -S（ad-hoc 签名）"
    ldid -S "$APP/$EXECUTABLE"
else
    echo "warning: 没找到 ldid，产物保持未签名（TrollStore 通常也能装）" >&2
fi

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
mkdir -p "$STAGE/Payload"
cp -R "$APP" "$STAGE/Payload/"

mkdir -p "$OUT_DIR"
IPA="$OUT_DIR/$BUNDLE_NAME-$VERSION.ipa"
rm -f "$IPA"
( cd "$STAGE" && zip -qry "$IPA" Payload )

echo "==> ${IPA} ($(du -h "$IPA" | cut -f1))"
echo "    可以直接拖给 TrollStore / Filza 安装"
