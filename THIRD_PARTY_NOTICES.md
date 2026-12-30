# What belongs to others

The code written for ocb is under the MIT licence in [LICENSE](LICENSE). ocb also uses the work of others. This file says what, from whom, and under which licence. Whoever passes on the built program has to pass on this file, `LICENSE` and the folder [licences](licences) with it.

## OpenCode

ocb is written after [OpenCode](https://github.com/anomalyco/opencode) 2.6.6 and takes from it:

| What | Where it is here |
|---|---|
| Prompts: what models are told about their work, titles, summaries, `/init` and `/review` | `engine/prompt_texts.blood`, `engine/family_texts.blood`, `engine/to_turns.blood`, `engine/core_compact.blood`, `testdata/prompts.json`, `testdata/summary_prompt.txt` |
| How patches are read, how a web page becomes Markdown or text, how the web is searched, and which formatters are known | `engine/patching.blood`, `engine/html.blood`, `engine/web.blood`, `engine/search_web.blood`, `engine/formatters.blood`, `testdata/pages.json` |
| Names, descriptions, arguments and answers of the tools, and how calls with mistakes are put right | `engine/mending.blood`, `engine/tools.blood`, `engine/edit.blood`, `engine/files.blood`, `engine/search.blood`, `engine/shell.blood`, `engine/core_form.blood`, `engine/agents.blood`, `engine/run.blood` |
| The built-in agents, what they are told and what they may do | `engine/settings.blood`, `engine/rules.blood` |
| The colours of 34 themes, and how a theme file is read | `shades.blood` (made by `bench/shades.py` from OpenCode's theme files), `themefile.blood`, `themes.blood` |
| What a session is told about a goal and by whom it is reviewed, `/btw`, how hard models think, what they cost, and which of them count as small | `engine/goal.blood`, `aside.blood`, `engine/variants.blood`, `engine/money.blood`, `engine/titles.blood`; `testdata/levels.json` is recorded from OpenCode 2.6.6 |
| How skills, commands, instructions and references are found and told to a model, and the skill about OpenCode, shortened and changed | `engine/skills.blood`, `engine/own_commands.blood`, `engine/instructions.blood`, `engine/references.blood` |
| How a command line is taken apart for the rules, with its test cases | `engine/shell_line.blood`, `testdata/shell.json` |
| How undo works, the form of exported sessions and transcripts, and how its database is read | `engine/trees.blood`, `engine/undo.blood`, `engine/transfer.blood`, `exports.blood`, `engine/foreign.blood`, `testdata/opencode.sql` |
| The words of its settings box, its lists and its command line | `settings_box.blood`, `open.blood`, `levels.blood`, `args.blood`, `cli.blood`; `testdata/menus.json` and `testdata/typing.json` are recorded from OpenCode 2.6.6 |
| The word mark on the home screen, with "blood" added under it | `view.blood` |
| What a plugin sees and can do | `host/host.mjs`, and its copy in `engine/plugin_script.blood` |
| Its commands with their titles and keys, and how lists are ranked | `commands.blood`, `keymap.blood`, `fuzzy.blood`; `testdata/keys.json` and `testdata/fuzzy.json` are made from the results in its `packages/cli-rs/parity/fixtures` |
| The names of providers, settings, keys, commands, paths and events, and much of how all this looks and behaves | everywhere |

OpenCode is under the MIT licence:

> MIT License
>
> Copyright (c) 2025 opencode
>
> Permission is hereby granted, free of charge, to any person obtaining a copy
> of this software and associated documentation files (the "Software"), to deal
> in the Software without restriction, including without limitation the rights
> to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
> copies of the Software, and to permit persons to whom the Software is
> furnished to do so, subject to the following conditions:
>
> The above copyright notice and this permission notice shall be included in all
> copies or substantial portions of the Software.
>
> THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
> IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
> FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
> AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
> LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
> OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
> SOFTWARE.

### The themes

Many of these themes carry the names of colour schemes that other people made: aura, ayu, carbonfox, catppuccin, catppuccin-frappe, catppuccin-macchiato, cobalt2, cursor, dracula, everforest, flexoki, github, gruvbox, kanagawa, lucent-orng, material, matrix, mercury, monokai, nightowl, nord, one-dark, opencode, opencode-classic, orng, osaka-jade, palenight, rosepine, solarized, synthwave84, tokyonight, vercel, vesper and zenburn. OpenCode's theme files and its page about themes name no authors, so none can be named here. If one is yours and you want to be named, open an issue.

## Blood, its standard library and its packages

The built program contains parts of [Blood](https://github.com/anomalyco/blood) 0.0.25: its standard library and the packages `ansi`, `fuzzy`, `html`, `http`, `md`, `regex`, `schedule`, `syntax`, `terminal`, `tls`, `tls.io`, `tui`, `ui.doc`, `ui.tokens`, `walk` and `yaml`. `package.lock` names the exact version of each. All of them come from Blood's own repository and are under its licence: MIT, Copyright (c) 2026 Anomaly. The text is in [licences/blood/LICENSE](licences/blood/LICENSE).

Blood in turn uses the work of others, such as Unicode's tables, notcurses, Ghostty, Zstandard and FDLIBM. Its list is in [licences/blood/THIRD-PARTY-NOTICES.md](licences/blood/THIRD-PARTY-NOTICES.md), with the licence of Unicode beside it in [UNICODE-LICENSE.txt](licences/blood/UNICODE-LICENSE.txt). The list is copied whole. Not everything on it ends up in ocb.

## fuzzysort

`fuzzy.blood` finds and orders names in lists the way [fuzzysort](https://github.com/farzher/fuzzysort) does, which OpenCode uses. fuzzysort is under the MIT licence, whose text is the same as OpenCode's above: Copyright (c) 2018 Stephen Kamenar.

## Not included, but used

- Web pages are read the way the npm package [htmlparser2](https://github.com/fb55/htmlparser2) reads them, because OpenCode uses it. The letters in `engine/letters.blood` come from Unicode's tables, by way of Python's `unicodedata`; the [licence of Unicode](licences/blood/UNICODE-LICENSE.txt) lies with that of Blood. The names of characters in `engine/entities.blood` are those of the [HTML standard](https://html.spec.whatwg.org/multipage/named-characters.html).
- Patches have the form that the npm package `diff` ([jsdiff](https://github.com/kpdecker/jsdiff)) gives them, because OpenCode uses it.
- ocb starts programs that are on your computer: `curl`, your shell, and on macOS `sips` and `osascript`. Plugins need Bun or Node. None of these comes with ocb.
- The list of models comes from [models.dev](https://models.dev) when ocb runs. The names of providers in `engine/catalogue.blood` were made with `bench/providers.py` from the copy of that list in OpenCode's source.

## Names

OpenCode, Blood, Anomaly, Anthropic, Claude, OpenAI, ChatGPT, Google, GitHub, Ollama and all other names of products and companies belong to their owners. They are here only to say what ocb works with or is written after. None of these owners made ocb, supports it or is affiliated with it.
