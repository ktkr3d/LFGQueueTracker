#!/usr/bin/env bash
set -euo pipefail

# スクリプト自身の場所からプロジェクトのルートディレクトリへ移動
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
cd "${PROJECT_ROOT}"

# .toc ファイルを検索（ルート直下の1つ目を対象とする）
TOC_FILE=$(find . -maxdepth 1 -name "*.toc" | head -n 1)
if [[ -z "${TOC_FILE}" ]]; then
    echo "エラー: ルートディレクトリに .toc ファイルが見つかりません。" >&2
    exit 1
fi

# WoWのアドオンフォルダ名（.tocの拡張子を除いたファイル名）
ADDON_DIR_NAME=$(basename "${TOC_FILE}" .toc)

# .toc から Title と Version を抽出
# 1. "## Title:" と "## Version:" の行を取得
# 2. 改行コード(CR)を削除
# 3. WoWの色コード(|cFFFFFFFF や |r)を除去し、前後の空白を削除
TITLE=$(grep -E '^##\s*Title:' "${TOC_FILE}" | head -n 1 | tr -d '\r' | sed -E 's/^##\s*Title:\s*//; s/\|c[0-9a-fA-F]{8}//g; s/\|r//g; s/^[[:space:]]+//; s/[[:space:]]+$//')
VERSION=$(grep -E '^##\s*Version:' "${TOC_FILE}" | head -n 1 | tr -d '\r' | sed -E 's/^##\s*Version:\s*//; s/^[[:space:]]+//; s/[[:space:]]+$//')

if [[ -z "${TITLE}" || -z "${VERSION}" ]]; then
    echo "エラー: .toc ファイルから Title または Version を読み取れませんでした。" >&2
    echo "TITLE='${TITLE}', VERSION='${VERSION}'" >&2
    exit 1
fi

# ファイル名として使えない文字（スラッシュやコロンなど）をハイフンに置換
SAFE_TITLE=$(echo "${TITLE}" | sed -E 's/[\/\\:*?"<>|]/-/g')
SAFE_VERSION=$(echo "${VERSION}" | sed -E 's/[\/\\:*?"<>|]/-/g')

# 出力先ディレクトリとZIPファイルパスの設定
OUTPUT_DIR="${SCRIPT_DIR}/${SAFE_VERSION}"
ZIP_PATH="${OUTPUT_DIR}/${SAFE_TITLE}-${SAFE_VERSION}.zip"

mkdir -p "${OUTPUT_DIR}"
rm -f "${ZIP_PATH}"

# 一時ディレクトリを作成し、終了時に自動削除する
TMP_DIR=$(mktemp -d)
trap 'rm -rf "${TMP_DIR}"' EXIT

# WoWアドオンとして認識されるよう、アドオン名と同名の親ディレクトリを作成
STAGE_DIR="${TMP_DIR}/${ADDON_DIR_NAME}"
mkdir -p "${STAGE_DIR}"

# .gitignore を考慮して対象ファイル（未コミット・新規含む）を一時ディレクトリへコピー
# .release フォルダ自身と .git 関連ファイルは除外する
git ls-files -co --exclude-standard -z | while IFS= read -r -d '' file; do
    if [[ "${file}" == .release/* || "${file}" == ".gitignore" || "${file}" == ".gitattributes" ]]; then
        continue
    fi
    if [[ -f "${file}" ]]; then
        mkdir -p "${STAGE_DIR}/$(dirname "${file}")"
        cp -p "${file}" "${STAGE_DIR}/${file}"
    fi
done

# 一時ディレクトリへ移動してZIP化（ルートに <アドオン名>/ が配置される）
(
    cd "${TMP_DIR}"
    zip -rq "${ZIP_PATH}" "${ADDON_DIR_NAME}"
)

echo "アーカイブが完了しました:"
echo "  Title  : ${TITLE}"
echo "  Version: ${VERSION}"
echo "  Output : ${ZIP_PATH}"
