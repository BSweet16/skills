#!/usr/bin/env bash
# Installs this repo's skills into Claude Code. Runs on macOS, Linux, and Windows (Git Bash).
# install-skills.ps1 does the same thing for PowerShell. Keep the two in step.
#
# What gets installed:
#   Top-level skills, the ones each upstream publishes for Claude Code:
#     - Matt Pocock's skills listed in mattpocock-skills/.claude-plugin/plugin.json
#     - pstack's Claude Code skills in pstack/harness/pstack/claude-code/skills
#   Dependencies: other skills in this repo that the top-level skills need, listed in
#   skill-dependencies.txt. Nothing else is installed.
#
# When two skills share a name, Matt Pocock's wins, then pstack's Claude Code build,
# then the rest in path order.
#
# By default each skill is linked (a symlink, or a junction on Windows), so `git pull`
# updates installed skills right away. Re-running syncs: skills this script installed
# earlier that are no longer selected are removed. Folders it did not install are never
# touched unless you pass --force.

set -euo pipefail

usage() {
  cat <<'EOF'
Usage: ./install-skills.sh [options]

  --copy          Copy skill folders instead of linking them
  --target DIR    Skills directory to install into
                  (default: $CLAUDE_CONFIG_DIR/skills, or ~/.claude/skills)
  --force         Replace skill folders this script did not install
  --dry-run       Show what would happen without changing anything
  --uninstall     Remove every skill this script installed
  -h, --help      Show this help
EOF
}

mode=link
target=""
force=0
dry_run=0
uninstall=0

while [ $# -gt 0 ]; do
  case "$1" in
    --copy) mode=copy ;;
    --link) mode=link ;;
    --target) [ $# -ge 2 ] || { echo "--target needs a directory" >&2; exit 2; }; target="$2"; shift ;;
    --target=*) target="${1#--target=}" ;;
    --force) force=1 ;;
    --dry-run) dry_run=1 ;;
    --uninstall) uninstall=1 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
  shift
done

marker=".installed-by-skills-repo"
matt_manifest="mattpocock-skills/.claude-plugin/plugin.json"
pstack_skills="pstack/harness/pstack/claude-code/skills"
deps_file="skill-dependencies.txt"

is_windows=0
case "$(uname -s)" in MINGW*|MSYS*|CYGWIN*) is_windows=1 ;; esac

to_unix_path() {
  if [ "$is_windows" -eq 1 ] && command -v cygpath >/dev/null 2>&1; then cygpath -u "$1"; else printf '%s\n' "$1"; fi
}

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
if [ -z "$target" ]; then
  config_dir="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
  target="$(to_unix_path "$config_dir")/skills"
else
  target="$(to_unix_path "$target")"
fi

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

run() {
  if [ "$dry_run" -eq 1 ]; then echo "  [dry run] $*"; else "$@"; fi
}

