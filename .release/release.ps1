# PowerShell script to create a release ZIP for the WoW Addon
Set-Location $PSScriptRoot

$tocFile = Get-ChildItem -Path ".." -Filter "*.toc" | Select-Object -First 1
if (-not $tocFile) {
    Write-Error "No TOC file found in the parent directory."
    exit
}
$tocPath = $tocFile.FullName

# TOCファイルからTitleとVersionを抽出
$title = ""
$version = ""
$tocContent = Get-Content $tocPath -Encoding UTF8

foreach ($line in $tocContent) {
    if ($line -match "## Title:\s*(.*)") { $title = $matches[1].Trim() }
    if ($line -match "## Version:\s*(.*)") { $version = $matches[1].Trim() }
}

if (-not $title -or -not $version) {
    Write-Error "Could not find Title or Version in TOC file."
    exit
}

# 出力ディレクトリの作成 (.release/Version名)
$releaseDir = Join-Path $PSScriptRoot $version
if (!(Test-Path $releaseDir)) { New-Item -ItemType Directory -Path $releaseDir | Out-Null }

$zipFileName = "$title-$version.zip"
$zipPath = Join-Path $releaseDir $zipFileName

# 一時的なステージングフォルダの作成
$stagingRoot = Join-Path $PSScriptRoot "staging"
$destFolder = Join-Path $stagingRoot $title
if (Test-Path $stagingRoot) { Remove-Item -Recurse -Force $stagingRoot }
New-Item -ItemType Directory -Path $destFolder | Out-Null

# プロジェクトファイルをコピー（ドットで始まるファイル/フォルダを除外）
Get-ChildItem -Path ".." | Where-Object { $_.Name -notmatch "^\." } | ForEach-Object {
    Copy-Item -Path $_.FullName -Destination $destFolder -Recurse
}

# ZIPファイルの作成
if (Test-Path $zipPath) { Remove-Item $zipPath }
Compress-Archive -Path $destFolder -DestinationPath $zipPath

# クリーンアップ
Remove-Item -Recurse -Force $stagingRoot
Write-Host "Created release zip: $zipPath"