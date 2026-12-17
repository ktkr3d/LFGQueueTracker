#!/bin/bash
set -e

WOW_DIR="$HOME/.local/share/Steam/steamapps/compatdata/3488534362/pfx/drive_c/Program Files (x86)/World of Warcraft"
RETAIL_DIR="_retail_/Interface/AddOns"
FOREVER_DIR="_forever_/Interface/AddOns"

#cd ..
#ADDON_NAME="${PWD##*/}"

PARENT_DIR_PATH="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ADDON_NAME="${PARENT_DIR_PATH##*/}"

cd $PARENT_DIR_PATH

# Retail 

DEST_DIR="$WOW_DIR/$RETAIL_DIR/$ADDON_NAME"
mkdir -p "$DEST_DIR"
git ls-files -z -c -o --exclude-standard | rsync -a --from0 --files-from=- ./ "$DEST_DIR/"

# Forever

DEST_DIR="$WOW_DIR/$FOREVER_DIR/$ADDON_NAME"
mkdir -p "$DEST_DIR"
git ls-files -z -c -o --exclude-standard | rsync -a --from0 --files-from=- ./ "$DEST_DIR/"

