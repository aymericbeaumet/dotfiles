# Local models with Ollama

Ollama is macOS-only in these dotfiles, installed by the `ollama` Homebrew formula.
`setup.sh` starts it through `brew services start ollama`, waits for the local API,
and installs missing models from `.config/ollama/models.txt`. The service starts
again at login. `--no-ollama` skips service startup and model installation; Linux
skips the entire section. Ollama does not belong in the mise configuration.

`~/.config/ollama` links to this repository's configuration directory. Add explicit
model tags there, one per line, then run:

```sh
rtk proxy node scripts/configure-ollama.mjs
```

The initial model is [`ministral-3:8b`](https://ollama.com/library/ministral-3:8b):
an approximately 6 GB quantized multilingual model, including English and French,
under Apache 2.0. Setup keeps installed models and does not remove models omitted
from the list. To update the contents of an already-installed tag, run
`rtk proxy ollama pull ministral-3:8b` explicitly.

The API listens on `http://127.0.0.1:11434`; the setup helper always targets that
local endpoint. Homebrew manages the launch agent and its environment. Model weights
and Ollama's own state remain under `~/.ollama`, outside the repository.

```sh
rtk proxy brew services info ollama
rtk proxy ollama list
rtk proxy ollama run ministral-3:8b
```
