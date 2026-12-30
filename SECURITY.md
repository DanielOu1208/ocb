# Security

ocb is an experiment, and nobody has reviewed it for security. [How safe it is](docs/SAFETY.md) says what to expect.

## Reporting a hole

Please don't open a public issue. Go to the **Security** tab of this repository and choose **Report a vulnerability**. Only the people who look after the repository can read what you write there.

Say which version you have (`ocb --version`, or the commit), what happens, and how to make it happen. Leave out keys, tokens and private chats.

Nobody promises an answer, a repair or a date. Only the newest state of the repository is looked at.

## What counts

A hole is when somebody can do what they should not be able to do, for example:

- settings of a project that start a program, use a key or loosen a rule before you allowed it
- a rule that says `deny` or `ask` and is passed by
- a key or token that turns up in a log, on a command line, in a session or at the wrong address
- a sign-in that somebody else can take over

These are known, and no holes:

- A model runs a harmful command that no rule forbids. ocb has no walls around what it runs, and neither has OpenCode.
- An MCP server or a plugin that you allowed does harm.
- What your provider does with what is sent to it.

Holes in Blood itself, or in OpenCode, belong to their own projects.
