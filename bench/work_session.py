"""The scripted work session of bench/compare.sh --sessions: its project, its prompts, and what the made-up model says and calls.

A prompt starts with a tag such as [turn 3], and that of a subagent with one such as [job 0-a]. By these
bench/fake_provider.py knows which replies come next, also when several subagents ask at once."""
import json, os, subprocess
FILES = 12
def lines(f, n=3000):
    return [f"export function step{f}_{i}(input: number, scale = {i % 97}): number {{ return input * scale + {i * 7 % 1013} }} // part {i // 50}" for i in range(n)]
def project(p):
    os.makedirs(p + "/src/small")
    for f in range(FILES): open(f"{p}/src/big{f}.ts", "w").write("\n".join(lines(f)) + "\n")
    for n in range(300): open(f"{p}/src/small/file{n}.ts", "w").write(f"export const value{n} = {n} // needle{n % 30}\n" * 20)
    git = ["env", "-i", "PATH=/usr/bin:/bin", "HOME=" + p, "git", "-C", p, "-c", "user.name=bench", "-c", "user.email=bench@localhost"]
    for a in (["init", "-q"], ["add", "."], ["commit", "-qm", "start"]): subprocess.run(git + a, check=True)
SECTION = """## Part {n}: what was changed

The **step functions** were unrolled so that `scale` is read *once*. That matters because the table holds many entries — 漢字 and émoji included.

- Buckets hold the entries that landed together
- A `load factor` near 0.75 triggers a resize
- Collisions are resolved by [chaining](https://example.com/chaining) or probing

| Operation | Average | Worst |
|---|---|---|
| get | O(1) | O(n) |
| `set` | O(1) | O(n) |

```ts
class HashMap<V> {{
  private buckets: [string, V][][] = Array.from({{ length: 16 }}, () => [])
  get(key: string): V | undefined {{
    return this.buckets[hash(key) % 16].find(([k]) => k === key)?.[1]
  }}
}}
```

"""
def text(n, end): return "".join(SECTION.format(n=i + 1) for i in range(n)) + end
class Build:
    def __init__(self): self.n = 0; self.at = [0] * FILES; self.calls = {}
    def call(self, name, **a): self.n += 1; return {"id": f"call_{self.n}", "name": name, "args": json.dumps(a, ensure_ascii=False)}
    def read(self, f, at=1, n=2000): return self.call("read", path=f"src/big{f}.ts", offset=at, limit=n)
    def edit(self, f, k=15):
        """Rewrites k lines that no edit has touched yet."""
        i = self.at[f]; self.at[f] += k + 5; old = lines(f)[i:i + k]
        return self.call("edit", path=f"src/big{f}.ts", oldString="\n".join(old), newString="\n".join(l.replace("input * scale", f"Math.max(input, 0) * scale") for l in old))
    def shell(self, n): return self.call("shell", command=f"awk 'BEGIN{{for(i=0;i<{n};i++)print \"ok \" i \" - test number \" i \" of the suite passes\"}}'")
    def grep(self, p): return self.call("grep", pattern=p, path="src")
    def glob(self): return self.call("glob", pattern="src/small/*.ts")
    def write(self, i, n=300): return self.call("write", path=f"src/new{i}.ts", content="\n".join(lines(20 + i, n)) + "\n")
    def agent(self, job): return self.call("subagent", agent="general", description=f"look into {job}", prompt=f"[job {job}] Read the files and report what they do.")
def session(rounds):
    """Each round is one prompt after another: look, change, hand on, finish. Returns the scripts by tag and the prompts."""
    b, out, prompts = Build(), {}, []
    def turn(steps, prompt): k = f"turn {len(prompts) + 1}"; out[k] = steps; prompts.append((f"[{k}] {prompt}", sum(len(s.get("calls", [])) for s in steps)))
    for r in range(rounds):
        f = [(r * 4 + i) % FILES for i in range(4)]; end = lambda: f"End of turn {len(prompts) + 1}."
        turn([{"reasoning": "I should look first. " * 30, "text": "I look at the code first.", "calls": [b.grep(f"needle{r % 30}"), b.glob()]},
              *({"text": "Next file.", "calls": [b.read(x, 1 + 400 * (r % 5), 400)]} for x in f), {"calls": [b.shell(300)]}, {"text": text(3, end())}], "Find out how the steps work")
        turn([*({"reasoning": "Now this one. " * 20, "text": f"Changing big{x}.", "calls": [b.edit(x)]} for x in f + f), {"calls": [b.shell(3000)]}, {"calls": [b.edit(f[0], 40)]}, {"calls": [b.shell(500)]}, {"text": text(4, end())}], "Unroll them and run the tests")
        if r % 2 == 0:
            jobs = [f"{r}-{j}" for j in "abc"]
            for j, x in zip(jobs, f): out["job " + j] = [{"text": "Reading.", "calls": [b.read(x, 1 + 300 * i, 300)]} for i in range(3)] + [{"calls": [b.shell(400)]}, {"text": text(1, f"Job {j} is done.")}]
            turn([{"text": "Three helpers.", "calls": [b.agent(j) for j in jobs]}, {"text": text(1, end())}], "Let helpers look at the rest")
        turn([{"calls": [b.write(r)]}, {"calls": [b.edit(f[1])]}, {"calls": [b.shell(2000)]}, {"calls": [b.read(f[2], 1200, 300)]}, {"text": text(8, end())}], "Write the new module and explain all of it")
    return out, prompts
