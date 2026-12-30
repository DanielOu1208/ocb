# Benchmarks

Measured on 29 December 2026 on a MacBook Pro (M4 Pro, 24 GB, macOS 27.0), with ocb 0.1.0 and OpenCode 2.7.0 as it comes out of the box:

| | ocb | OpenCode | |
|---|---|---|---|
| Memory at rest, after a work session of 118 tool calls | 4.8 MB | 449 MB | 94× less |
| Memory at the busiest moment of that session | 20 MB | 553 MB | 27× less |
| Processor time for that session | 12 s | 47 s | 3.9× less |
| Time that session took | 192 s | 188 s | the same, or a little longer |
| Opening it, until it takes typing | 10 ms | 126 ms | 12× faster |
| The same, when OpenCode's background server is not running | 9 ms | 266 ms | 30× faster |
| Memory on the home screen | 2.4 MB | 291 MB | 123× less |
| The program on disk | 9 MB | 227 MB | 25× smaller |

What to know about these numbers:

- **ocb does not make a model answer sooner.** The model sets the pace, and here it was a made-up one that plays a script. No real provider was asked.
- **ocb does less than OpenCode.** Some of the difference is what is missing.
- Memory is what macOS calls the footprint, of all processes of each app together. OpenCode is two, its screen and its background server, and a second window shares that server. Every window of ocb is a whole app.
- The work session is the median of three, and the rest the median of five runs. The processor time counts every program that the apps start.
- All of this is from one Mac, with a few everyday apps open. ocb has no background server, so its two opening times are the same thing measured twice.

To make your own, on a quiet Mac with tmux and OpenCode installed: `bench/compare.sh ./ocb ~/.opencode/bin/opencode 5 --sessions 3`. That takes about 35 minutes.
