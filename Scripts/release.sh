#!/bin/bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CASK_TEMPLATE="${PROJECT_DIR}/packaging/macsoftx.rb"
GENERATED_CASK="${PROJECT_DIR}/build/macsoftx.rb"

usage() {
    echo "用法: bash Scripts/release.sh <版本号>  (例如: 1.0.4)" >&2
    exit 1
}

if [ $# -ne 1 ]; then
    usage
fi

VERSION="$1"

# 校验版本号格式（简单）
if ! [[ "${VERSION}" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$ ]]; then
    echo "错误：版本号格式不合法，应为 x.y.z" >&2
    exit 1
}

echo "==> 校验 git 工作区是否干净..."
# 忽略构建产物（build/ 与 .build/）避免 DMG/二进制干扰发布校验
if ! git diff-index --quiet HEAD -- ':(exclude)build' ':(exclude).build' 2>/dev/null; then
    echo "错误：工作区有未提交改动，请先提交或 stash" >&2
    git status --porcelain -- ':(exclude)build' ':(exclude).build' >&2 || true
    exit 1
fi
if [ -n "$(git status --porcelain -- ':(exclude)build' ':(exclude).build' 2>/dev/null || true)" ]; then
    echo "错误：工作区有未跟踪文件或未提交改动" >&2
    git status --porcelain -- ':(exclude)build' ':(exclude).build' >&2
    exit 1
fi

echo "==> 版本号: ${VERSION}"

echo "==> 构建 Universal release (arm64 + x86_64)..."
swift build -c release --arch arm64 --arch x86_64

echo "==> 打包 .app 与 DMG（版本 ${VERSION}）..."
export RELEASE_VERSION="${VERSION}"
bash "${PROJECT_DIR}/Scripts/make-app.sh"
bash "${PROJECT_DIR}/Scripts/make-dmg.sh"

DMG_PATH="${PROJECT_DIR}/build/MacsoftX-${VERSION}.dmg"
if [ ! -f "${DMG_PATH}" ]; then
    echo "错误：未找到 DMG ${DMG_PATH}" >&2
    exit 1
fi

echo "==> 计算 SHA256..."
SHA256="$(shasum -a 256 "${DMG_PATH}" | awk '{print $1}')"
echo "    SHA256: ${SHA256}"

if [ ! -f "${CASK_TEMPLATE}" ]; then
    echo "错误：未找到 cask 模板 ${CASK_TEMPLATE}" >&2
    exit 1
fi

echo "==> 生成 Cask 文件: ${GENERATED_CASK}（保持模板干净）"
cp "${CASK_TEMPLATE}" "${GENERATED_CASK}"
sed -i '' "s/{{VERSION}}/${VERSION}/g" "${GENERATED_CASK}" 2>/dev/null || sed -i "s/{{VERSION}}/${VERSION}/g" "${GENERATED_CASK}"
sed -i '' "s/{{SHA256}}/${SHA256}/g" "${GENERATED_CASK}" 2>/dev/null || sed -i "s/{{SHA256}}/${SHA256}/g" "${GENERATED_CASK}"

echo ""
echo "==> 本地构建与 Cask 生成完成"
echo "    DMG: ${DMG_PATH}"
echo "    SHA256: ${SHA256}"
echo "    Cask: ${GENERATED_CASK}"
echo ""
echo "==> 后续发布步骤："
echo "    1. git tag v${VERSION} && git push origin v${VERSION}"
echo "    2. gh release create v${VERSION} \"${DMG_PATH}\" --title \"Macsoft X ${VERSION}\" --notes \"Macsoft X ${VERSION}\""
echo "    3. 将 ${GENERATED_CASK} 更新至 Jimmyzxk/homebrew-tap 的 Casks/macsoftx.rb 并推送："
echo "       cp \"${GENERATED_CASK}\" <homebrew-tap-repo>/Casks/macsoftx.rb"
echo "       git -C <homebrew-tap-repo> add Casks/macsoftx.rb && git -C <homebrew-tap-repo> commit -m \"macsoftx ${VERSION}\" && git -C <homebrew-tap-repo> push"
echo "    4. 验证：brew update && brew info --cask jimmyzxk/tap/macsoftx"
echo "==> 完成"