# True when $1 is something this script installed: a link into this repo, or a copy with the marker.
owned_by_us() {
  local path="$1" resolved
  if [ -L "$path" ]; then
    resolved="$(cd -P "$path" 2>/dev/null && pwd)" || return 1
    case "$resolved/" in "$repo_root"/*) return 0 ;; esac
    return 1
  fi
  [ -f "$path/$marker" ]
}

# Removes an installed skill. A link is removed with rm -f (never -r), which leaves its target alone.
remove_skill() {
  if [ -L "$1" ]; then run rm -f "$1"; else run rm -rf "$1"; fi
}

make_link() {
  local src="$1" dest="$2"
  if [ "$is_windows" -eq 1 ]; then
    # Git Bash's ln -s silently copies on Windows, so make a junction (no admin rights needed).
    if [ "$dry_run" -eq 1 ]; then echo "  [dry run] junction $dest -> $src"; return; fi
    MSYS2_ARG_CONV_EXCL='*' cmd /c mklink /J "$(cygpath -w "$dest")" "$(cygpath -w "$src")" >/dev/null
  else
    run ln -s "$src" "$dest"
  fi
}

# ---------------------------------------------------------------- uninstall
if [ "$uninstall" -eq 1 ]; then
  removed=0
  if [ -d "$target" ]; then
    for dest in "$target"/*; do
      [ -e "$dest" ] || [ -L "$dest" ] || continue
      if owned_by_us "$dest"; then remove_skill "$dest"; removed=$((removed + 1)); fi
    done
  fi
  echo "Removed $removed skill(s) from $target"
  exit 0
fi

# ---------------------------------------------------------------- discover
# all.tsv: priority <TAB> relative path, every skill folder in the repo, best first.
(cd "$repo_root" && find . -name SKILL.md -not -path '*/.git/*' -not -path '*/node_modules/*') |
  sed -e 's#^\./##' -e 's#/SKILL\.md$##' |
  while IFS= read -r rel; do
    case "$rel" in
      mattpocock-skills/*) p=0 ;;
      "$pstack_skills"/*) p=1 ;;
      *) p=2 ;;
    esac
    printf '%s\t%s\n' "$p" "$rel"
  done | LC_ALL=C sort > "$work/all.tsv"

if [ ! -s "$work/all.tsv" ]; then
  echo "No skills found. If the submodules are empty, run: git submodule update --init" >&2
  exit 1
fi

# winners.tsv: name <TAB> relative path, the one folder that provides each name.
awk -F '\t' '{ n = $2; sub(/.*\//, "", n); if (!(n in seen)) { seen[n] = 1; print n "\t" $2 } }' \
  "$work/all.tsv" > "$work/winners.tsv"

# top.txt: top-level skill folders, in priority order.
: > "$work/top.txt"
if [ -f "$repo_root/$matt_manifest" ]; then
  grep -oE '"\./skills/[^"]+"' "$repo_root/$matt_manifest" | tr -d '"' |
    sed 's#^\./#mattpocock-skills/#' >> "$work/top.txt"
else
  echo "Warning: $matt_manifest not found. Is the mattpocock-skills submodule checked out?" >&2
fi
if [ -d "$repo_root/$pstack_skills" ]; then
  for d in "$repo_root/$pstack_skills"/*/; do
    [ -f "$d/SKILL.md" ] && printf '%s\n' "$pstack_skills/$(basename "$d")" >> "$work/top.txt"
  done
else
  echo "Warning: $pstack_skills not found. Is the pstack submodule checked out?" >&2
fi

# ---------------------------------------------------------------- select
# selected.tsv: name <TAB> relative path <TAB> reason
: > "$work/selected.tsv"
: > "$work/shadowed.txt"

lookup_winner() { awk -F '\t' -v n="$1" '$1 == n { print $2; exit }' "$work/winners.tsv"; }
is_selected() { awk -F '\t' -v n="$1" '$1 == n { f = 1; exit } END { exit !f }' "$work/selected.tsv"; }

while IFS= read -r rel; do
  [ -f "$repo_root/$rel/SKILL.md" ] || { echo "Warning: listed skill not found: $rel" >&2; continue; }
  name="$(basename "$rel")"
  winner="$(lookup_winner "$name")"
  if [ "$winner" != "$rel" ]; then
    printf '  %s: using %s instead of %s\n' "$name" "$winner" "$rel" >> "$work/shadowed.txt"
  fi
  is_selected "$name" || printf '%s\t%s\t%s\n' "$name" "$winner" "top-level" >> "$work/selected.tsv"
done < "$work/top.txt"

# Dependencies listed in skill-dependencies.txt: a skill name or a repo-relative path per line.
if [ -f "$repo_root/$deps_file" ]; then
  while IFS= read -r entry || [ -n "$entry" ]; do
    entry="$(printf '%s' "${entry%%#*}" | tr -d '\r' | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')"
    [ -n "$entry" ] || continue
    case "$entry" in
      */*) entry="${entry%/}"; entry="${entry%/SKILL.md}"
           [ -f "$repo_root/$entry/SKILL.md" ] || { echo "Warning: $deps_file: no skill at $entry" >&2; continue; }
           name="$(basename "$entry")"; rel="$entry" ;;
      *)   name="$entry"; rel="$(lookup_winner "$name")"
           [ -n "$rel" ] || { echo "Warning: $deps_file: no skill named $name" >&2; continue; } ;;
    esac
    is_selected "$name" || printf '%s\t%s\t%s\n' "$name" "$rel" "dependency" >> "$work/selected.tsv"
  done < "$repo_root/$deps_file"
fi

# ---------------------------------------------------------------- install
[ -d "$target" ] || run mkdir -p "$target"

installed=0
: > "$work/blocked.txt"
while IFS="$(printf '\t')" read -r name rel reason; do
  src="$repo_root/$rel"
  dest="$target/$name"
  if [ -e "$dest" ] || [ -L "$dest" ]; then
    if ! owned_by_us "$dest" && [ "$force" -eq 0 ]; then
      echo "  $name" >> "$work/blocked.txt"
      continue
    fi
    remove_skill "$dest"
  fi
  if [ "$mode" = link ]; then
    make_link "$src" "$dest"
  else
    run cp -R "$src" "$dest"
    if [ "$dry_run" -eq 0 ]; then printf 'source: %s\n' "$rel" > "$dest/$marker"; fi
  fi
  installed=$((installed + 1))
done < "$work/selected.tsv"

# Remove skills this script installed earlier that are no longer selected.
pruned=0
if [ -d "$target" ]; then
  for dest in "$target"/*; do
    [ -e "$dest" ] || [ -L "$dest" ] || continue
    name="$(basename "$dest")"
    if ! is_selected "$name" && owned_by_us "$dest"; then
      remove_skill "$dest"
      pruned=$((pruned + 1))
    fi
  done
fi

# ---------------------------------------------------------------- report
top_count="$(grep -c $'\ttop-level$' "$work/selected.tsv" || true)"
dep_count="$(grep -c $'\tdependency$' "$work/selected.tsv" || true)"
echo
echo "Installed $installed skill(s) into $target by $mode ($top_count top-level, $dep_count dependencies)"
if [ "$dep_count" -gt 0 ]; then
  echo
  echo "Dependencies:"
  grep $'\tdependency$' "$work/selected.tsv" | awk -F '\t' '{ printf "  %s (%s)\n", $1, $2 }'
fi
if [ -s "$work/shadowed.txt" ]; then
  echo
  echo "Same-name skills resolved by priority:"
  cat "$work/shadowed.txt"
fi
[ "$pruned" -eq 0 ] || { echo; echo "Removed $pruned skill(s) that are no longer selected"; }
if [ -s "$work/blocked.txt" ]; then
  echo
  echo "Not installed, because a folder this script did not create is already there (use --force to replace):"
  cat "$work/blocked.txt"
fi
echo
echo "Start a new Claude Code session to pick up the changes."
