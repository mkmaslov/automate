#!/usr/bin/env bash
set -euo pipefail

#------------------------------------------------------------------------------
# Generate autounattend.xml from config.txt and a local XML template.
# Run from any directory. Requires Bash and awk; no downloads.
#------------------------------------------------------------------------------

error() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

PATH_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PATH_CONFIG="${PATH_ROOT}/config.txt"
CONFIG_KEYS=(TEMPLATE ARCH COMPUTER_NAME TIME_ZONE ADMIN_NAME ADMIN_DISPLAY_NAME
  ADMIN_PASSWORD USER_NAME USER_DISPLAY_NAME USER_PASSWORD INPUT_LOCALE
  SYSTEM_LOCALE UI_LANGUAGE USER_LOCALE EFI_SIZE_MB MSR_SIZE_MB RECOVERY_SIZE_MB
  WINDOWS_SIZE_MB)
SEEN='|'

# Read literal KEY=value pairs, never execute config.txt as shell code.
while IFS= read -r LINE || [[ -n "$LINE" ]]; do
  LINE="${LINE%$'\r'}"
  [[ "$LINE" =~ ^[[:space:]]*(#|$) ]] && continue
  [[ "$LINE" =~ ^([A-Z_]+)=(.*)$ ]] || error 'Expected KEY=value in config.txt.'
  KEY="${BASH_REMATCH[1]}"
  VALUE="${BASH_REMATCH[2]}"
  case " ${CONFIG_KEYS[*]} " in
    *" $KEY "*) ;;
    *) error "Unknown config key: $KEY" ;;
  esac
  [[ "$SEEN" != *"|$KEY|"* ]] || error "Duplicate config key: $KEY"
  [[ ! "$VALUE" =~ [[:cntrl:]] ]] || error "Control character in $KEY."
  [[ -n "$VALUE" || "$KEY" == *_PASSWORD ]] || error "Empty config key: $KEY"
  printf -v "$KEY" '%s' "$VALUE"
  export "$KEY"
  SEEN+="${KEY}|"
done < "$PATH_CONFIG"

for KEY in "${CONFIG_KEYS[@]}"; do
  [[ "$SEEN" == *"|$KEY|"* ]] || error "Missing config key: $KEY"
done

case "$ARCH" in
  amd64|arm64) ;;
  *) error 'ARCH must be amd64 or arm64.' ;;
esac

[[ "$TEMPLATE" =~ ^[a-zA-Z0-9_.-]+\.xml$ ]] || error 'TEMPLATE must be an XML filename, without a directory.'
PATH_TEMPLATE="${PATH_ROOT}/autounattend-templates/${TEMPLATE}"
[[ -f "$PATH_TEMPLATE" ]] || error "Template not found: $TEMPLATE"
# Partition sizes must be positive decimal integers (no shell arithmetic).
for KEY in EFI_SIZE_MB MSR_SIZE_MB RECOVERY_SIZE_MB; do
  [[ "${!KEY}" =~ ^[1-9][0-9]*$ ]] || error "$KEY must be a positive integer in MB."
done

# Only this generated fragment is inserted as XML rather than escaped text.
if [[ "$WINDOWS_SIZE_MB" == remaining ]]; then
  WINDOWS_PARTITION_SIZE='<Extend>true</Extend>'
else
  [[ "$WINDOWS_SIZE_MB" =~ ^[1-9][0-9]*$ ]] \
    || error 'WINDOWS_SIZE_MB must be remaining or a positive integer in MB.'
  WINDOWS_PARTITION_SIZE="<Size>${WINDOWS_SIZE_MB}</Size>"
fi
export WINDOWS_PARTITION_SIZE

# Write atomically so a failed generation preserves the previous output.
umask 077
PATH_TEMP="$(mktemp "${PATH_ROOT}/.autounattend.XXXXXX")"
trap 'rm -f "$PATH_TEMP"' EXIT

awk '
  BEGIN {
    if (tolower(ENVIRON["ADMIN_NAME"]) == tolower(ENVIRON["USER_NAME"]))
      fail("Account names must differ (case-insensitive).")
  }
  function fail(message) {
    print "ERROR: " message > "/dev/stderr"
    exit 1
  }
  function escape_xml(value, result, i, c) {
    result = ""
    for (i = 1; i <= length(value); i++) {
      c = substr(value, i, 1)
      if (c == "&") c = "&amp;"
      else if (c == "<") c = "&lt;"
      else if (c == ">") c = "&gt;"
      else if (c == "\"") c = "&quot;"
      result = result c
    }
    return result
  }
  {
    line = $0
    result = ""
    while (match(line, /\{\{[A-Z_]+\}\}/)) {
      key = substr(line, RSTART + 2, RLENGTH - 4)
      if (!(key in ENVIRON)) fail("Missing template value: " key)
      prefix = substr(line, 1, RSTART - 1)
      if (prefix ~ /\{\{|\}\}/) fail("Malformed template placeholder.")
      value = key == "WINDOWS_PARTITION_SIZE" ? ENVIRON[key] : escape_xml(ENVIRON[key])
      result = result prefix value
      line = substr(line, RSTART + RLENGTH)
    }
    if (line ~ /\{\{|\}\}/) fail("Malformed template placeholder.")
    print result line
  }
' "$PATH_TEMPLATE" > "$PATH_TEMP"

mv -f "$PATH_TEMP" "${PATH_ROOT}/autounattend.xml"
printf 'Generated %s/autounattend.xml from %s\n' "$PATH_ROOT" "$TEMPLATE"
