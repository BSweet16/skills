# Skills
My skills for AI

This repo includes these forks as git submodules:

| Path | Fork | Original |
| --- | --- | --- |
| `mattpocock-skills/` | [BSweet16/mattpocock-skills](https://github.com/BSweet16/mattpocock-skills) | [mattpocock/skills](https://github.com/mattpocock/skills) |
| `pstack/` | [BSweet16/cursor-plugins](https://github.com/BSweet16/cursor-plugins) | [cursor/plugins](https://github.com/cursor/plugins) |

The `pstack/` submodule holds the whole cursor/plugins repo, and the pstack skills are in `pstack/pstack/`.

## Quick start

1. Clone the repo with its submodules:

   ```sh
   git clone --recurse-submodules https://github.com/BSweet16/Skills.git
   ```

   If you already cloned without submodules, run this from the repo root:

   ```sh
   git submodule update --init
   ```

2. Install the skills into your Claude Code user config (`~/.claude/skills`, or `$CLAUDE_CONFIG_DIR/skills`). Use whichever script suits the machine. Both do the same thing.

   macOS, Linux, or Git Bash on Windows:

   ```sh
   ./install-skills.sh               # link the skills (the default)
   ./install-skills.sh --copy        # copy them instead
   ./install-skills.sh --dry-run     # see what would change first
   ./install-skills.sh --uninstall
   ```

   PowerShell on Windows (or PowerShell 7 anywhere):

   ```powershell
   ./install-skills.ps1              # link the skills (the default)
   ./install-skills.ps1 -Copy
   ./install-skills.ps1 -DryRun
   ./install-skills.ps1 -Uninstall
   ```

   If Windows blocks the script, run `powershell -ExecutionPolicy Bypass -File install-skills.ps1`.

   What gets installed:

   - **Top-level skills**, the ones each upstream publishes for Claude Code: Matt Pocock's skills listed in `mattpocock-skills/.claude-plugin/plugin.json`, and pstack's skills in `pstack/harness/pstack/claude-code/skills/`.
   - **Dependencies**: other skills in the repo that a top-level skill needs, listed in [`skill-dependencies.txt`](skill-dependencies.txt). Nothing else is installed.
   - **Same-name skills**: Matt Pocock's version wins, then pstack's. The script prints each choice it made.

   Links mean a `git pull` here updates your installed skills right away. Run the script again after pulling, so that added or removed skills are picked up. The script removes only skills it installed itself, and it leaves any other skill folder alone unless you pass `--force` (`-Force`).

3. To pull in updates from an original repo, add it as a remote once, then merge and push to the fork. For example, for `mattpocock-skills/`:

   ```sh
   cd mattpocock-skills
   git remote add upstream https://github.com/mattpocock/skills.git
   git fetch upstream
   git merge upstream/main
   git push origin main
   cd ..
   git add mattpocock-skills
   git commit -m "Update mattpocock-skills submodule"
   ```

   For `pstack/`, use the same steps with `https://github.com/cursor/plugins.git` as the upstream URL.
