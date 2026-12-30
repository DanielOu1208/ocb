# Details

<p>
  <img src="images/home.png" width="35%" alt="The home screen of ocb: a word mark, a box for the prompt, and the agent and model below it">
  <img src="images/edit.png" width="60%" alt="A session in ocb: a change to a file as a coloured diff, and the answer below it">
</p>

The commands are `ocb` in this folder, `ocb FOLDER` in another one, and `ocb run "PROMPT"` without a screen. `ocb --help` has the options. OpenTelemetry's Collector Builder is a program called `ocb` too. If you use that one, give this one another name.

## What works

- **The conversation:** Markdown, tables, code in colour, thoughts and finished work that open with a click, the output of commands while they run, and changes as diffs, side by side in wide windows. The mouse selects and copies. A scrollbar can be switched on. A sidebar shows what a session costs, its servers and its list of things to do.
- **Undo and redo** of a prompt with the files it changed, when the project is a git repository. Files that somebody else changed meanwhile are left alone, and so are those that a subagent changed in the background. ocb says which. A file that git does not know well, such as one with rights of its own, can come back with the usual ones.
- **Changes in one place:** `/diff` shows those of the last turn, of the branch or not yet committed.
- **Tools for the model:** `read`, `write`, `edit`, `patch` for GPT models, `shell`, `glob`, `grep`, `webfetch`, `websearch`, `skill`, and questions to you. The first search asks whether it may, and through which service.
- **Commands in the background:** a slow one goes there by itself, or with Ctrl+B, and the model hears how it ended.
- **Agents:** Build and Plan, the subagents General and Explore, and your own.
- **Sessions:** they are kept, go on after a restart, can work at the same time, and have tabs, at the top or down the side. You can rename, copy, export, move and delete them, and list a project's worktrees. Long ones are summed up. Those you have in OpenCode are in the list as well: opening one makes a copy, and OpenCode's own stays as it is.
- **Prompts:** `@` names files, folders, lines, agents, skills and references. Pictures can be pasted or dropped, what is open or selected in VS Code or Zed goes along, long pastes are folded, `!` runs a command of your own, Ctrl+X E opens your editor, and earlier prompts are there after a restart. A prompt can wait until the work is done.
- **`/btw` and `/goal`:** a question on the side, and something to work for until a reviewer finds it done.
- **Providers:** Anthropic, OpenAI, Google, OpenCode Zen, OpenRouter, Z.AI, DeepSeek, Groq, xAI, Mistral, Moonshot AI and more than 250 others with a key, LM Studio, vLLM and Ollama without one, OpenAI also with a ChatGPT account, and others through the settings. How hard a model thinks can be chosen.
- **Subscriptions** may only be allowed in certain programs. Z.AI's GLM Coding Plan is for the tools on [Z.AI's list](https://docs.z.ai/devpack/tool/others.md). OpenCode is on it, `ocb` is not, and Z.AI says that it may restrict accounts for that. So give `ocb` an ordinary Z.AI key (provider `zai`), and with the plan use `ocb --opencode`, where OpenCode itself makes the requests. Plans of other makers may have such rules, too, so read them first.
- **Your own words:** commands, skills, `AGENTS.md` or `CLAUDE.md`, `instructions` and references, from the places where OpenCode looks. Changes count at once.
- **MCP servers:** on your computer or at an address, also with a sign-in, and their prompts as commands.
- **Plugins:** those for OpenCode's server, with Bun or Node. ocb says by name what a plugin wants and does not get.
- **Themes:** OpenCode's, your own, the colours of your terminal, and `blood`, which is what you get until you choose another.
- **Settings and keys:** most of `opencode.json`, `.opencode` and `cli.json`, for you and per project, with shortcuts of your own. `/settings` changes those of the screen, and `/project` names what ocb does not use. Formatters run when the settings ask for them.
- **The command line:** `run`, `models`, `stats`, `session`, `auth`, `mcp`, `plugin`, `reload` and `debug`, with OpenCode's options. `stats` and `/stats` show what you used, with your sessions in OpenCode.

The tests talk to stand-ins for providers and accounts, never to real ones. So a real one can behave in a way that nobody has seen here.

## With OpenCode's own server

If OpenCode is installed, `ocb --opencode` is only the screen, and OpenCode's own server does the work, with its sign-ins and sessions. `ocb --server http://HOST:PORT` does the same with a server elsewhere, whose password goes into `OPENCODE_PASSWORD`. Only `http` is spoken there, so go through `ssh -L` when others can listen.

## What is missing

Compared with OpenCode 2.6.6. The list names the larger things and is not complete.

- Free models without a sign-in: OpenCode's makers keep them for OpenCode
- Scripts that call tools (Code Mode), and `warming`
- Signing in with GitHub Copilot, Google, xAI and other accounts. Signing in with Claude Pro or Max is left out on purpose. A key from Anthropic works.
- Bedrock, Azure, Vertex and other clouds
- The terminal beside the chat, automations, remote machines, and a server for the web app, the desktop app, editors and scripts
- Pictures drawn in the terminal, and sounds
- Plugins for the screen, rules set by an organisation, and OpenCode's commands `serve` and `acp`

## Where your data is

| What | Where |
|---|---|
| Sessions, keys, sign-ins, pictures you gave, earlier prompts, long outputs of commands, snapshots of your files for undo, new worktrees, a log, and what you chose in ocb | `~/.local/share/ocb`, or `$XDG_DATA_HOME/ocb` |
| Settings, which ocb only reads, but for `ocb mcp add`, `ocb plugin add` and `ocb plugin remove` | `~/.config/opencode`, and `opencode.json` and `.opencode` in a project |

ocb keeps its sessions apart from OpenCode's. To remove everything ocb knows, delete its folder. ocb has no accounts of its own and sends no usage data. Besides your provider and the servers and plugins you set up, it asks [models.dev](https://models.dev) for the list of models, and what a model looks up goes to the pages and the search service it uses. Your OpenCode sessions in `~/.local/share/opencode` are only read.
