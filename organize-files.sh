#!/usr/bin/env bash
# Examples:
#   ./organize-files.sh                         # organize current dir (non-recursive)
#   ./organize-files.sh -r                      # recurse through subfolders
#   ./organize-files.sh -s ~/Downloads -r       # organize Downloads recursively
#   ./organize-files.sh -s . -d ./Sorted        # move into ./Sorted/*
#   ./organize-files.sh --dry-run -r            # preview only
#   ./organize-files.sh --undo organize_moves_YYYYMMDD_HHMMSS.log


set -euo pipefail
IFS=$'\n\t'

VERSION="1.2.0"


# Defaults

SRC="."
DEST="."
RECURSE=0
DRYRUN=0
LOGFILE=""
INCLUDE_HIDDEN=0

OTHER="Other"


# Utilities


info()  { printf 'info: %s\n'  "$*"; }
warn()  { printf 'warn: %s\n'  "$*" >&2; }
error() { printf 'error: %s\n' "$*" >&2; }

usage() {
  cat <<'USAGE'
organize-files.sh — Sort files into folders by type.

Usage:
  ./organize-files.sh [-s SRC] [-d DEST] [-r] [--dry-run] [--log LOGFILE]
  ./organize-files.sh --undo LOGFILE
  ./organize-files.sh --help
  ./organize-files.sh --version

Options:
  -s, --src DIR         Source directory (default: .)
  -d, --dest DIR        Destination root (default: .)
  -r, --recursive       Recurse into subdirectories
      --dry-run         Show planned moves but do not change anything
      --log FILE        Write move log to FILE (auto-generated if omitted)
      --include-hidden  Include dotfiles and hidden files
      --undo FILE       Revert moves recorded in FILE
  -h, --help            Show help and exit
      --version         Show version and exit

Examples:
  ./organize-files.sh -r
  ./organize-files.sh -s ~/Downloads -d ~/Downloads/Sorted -r
  ./organize-files.sh --dry-run -r
  ./organize-files.sh --undo organize_moves_20250810_123000.log
USAGE
}

# Lowercase helper (portable, avoids locale headaches)
lower() { printf '%s' "$1" | tr '[:upper:]' '[:lower:]'; }

