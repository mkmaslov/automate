#!/usr/bin/env bash
set -euo pipefail

#------------------------------------------------------------------------------
# This script inserts shared code into template scripts.
# Input: .sh file in ../src/
# Output: .sh file in ../dist/
# Content between BEGIN_SHARED and END_SHARED tags is replaced with
# the blocks of ./shared.sh (variables and functions with their comments),
# which are used by the script, directly or through other blocks.
#------------------------------------------------------------------------------

# Generate paths
PATH_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PATH_SRC="${PATH_ROOT}/src"
PATH_DIST="${PATH_ROOT}/dist"
PATH_SHARED="${PATH_ROOT}/build/shared.sh"

MARKER_BEGIN='# BEGIN_SHARED'
MARKER_END='# END_SHARED'
# Section banner line
BANNER="#$(printf '═%.0s' {1..78})"

# Blocks of shared.sh start at column 0: a variable assignment, a function
# ("name() {" ending with "}" on the same line or on a line of its own) and
# the comment lines right above them. Block names found in the script (outside
# of comments) are inserted, along with blocks they use in turn.
replace_shared_block() {
  local FILE_SRC="$1"
  local FILE_DIST="$2"
  awk -v begin="$MARKER_BEGIN" -v end="$MARKER_END" -v banner="$BANNER" \
    -v shared_file="$PATH_SHARED" '
    # Collect words of the code, optionally without assignments and "$var"
    function words(code, set, drop,    n, i, w) {
      split("", set)
      if (drop) {
        gsub(/[A-Za-z_][A-Za-z0-9_]*=/, " ", code)
        gsub(/[$][{]?[A-Za-z_][A-Za-z0-9_]*/, " ", code)
      }
      gsub(/[^A-Za-z0-9_]/, " ", code)
      n = split(code, w, " ")
      for (i = 1; i <= n; i++) set[w[i]] = 1
    }
    function add_words(code, set, drop,    w, k) {
      words(code, w, drop)
      for (k in w) set[k] = 1
    }
    function print_section(title, type,    i, first) {
      print ""
      print banner
      print "# " title
      print banner
      print ""
      first = 1
      for (i = 1; i <= nb; i++) {
        if (!used[i] || kind[i] != type) continue
        # Separate functions and commented variables with an empty line
        if (!first && (type == "f" || cmt[i])) print ""
        print text[i]
        first = 0
      }
    }
    function in_section(type,    i) {
      for (i = 1; i <= nb; i++) if (used[i] && kind[i] == type) return 1
      return 0
    }
    BEGIN {
      while ((getline line < shared_file) > 0) {
        if (line == begin) { on = 1; continue }
        if (line == end && on) break
        if (!on) continue
        if (infunc) {
          text[nb] = text[nb] "\n" line
          if (line !~ /^[ \t]*#/) code[nb] = code[nb] "\n" line
          if (line == "}") infunc = 0
        } else if (line ~ /^#/) {
          comment = comment (comment == "" ? "" : "\n") line
        } else if (line ~ /^[A-Za-z_][A-Za-z0-9_]*=/ ||
                   line ~ /^[a-z_]+ ?[(][)] ?[{]/) {
          nb++
          kind[nb] = (line ~ /^[A-Za-z_][A-Za-z0-9_]*=/) ? "v" : "f"
          name[nb] = line
          sub(/[= (].*/, "", name[nb])
          text[nb] = (comment == "" ? "" : comment "\n") line
          cmt[nb] = (comment != "")
          code[nb] = line
          # One-line functions end with "}", others continue until "}"
          if (kind[nb] == "f" && line ~ /[{]$/) infunc = 1
          comment = ""
        } else {
          comment = ""
        }
      }
      close(shared_file)
    }
    # Copy the script, skipping the placeholder, remember its code
    {
      if (inblock) { if ($0 == end) inblock = 0; next }
      if ($0 == begin && !found) { found = inblock = 1; slot = n; next }
      out[++n] = $0
      if ($0 !~ /^[ \t]*#/) src = src "\n" $0
    }
    END {
      if (!found) slot = n
      add_words(src, callset, 1)
      add_words(src, refset, 0)
      # Repeat until no new blocks are required
      do {
        changed = 0
        for (i = 1; i <= nb; i++) {
          if (used[i]) continue
          if (kind[i] == "f" ? !(name[i] in callset) : !(name[i] in refset))
            continue
          used[i] = changed = 1
          add_words(code[i], callset, 1)
          add_words(code[i], refset, 0)
        }
      } while (changed)
      for (i = 1; i <= slot; i++) print out[i]
      if (found && in_section("v")) print_section("VARIABLES", "v")
      if (found && in_section("f")) print_section("FUNCTIONS", "f")
      for (i = slot + 1; i <= n; i++) print out[i]
    }
    ' "$FILE_SRC" > "$FILE_DIST"
}

# Clean target directory
rm -rf "$PATH_DIST" && mkdir -p "$PATH_DIST"

find "$PATH_SRC" -type f | while IFS= read -r FILE_SRC; do
  PATH_RELATIVE="${FILE_SRC#"$PATH_SRC"/}"
  FILE_DIST="${PATH_DIST}/${PATH_RELATIVE}"
  mkdir -p "$(dirname "$FILE_DIST")"
  replace_shared_block "$FILE_SRC" "$FILE_DIST"
  chmod +x "$FILE_DIST"
done

#------------------------------------------------------------------------------
