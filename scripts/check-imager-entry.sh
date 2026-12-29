#!/usr/bin/env bash
set -euo pipefail

USAGE="Usage: scripts/check-imager-entry.sh [--full] [--catalogue]

Checks every entry in os-sublist.json. With no option it checks the fields, the
download link and its size, and the icon file.

  --full       Also download each image and compare both sizes and both hashes.
  --catalogue  Also compare each entry with Raspberry Pi's published catalogue,
               and fetch the icon over HTTP."

SUBLIST="$(cd "$(dirname "$0")/.." && pwd)/os-sublist.json"
REPO_ROOT="$(dirname "$SUBLIST")"
CATALOGUE_URL="https://downloads.raspberrypi.com/os_list_imagingutility_v4.json"
ICON_URL_PREFIX="https://raw.githubusercontent.com/OutOfAxis/fugo-raspberrypi/main/"
REQUIRED_FIELDS="name description url icon release_date extract_size extract_sha256 image_download_size image_download_sha256"
COMPARED_WITH_CATALOGUE="url extract_size extract_sha256 image_download_size image_download_sha256"

full=false
catalogue=false
for arg in "$@"; do
  case "$arg" in
    --full) full=true ;;
    --catalogue) catalogue=true ;;
    -h | --help)
      echo "$USAGE"
      exit 0
      ;;
    *)
      echo "Unknown option: $arg" >&2
      echo "$USAGE" >&2
      exit 2
      ;;
  esac
done

problems=0
problem() {
  echo "FAIL  $*"
  problems=$((problems + 1))
}
ok() {
  echo "ok    $*"
}

workdir="$(mktemp -d)"
trap 'rm -rf "$workdir"' EXIT

sha256_of() {
  shasum -a 256 | cut -d' ' -f1
}

byte_count() {
  wc -c | tr -d ' '
}

decompress() {
  case "$1" in
    *.zip) funzip ;;
    *.xz) xz -dc ;;
    *.gz) gzip -dc ;;
    *.zst) zstd -dc ;;
    *) cat ;;
  esac
}

if ! jq -e '.os_list | type == "array" and length > 0' "$SUBLIST" >/dev/null; then
  echo "FAIL  os-sublist.json has no os_list entries"
  exit 1
fi

if $catalogue; then
  curl -fsSL --retry 3 -o "$workdir/catalogue.json" "$CATALOGUE_URL"
fi

entry_count="$(jq '.os_list | length' "$SUBLIST")"
for ((i = 0; i < entry_count; i++)); do
  field() {
    jq -r --argjson i "$i" --arg f "$1" '.os_list[$i][$f] // empty' "$SUBLIST"
  }
  name="$(field name)"
  echo "== ${name:-entry $i}"

  for required in $REQUIRED_FIELDS; do
    [[ -n "$(field "$required")" ]] || problem "\"$required\" is missing"
  done
  if [[ "$(jq --argjson i "$i" '.os_list[$i].devices | length' "$SUBLIST")" == 0 ]]; then
    problem "\"devices\" is empty, so Imager shows the entry for no board"
  fi

  url="$(field url)"
  declared_download_size="$(field image_download_size)"
  if [[ "$url" != https://* ]]; then
    problem "url is not an https link: $url"
  elif head="$(curl -sIL --retry 3 -o /dev/null -w '%{http_code} %header{content-length}' "$url")"; then
    status="${head%% *}"
    served_size="${head#* }"
    if [[ "$status" != 200 ]]; then
      problem "url returns HTTP $status: $url"
    elif [[ "$served_size" != "$declared_download_size" ]]; then
      problem "url serves $served_size bytes, image_download_size says $declared_download_size"
    else
      ok "url returns the $served_size bytes that image_download_size declares"
    fi
  else
    problem "url could not be reached: $url"
  fi

  icon="$(field icon)"
  icon_path="${icon#"$ICON_URL_PREFIX"}"
  if [[ "$icon" != "$ICON_URL_PREFIX"* ]]; then
    problem "icon must be a file in this repository, linked as ${ICON_URL_PREFIX}<path>: $icon"
  elif [[ ! -s "$REPO_ROOT/$icon_path" ]]; then
    problem "icon points at $icon_path, which is not in this repository"
  else
    ok "icon $icon_path is in this repository"
  fi

  if $full && [[ "$url" == https://* ]]; then
    echo "      downloading the image to compare hashes"
    if curl -fsSL --retry 3 -o "$workdir/image" "$url"; then
      download_sha="$(sha256_of <"$workdir/image")"
      extract_size="$(decompress "$url" <"$workdir/image" | byte_count)"
      extract_sha="$(decompress "$url" <"$workdir/image" | sha256_of)"
      compare() {
        local label="$1" actual="$2" declared
        declared="$(field "$1")"
        if [[ "$actual" == "$declared" ]]; then
          ok "$label matches the file"
        else
          problem "$label is $declared, the file gives $actual"
        fi
      }
      compare image_download_sha256 "$download_sha"
      compare extract_size "$extract_size"
      compare extract_sha256 "$extract_sha"
      rm -f "$workdir/image"
    else
      problem "the image could not be downloaded: $url"
    fi
  fi

  if $catalogue; then
    if [[ "$icon" == https://* ]] && [[ "$(curl -sIL --retry 3 -o /dev/null -w '%{http_code}' "$icon")" != 200 ]]; then
      problem "icon does not return HTTP 200: $icon"
    fi

    unknown_tags="$(jq -r --argjson i "$i" --slurpfile cat "$workdir/catalogue.json" \
      '(.os_list[$i].devices // []) - [$cat[0].imager.devices[].tags[]] | join(", ")' "$SUBLIST")"
    if [[ -n "$unknown_tags" ]]; then
      problem "devices lists tags that no board in the catalogue has: $unknown_tags"
    else
      ok "every devices tag belongs to a board in the catalogue"
    fi

    jq --arg name "$name" '[.. | objects | select(has("url") and .name == $name)]' \
      "$workdir/catalogue.json" >"$workdir/listed.json"
    if [[ "$(jq 'length' "$workdir/listed.json")" == 0 ]]; then
      problem "Raspberry Pi's catalogue has no \"$name\" entry"
    else
      for compared in $COMPARED_WITH_CATALOGUE; do
        ours="$(field "$compared")"
        theirs="$(jq -r --arg f "$compared" '.[0][$f] // empty' "$workdir/listed.json")"
        if [[ "$ours" == "$theirs" ]]; then
          ok "catalogue has the same $compared"
        else
          problem "catalogue has $compared = $theirs, os-sublist.json has $ours"
        fi
      done
    fi
  fi
done

if ((problems > 0)); then
  echo "$problems problem(s) found"
  exit 1
fi
echo "All checks passed"
