# Changing ocb

Issues and pull requests are welcome. Nobody promises to answer, to fix or to merge anything. For a large change, open an issue first, so that you don't work for nothing.

## Build and check

[README.md](README.md#build-from-source) says how to get Blood 0.0.25 and how to build. Then:

```sh
blood pkg fetch      # once
blood check          # types, and what each function may use
blood test           # the tests inside the code
blood lint           # must end without an error; advice is only advice
```

After a change to `host/host.mjs`, run `host/pack.sh`, which puts it into the program.

`blood guide` explains the language, and [AGENTS.md](AGENTS.md) says what each check covers.

## Test the whole app

Each script makes a temporary home and talks to stand-ins on your own computer. None of them reaches a real provider, reads your settings or needs a key.

For a quick check on Linux x86_64 or macOS, build ocb and run `bench/engine_test.sh ./ocb --smoke` with Bash and Python 3. It checks replies, file edits, shell commands, permission denials and resuming a session against two local provider APIs.

The full tests need a Mac, `tmux` and `python3`. The one for plugins also wants Bun and Node, and leaves out what you don't have.

```sh
blood build --lto full -o ocb
bench/screen_test.sh ./ocb
bench/engine_test.sh ./ocb
```

The others are `long_chat_test.sh`, `settings_test.sh`, `theme_tab_test.sh`, `attach_test.sh`, `agents_test.sh`, `mcp_test.sh`, `plugins_test.sh`, `logins_test.sh`, `access_test.sh`, `turn_test.sh`, `history_test.sh`, `models_test.sh`, `commands_test.sh`, `typing_test.sh`, `reading_test.sh`, `suspend_test.sh`, `together_test.sh` and `joined_test.sh`. Run three at a time at most. Each ends with a line such as `passed=37 failed=0`.

If you have OpenCode, `bench/original_test.sh ./ocb ~/.opencode/bin/opencode` tries the screen with a copy of the real server.

## What a pull request needs

- **One thing**, and why it is needed.
- **What OpenCode does.** ocb follows OpenCode 2.6.6 in names, keys, words and defaults. Where you do something else, say why.
- **A test** that fails without the change.
- `blood check`, `blood test` and `blood lint` pass, and so do the scripts for the part you changed. Say which ones you ran.
- **Nothing private.** Look through recordings, logs and pictures for names, paths, keys and session IDs, and put made-up ones in their place.
- **Nothing that costs when it is not used.** ocb is meant to stay small: little memory, and next to no work while it waits.
- If you take text or code from somewhere, its licence has to allow that. Add it to [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

Some things stay as they are: `blood` is the theme until a person picks another one, and signing in with Claude Pro or Max, or under an app ID that is registered to OpenCode, stays out.

What you send in is under the [MIT licence](LICENSE), like the rest.
