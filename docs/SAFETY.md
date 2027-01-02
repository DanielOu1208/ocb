# How safe it is

Not very, so be careful where you let it work.

- **A model decides what runs.** ocb runs its commands and changes files without asking you first, as OpenCode does. Out of the box it only asks before the model reads an `.env` file, and a command can read that as well.
- **Nothing is walled off.** A command can do whatever you can do: delete files, send data somewhere, push to a repository. Rules and questions help you see what happens, but they are no wall. For that, use a virtual machine or an account of its own.
- **What the model reads goes to your provider:** your prompts, files, and what commands print. A provider on another computer that has only `http`, such as `http://192.168.1.5:8000/v1`, is used when your own settings name the address. Others in that network can then read all of it, and the key. An address like that from a project's settings is refused, whatever else the project may do.
- **A text can mislead a model.** A file, a web page or an MCP server may hold instructions that you never gave.
- **MCP servers and plugins are programs of other people.** They can do what you can do, too.
- **A project can bring settings.** They count without a question, as in OpenCode: opening a folder can start programs, load plugins and send keys where its settings say. With `{"project_question": true}` in `~/.local/share/ocb/ocb.json` ocb asks you first, and again whenever that changes.
- **Keys and tokens are kept unencrypted,** in files that only your user can read.
- **Nobody has reviewed the program for security.** Provider requests go through `/usr/bin/curl` on macOS and Linux. The signature of a ChatGPT sign-in is checked with Blood's own cryptography, which its makers call unaudited.

If you want to be asked first, put this into `~/.config/opencode/opencode.json`:

```json
{
  "permissions": [
    { "action": "shell", "resource": "*", "effect": "ask" },
    { "action": "edit", "resource": "*", "effect": "ask" }
  ]
}
```

OpenCode reads the same file, so it asks then as well. `ocb run` cannot ask anybody. It refuses what would need an answer and goes on, unless you give it `--auto`.

Found a hole? See [SECURITY.md](../SECURITY.md).