# Portable absolute path resolver:
# Tries: realpath -> python -> perl -> fallback to PWD concatenation.
abspath() {
  # $1: path
  local p="${1:-.}"
  if command -v realpath >/dev/null 2>&1; then
    # -m is GNU-only; call without it for portability
    realpath "$p" 2>/dev/null && return 0 || true
  fi
  if command -v python3 >/dev/null 2>&1; then
    python3 - "$p" <<'PY' || true
import os, sys
print(os.path.abspath(sys.argv[1]))
PY
    return 0
  fi
  if command -v perl >/dev/null 2>&1; then
    perl -MCwd=abs_path -e 'print abs_path(shift)' "$p" 2>/dev/null && return 0 || true
  fi
  # Fallback (not resolving symlinks or ../) — still good enough for overlap checks in many cases.
  case "$p" in
    /*) printf '%s\n' "$p" ;;
    *)  printf '%s/%s\n' "$PWD" "$p" ;;
  esac
}

timestamp() { date +"%Y%m%d_%H%M%S"; }

ensure_dir() { mkdir -p -- "$1"; }

# Generate a unique target path: file -> file (1).ext, (2), ...
unique_path() {
  local path="$1"
  [[ ! -e "$path" ]] && { printf '%s' "$path"; return 0; }

  local dir base ext n candidate
  dir="$(dirname -- "$path")"
  base="$(basename -- "$path")"
  ext=""
  if [[ "$base" == *.* ]]; then
    ext=".${base##*.}"
    base="${base%.*}"
  fi
  n=1
  while :; do
    candidate="${dir}/${base} (${n})${ext}"
    [[ ! -e "$candidate" ]] && { printf '%s' "$candidate"; return 0; }
    n=$((n+1))
  done
}


# Logging & Undo


log_move() {
  [[ -n "$LOGFILE" ]] || return 0
  printf '%s\t%s\n' "$1" "$2" >> "$LOGFILE"
}

undo_moves() {
  local logfile="$1"
  [[ -f "$logfile" ]] || { error "Undo log not found: $logfile"; exit 2; }

  # Read in reverse (tac not on macOS by default); use awk to reverse safely.
  awk ' { line[NR]=$0 } END { for(i=NR;i>=1;i--) print line[i] } ' "$logfile" |
  while IFS=$'\t' read -r from to; do
    [[ -z "${from:-}" || -z "${to:-}" ]] && continue
    if [[ -e "$to" ]]; then
      ensure_dir "$(dirname -- "$from")"
      local backpath
      backpath="$(unique_path "$from")"
      printf 'Revert: %s -> %s\n' "$to" "$backpath"
      mv -- "$to" "$backpath"
    else
      printf 'Skip (missing): %s\n' "$to"
    fi
  done
  info "Undo complete."
}


# Extension map (edit to taste)


declare -A MAP

# Images
for ext in jpg jpeg jpe png gif bmp tiff tif webp heic heif svg raw dng cr2 nef arw raf orf rw2; do MAP["$ext"]="Images"; done
# PDFs
MAP[pdf]="PDFs"
# Excel / Spreadsheets
for ext in xls xlsx xlsm xlsb ods csv tsv; do MAP["$ext"]="Excel"; done
# Word / Docs
for ext in doc docx odt rtf; do MAP["$ext"]="Documents"; done
# PowerPoint / Slides
for ext in ppt pptx odp key; do MAP["$ext"]="Presentations"; done
# Text / Markdown
for ext in txt md markdown rst; do MAP["$ext"]="Text"; done
# Code / Config
for ext in py js ts jsx tsx java c cpp h hpp cs go rb php sh bash zsh ps1 swift kt rs pl lua r scala dart sql html htm css json xml yml yaml toml ini conf env; do MAP["$ext"]="Code"; done
# Audio
for ext in mp3 wav flac aac m4a ogg oga opus aiff midi; do MAP["$ext"]="Audio"; done
# Video
for ext in mp4 m4v mov mkv webm avi wmv flv mpeg mpg ts; do MAP["$ext"]="Video"; done
# Archives
for ext in zip 7z rar tar gz bz2 xz tgz tbz tbz2 txz; do MAP["$ext"]="Archives"; done
# Design
for ext in psd ai eps indd sketch fig; do MAP["$ext"]="Design"; done
# eBooks
for ext in epub mobi azw3 djvu cbz cbr; do MAP["$ext"]="eBooks"; done


# Moves


do_move() {
  local src="$1" dest="$2"
  if (( DRYRUN )); then
    printf '[DRY-RUN] %s -> %s\n' "$src" "$dest"
    return 0
  fi
  ensure_dir "$(dirname -- "$dest")"
  # Avoid overwrite; pick a unique path if needed
  local final="$dest"
  if [[ -e "$dest" ]]; then
    final="$(unique_path "$dest")"
  fi
  mv -- "$src" "$final"
  printf 'Moved: %s -> %s\n' "$src" "$final"
  log_move "$src" "$final"
}


# Args


# Translate long options to short ones to use getopts reliably
LONGOPTS=()
while [[ $# -gt 0 ]]; do
  case "${1:-}" in
    --src)            LONGOPTS+=("-s" "$2"); shift 2;;
    --dest)           LONGOPTS+=("-d" "$2"); shift 2;;
    --recursive)      LONGOPTS+=("-r"); shift;;
    --dry-run)        LONGOPTS+=("-n"); shift;;
    --log)            LONGOPTS+=("-l" "$2"); shift 2;;
    --include-hidden) LONGOPTS+=("-H"); shift;;
    --undo)           LONGOPTS+=("-u" "$2"); shift 2;;
    --help)           LONGOPTS+=("-h"); shift;;
    --version)        LONGOPTS+=("-v"); shift;;
    --*) error "Unknown option: $1"; usage; exit 1;;
    *) LONGOPTS+=("$1"); shift;;
  esac
done
set -- "${LONGOPTS[@]}"

OPTIND=1
while getopts ":s:d:l:u:rnhvH" opt; do
  case "$opt" in
    s) SRC="$OPTARG" ;;
    d) DEST="$OPTARG" ;;
    l) LOGFILE="$OPTARG" ;;
    u) undo_moves "$OPTARG"; exit 0 ;;
    r) RECURSE=1 ;;
    n) DRYRUN=1 ;;
    H) INCLUDE_HIDDEN=1 ;;
    h) usage; exit 0 ;;
    v) printf 'organize-files.sh %s\n' "$VERSION"; exit 0 ;;
    \?) error "Unknown option: -$OPTARG"; usage; exit 1 ;;
    :)  error "Missing value for -$OPTARG"; usage; exit 1 ;;
  esac
done
shift $((OPTIND-1))


# Prep


[[ -d "$SRC" ]] || { error "Source is not a directory: $SRC"; exit 2; }
ensure_dir "$DEST"

if [[ -z "$LOGFILE" && $DRYRUN -eq 0 ]]; then
  LOGFILE="organize_moves_$(timestamp).log"
  : > "$LOGFILE"
  info "Logging moves to: $LOGFILE"
fi

SRC_ABS="$(abspath "$SRC")"
DEST_ABS="$(abspath "$DEST")"

# If DEST is inside SRC, avoid reprocessing files we just moved.
PRUNE_DEST_EXPR=()
case "$DEST_ABS" in
  "$SRC_ABS"/*) PRUNE_DEST_EXPR=( -path "$DEST_ABS/*" -prune -o );;
  *)            PRUNE_DEST_EXPR=();;
esac

# Build find arguments (portable -maxdepth is available in BSD and GNU find)
FIND_ARGS=( "$SRC" )
if (( RECURSE )); then
  : # unlimited depth
else
  FIND_ARGS+=( -maxdepth 1 )
fi

# Hidden files filter
if (( INCLUDE_HIDDEN )); then
  NAME_FILTER=( -type f -print0 )
else
  # Exclude dotfiles by name AND dot-directories at top level
  NAME_FILTER=( -type f ! -name ".*" -print0 )
fi


# Walk


# shellcheck disable=SC2038
while IFS= read -r -d '' file; do
  [[ -f "$file" ]] || continue

  name="$(basename -- "$file")"
  ext=""
  if [[ "$name" == *.* ]]; then
    ext="$(lower "${name##*.}")"
  fi

  folder="${MAP[$ext]:-$OTHER}"
  target_dir="$DEST_ABS/$folder"
  target_path="$target_dir/$name"

  # Skip if already in the correct destination folder
  file_dir="$(dirname -- "$file")"
  if [[ "$(abspath "$file_dir")" == "$target_dir" ]]; then
    continue
  fi

  do_move "$file" "$target_path"

done < <(
  # If DEST under SRC, prune it to avoid moving freshly moved files again
  find "${FIND_ARGS[@]}" \( "${PRUNE_DEST_EXPR[@]}" "${NAME_FILTER[@]}" \)
)

info "Done."
(( DRYRUN )) && info "This was a dry run. No files were moved."
