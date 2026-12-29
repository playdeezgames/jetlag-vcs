# JetLag for the VCS

[JetLag](https://github.com/playdeezgames/jetlag) on an Atari 2600: steer a jet between the blocks, grab coins, and bank them before you crash. Made to run in the [VCS Emulator](https://github.com/playdeezgames/vcs-emulator). Also played on an Atari Flashback AR3080 (December 28, 2026); not tried on an original 2600.

- **Joystick:** left and right turn. The button starts a run, and in a run it drops a bomb, which turns every block on the screen into a coin. Reset starts over.
- **On screen:** the score, the coins you carry and the bombs you have left.
- **Rules:** those of the original: a turn scores 1 + 2 + ... + the steps since the last one, new rows are 90 blocks to 9 coins to 1 bank, a bank keeps all your coins and a crash half.

## Build

Needs the `vcs-emulator` and `jetlag` repos next to this one.

- `tools/build.py` makes `build/jetlag.a26`: a plain 4K cartridge, just over half full, with no extra RAM.
- `tools/test.sh [picture folder]` plays it in the emulator beside the real game's rules, four games side by side. After every frame it compares the board, the tail, the score, the money, the bank and the bombs, and every pixel of the board, and checks that the frame is 262 lines. `RUNS=n` sets the runs in each.
- `tools/pages.sh` builds `docs/`, a page with the emulator and the cartridge already in it.

## How it works

- The board is 40 playfield blocks wide and 29 rows of 6 lines high. A row holds at most one charm, so it has the playfield, and its colour, to itself. One write a line at cycle 48 covers all three playfield registers.
- The jet and its tail are one sprite, moved a column a row with HMOVE. HMOVE blanks the left edge for a line, so the right wall leaves out the same line and both look like bricks.
- `tools/fills.txt` holds the blank lines under the title and results. If either changes height, adjust it until the test finds no frame that is not 262 lines.

## Different from the original

- No shop and no online scores: every run starts with three bombs. The high score and the bank last until the power goes off (the web page saves the whole machine, so there they last).
- Scores stop at 99,999 and coins at 99.
