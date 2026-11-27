# Skills
My skills for AI

This repo includes these forks as git submodules:

| Path | Fork | Original |
| --- | --- | --- |
| `mattpocock-skills/` | [BSweet16/mattpocock-skills](https://github.com/BSweet16/mattpocock-skills) | [mattpocock/skills](https://github.com/mattpocock/skills) |
| `pstack/` | [BSweet16/cursor-plugins](https://github.com/BSweet16/cursor-plugins) | [cursor/plugins](https://github.com/cursor/plugins) |
| `superpowers/` | [BSweet16/superpowers](https://github.com/BSweet16/superpowers) | [obra/superpowers](https://github.com/obra/superpowers) |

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

2. To pull in updates from an original repo, add it as a remote once, then merge and push to the fork. For example, for `mattpocock-skills/`:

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

   For `pstack/` and `superpowers/`, use the same steps with that submodule's original repo URL from the table above as the upstream URL.
