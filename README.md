<h1 align="center">ocb</h1>

<p align="center">
  <strong>OpenCode's terminal app, rewritten in Blood.</strong>
</p>

<p align="center">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue?style=flat" alt="MIT license"></a>
  <a href="#install"><img src="https://img.shields.io/badge/macOS-15%2B-555?style=flat" alt="macOS 15 or newer"></a>
  <a href="#install"><img src="https://img.shields.io/badge/Apple_Silicon-555?style=flat" alt="Apple Silicon"></a>
  <a href="#build-from-source"><img src="https://img.shields.io/badge/Linux_x86__64-experimental-555?style=flat" alt="Linux x86_64 from source (experimental)"></a>
  <a href="#build-from-source"><img src="https://img.shields.io/badge/Blood-0.0.25-b3202c?style=flat" alt="Blood 0.0.25"></a>
  <img src="https://img.shields.io/badge/status-experimental-555?style=flat" alt="Experimental">
</p>

> [!WARNING]
> **Not affiliated with OpenCode.** This is an unofficial, experimental rewrite. It isn't made or endorsed by the OpenCode team, so please don't take problems with it to them. **I'm not giving support.** Issues and pull requests are open, but may go unanswered.

ocb is a coding agent for your terminal: [OpenCode](https://github.com/anomalyco/opencode)'s terminal app and server, rewritten as one small program in [Blood](https://github.com/anomalyco/blood). For real work, use [OpenCode](https://opencode.ai).

<p align="center">
  <img src="docs/images/side-by-side.png" alt="OpenCode and ocb side by side after the same work session: 449 MB of memory against 4.8 MB" width="820">
</p>

## Benchmarks

<table>
  <tr>
    <td width="33%"><img src="docs/images/memory.png" alt="Memory at rest after 118 tool calls: OpenCode 449 MB, ocb 4.8 MB, 94 times less. At the busiest moment 553 against 20 MB, 27 times less."></td>
    <td width="33%"><img src="docs/images/opening-time.png" alt="Opening time until you can type: OpenCode 126 ms, ocb 10 ms, 12 times faster"></td>
    <td width="33%"><img src="docs/images/processor-time.png" alt="Processor time for the same session: OpenCode 47 s, ocb 12 s, 3.9 times less"></td>
  </tr>
</table>

ocb against OpenCode 2.7.0 on an M4 Pro, with a scripted model. **Answers don't come any faster,** because the model sets the pace. ocb also does less than OpenCode, which is part of the difference. [All numbers and how to run them yourself](docs/BENCHMARKS.md)

## Features

- **The everyday parts of OpenCode.** Sessions in tabs, diffs, undo and redo, Build and Plan, subagents, `@` files, pictures and `/` commands.
- **Your setup.** Reads your `opencode.json`, agents, commands, skills, MCP servers, server plugins and themes.
- **Your providers.** Anthropic, OpenAI, Google, OpenRouter, Z.AI and many more with an API key, or local models.
- **Standalone.** One 9 MB program. OpenCode doesn't have to be installed.
- **Red.** There's a `blood` theme, and it's the default.

Much is still missing, such as Code Mode and most account sign-ins. [What works and what doesn't](docs/DETAILS.md)

## Install

The download is for **Apple Silicon Macs with macOS 15 or newer**. On **Linux x86_64**, [build from source](#build-from-source). Linux support is experimental.

```sh
curl -fsSL https://github.com/DanielOu1208/ocb/releases/download/v0.1.0/ocb-0.1.0-macos-arm64.tar.gz | tar -xz
./ocb-0.1.0-macos-arm64/ocb
```

Type `/connect` to add a provider. Move `ocb` into a folder on your `PATH` to run it from anywhere.

> [!CAUTION]
> Like OpenCode, ocb runs commands and changes files **without asking first**. Nobody has reviewed it for security. [How safe it is, and how to make it ask](docs/SAFETY.md)

## Build from source

- **macOS** needs Apple's command line tools (`xcode-select --install`).
- **Linux x86_64** needs Git, curl, Clang 16+ and its matching LLD linker. [Blood 0.0.25](https://github.com/anomalyco/blood/tree/v0.0.25#get-started) needs glibc 2.27+ and an Intel Haswell or AMD Zen CPU or newer. ocb uses `/usr/bin/curl` for provider requests.

Use exactly Blood 0.0.25 on either platform. The language is pre-alpha, and other versions may not build ocb.

```sh
curl -fsSLO https://github.com/anomalyco/blood/raw/v0.0.25/tools/install/install.sh
sh install.sh --version 0.0.25
export PATH="$HOME/.blood/bin:$PATH"

git clone https://github.com/DanielOu1208/ocb.git
cd ocb
blood pkg fetch
blood build --lto full -o ocb
./ocb --version
```

Run `./ocb` to start. On Linux we check the build and basic `ocb run` commands with a local test provider. We test the interactive terminal on macOS. [CONTRIBUTING.md](CONTRIBUTING.md) covers the tests.

## License

[MIT](LICENSE). Prompts, themes and much of the behaviour come from OpenCode, which is also MIT. See [third-party notices](THIRD_PARTY_NOTICES.md).
