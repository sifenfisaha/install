#!/usr/bin/env bash
# Links this checkout into Claude Code's personal skills folder, so `git pull` updates the installed skill.
# usage: ./install.sh                       (installs to ~/.claude/skills/install)
#        CLAUDE_SKILLS_DIR=/path ./install.sh
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
DEST="${CLAUDE_SKILLS_DIR:-$HOME/.claude/skills}/install"

mkdir -p "$(dirname "$DEST")"
if [ -e "$DEST" ] && [ ! -L "$DEST" ]; then
  echo "$DEST already exists and is not a symlink; move it aside and rerun" >&2
  exit 1
fi
ln -sfn "$HERE" "$DEST"
chmod +x "$HERE"/scripts/*.sh
echo "linked $DEST -> $HERE"
echo "installed. Start a new Claude Code session and run:  /install"
