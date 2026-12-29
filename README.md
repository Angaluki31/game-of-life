# game-of-life

Conway's Game of Life in the terminal, written in Bash. It stores the world as a sparse set of live cells, redraws only the cells that changed, and detects when a pattern repeats.

## Rules

- A live cell with 2 or 3 live neighbours survives; otherwise it dies
- A dead cell with exactly 3 live neighbours is born

## Usage 

```bash
bash life.sh                                # random start, fits your terminal
bash life.sh -p gun                         # built-in pattern (glider gun)
bash life.sh -f my.cells                    # load a pattern file
bash life.sh -q -p glider -w 20 -h 20       # no display: find the period
```

| Option | Meaning |
|--------|---------|
| `-p NAME` | Built-in pattern; glider, blinker, toad, beacon, pulsar, lwss, rpentomino, acorn, gun |
| `-f FILE` | Load a pattern file (`0` alive, `.` dead, `!` comment) |
| `-r PCT` | Random fill with PCT percent alive |
| `-w N` `-h N` | Grid size |
| `-s MS` | Delay between generations |
| `-e` | Dead edges instead of a wrapped world |
| `-a` | ASCII characters |
| `-g N` | Stop after N generations |
| `-q` | Headless run: report extinction, a still life or the repeat period |


Keys: `space` pause, `n` step, `+`/`-` speed, `r` random, `c` clear, `p` next pattern, `s` save, `q` quit.

## How it works

- **Sparse world:** only live cells are stored (`"x,y"` keys), so a generation costs time proportional to the number of live cells
- **Neighbour counting:** every live cell adds 1 to each of its 8 neighbours' counters
- **Delta rendering:** only cells that were born or died are redrawn
- **Repeat detection:** the world's hash is the sum of per-cell hashes, updated incrementally; a repeated hash and population mean the pattern is in a cycle

## Requirements

Bash 4.2 or newer (Git Bash on Windows) and a terminal at least 40 columns wide

## Author 

Eng. Brian Angaluki