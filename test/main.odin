// Plays the cartridge in the VCS Emulator beside the real game's rules (../jetlag/src/game) and compares the two after
// every step: the board, the tail, the score, the money, the bank and the bombs, and every pixel of the board's screen.
// play RUNS SEED [folder for pictures]
package main

import "core:fmt"
import "core:math/rand"
import "core:os"
import "core:strconv"
import "core:strings"
import "jetlag:game"
import "vcs:vcs"

c: vcs.Console
g: game.Game
names: map[string]int
folder: string
frames_bad, steps, screens, bombs_used, banked, coins: int
low_sp: u8 = 255
charms: [game.Charm]int
column_count: [40]int
ends: [2]int // crashes into a wall, into a block

at :: proc(name: string, i := 0) -> int {return int(c.riot.ram[names[name] - 0x80 + i])}
decimal :: proc(name: string, i := 0) -> int {b := at(name, i); return b >> 4 * 10 + b & 15}
number :: proc(name: string) -> int {return decimal(name) + 100 * decimal(name, 1) + 10000 * decimal(name, 2)}

frame :: proc(stick: vcs.Joystick = {}) {
	c.input.joy[0] = stick
	// Stops near the end of overscan: the stick has been read, the step taken, and the picture in c.picture shows the
	// board as it was between the two.
	start := c.frames
	for c.frames == start || c.tia.since_frame < 257 {
		vcs.run_lines(&c, 1)
		if c.frames > 2 {low_sp = min(low_sp, c.cpu.sp)}
		if c.cpu.jammed {fail("the processor stopped")}
	}
	c.audio_count = 0
	if c.frames > 3 && c.frame_lines != 262 {
		frames_bad += 1
		if frames_bad < 10 {fmt.println("frame", c.frames, "has", c.frame_lines, "lines, mode", at("mode"))}
	}
}

fail :: proc(what: ..any) {
	fmt.println(..what)
	picture("wrong")
	os.exit(1)
}

picture :: proc(name: string) {
	if folder == "" {return}
	c.frame = c.picture
	pixels: [vcs.VIEW_MAX * vcs.WIDTH]u32
	h := vcs.render(&c, pixels[:], .NTSC)
	file: [dynamic]u8
	append(&file, fmt.tprintf("P6 %d %d 255\n", vcs.WIDTH, h))
	for p in pixels[:h * vcs.WIDTH] {append(&file, u8(p), u8(p >> 8), u8(p >> 16))}
	_ = os.write_entire_file(fmt.tprintf("%s/%s.ppm", folder, name), file[:])
}

// The picture was drawn before this frame's step, so it is compared with the state as it was then.
first_line: int

check_screen :: proc(board: [30]int, tail: [6]int) {
	if first_line == 0 { // the first line with the left wall is the second of row 1
		for l in 40 ..< 100 {
			if int(c.picture[l][0]) == names["WALL"] && int(c.picture[l][159]) == names["WALL"] {
				first_line = l - 1
				break
			}
		}
		fmt.println("the board starts on line", first_line)
	}
	// the colours are looked up once, not for every pixel
	wall, tail_color, head := names["WALL"], names["TAIL_COLOR"], names["HEAD"]
	colors := c.cart.rom[names["COLORS"] - 0xF000:]
	for y in ([2]int{first_line - 1, first_line + 29 * 6}) {
		for v in c.picture[y] {if v != 0 {fail("SCREEN WRONG after step", steps, "beside the board, line", y)}}
	}
	for r in 1 ..< 30 {
		charm, col := board[r] >> 6, board[r] & 63
		jet, jet_color := -1, 0
		if r >= 2 && r <= 7 {jet, jet_color = tail[7 - r], tail_color if r < 7 else head}
		for l in 0 ..< 6 {
			y := first_line + (r - 1) * 6 + l
			charm_color := int(colors[l * 4 + charm])
			for cell in 0 ..< 40 {
				want := charm_color if charm != 0 && cell == col else 0
				if cell == 0 || cell == 39 {want = wall if l > 0 else 0}
				if cell == jet {want = jet_color}
				if l == 0 && cell < 2 {want = 0} // HMOVE blanks it
				for x in cell * 4 ..< cell * 4 + 4 {
					if int(c.picture[y][x]) != want {
						fail("SCREEN WRONG after step", steps, "row", r, "line", l, "clock", x, "is", c.picture[y][x], "not", want, "tail", tail)
					}
				}
			}
		}
	}
	screens += 1
}

check :: proc() {
	ok := at("score") >= 0 && number("score") == g.score && number("high") == g.high && decimal("money") == g.money && number("bank") == g.bank
	ok &&= at("bombs") == g.bombs && decimal("run") == g.run && i8(at("dir")) == g.direction
	ok &&= decimal("points") * 100 + decimal("points", 1) == g.run * (g.run + 1) / 2 || !g.in_play
	ok &&= at("mode") == (1 if g.in_play else 2) && (g.in_play || decimal("kept") == g.kept)
	for r in 0 ..< 30 {ok &&= at("board", r) >> 6 == int(g.charms[r]) && (g.charms[r] == .None || at("board", r) & 63 == int(g.columns[r]))}
	for i in 0 ..< 6 {ok &&= at("tail", i) == int(g.tail[i])}
	if !ok {
		fail("DIFFERENT after step", steps, "score", number("score"), g.score, "high", number("high"), g.high, "money", decimal("money"), g.money,
			"bank", number("bank"), g.bank, "bombs", at("bombs"), g.bombs, "run", decimal("run"), g.run, "mode", at("mode"), g.in_play, "tail", c.riot.ram[30:36], g.tail)
	}
}

// How many rows a jet going `dir` from here gets before it hits something, turning once after `n` rows; more if it
// gets a coin or a bank on the way to a safe place.
reach :: proc(dir, n: int) -> int {
	x, d, prize := int(g.tail[0]), dir, 0
	for i in 1 ..= 22 {
		if i == n + 1 {d = -d}
		x += d
		if x <= 0 || x >= 39 {return i}
		if r := 7 + i; r < 30 && int(g.columns[r]) == x {
			if g.charms[r] == .Block {return i}
			if g.charms[r] != .None {prize = 20 if g.charms[r] == .Coin else 40}
		}
	}
	return 40 + prize
}

choose :: proc() -> int {
	best, pick := -1, 0
	for d in ([2]int{int(g.direction), -int(g.direction)}) {
		for n in 1 ..= 20 {
			if v := reach(d, n); v > best {best, pick = v, d}
		}
	}
	return pick
}

snapshot :: proc() -> (board: [30]int, tail: [6]int) {
	for &b, i in board {b = at("board", i)}
	for &t, i in tail {t = at("tail", i)}
	return
}

// One run. `skill` is the chance that a step is steered well and not at random; after 200 steps it all is random, so
// that every run ends.
play :: proc(skill: f32, index: int) {
	for _ in 0 ..< rand.int_max(40) {frame()}
	frame({.Fire})
	if at("mode") != 1 {fail("the button did not start a run; mode", at("mode"))}
	high, bank := g.high, g.bank
	game.reset(&g)
	g.in_play, g.high, g.bank, g.bombs = true, high, bank, names["BOMBS"]
	check()
	began := steps
	stick: vcs.Joystick
	fired := true
	for g.in_play {
		if rand.float32() < 0.4 { // decide on any frame, not only on a step
			d := choose() if rand.float32() < skill && steps - began < 200 else rand.choice([]int{-1, 1, 0})
			stick = {.Right} if d == 1 else {.Left} if d == -1 else {}
		}
		send := stick
		fire := rand.float32() < 0.004 || (reach(int(g.direction), 40) < 2 && rand.float32() < 0.05)
		if fire {send += {.Fire}}
		board, tail := snapshot()
		if .Right in send {game.turn(&g, 1)} else if .Left in send {game.turn(&g, -1)}
		if fire && !fired {
			// the cartridge reads the button before the stick; they do not touch each other
			had := g.bombs
			game.use_bomb(&g)
			bombs_used += had - g.bombs
			if had != g.bombs { // the picture drawn this frame already shows the coins
				for &b in board {if b >> 6 == 1 {b ~= 0xC0}}
			}
		}
		fired = fire
		last := at("timer")
		frame(send)
		if last == 1 {
			money := g.money
			bank_before := g.bank
			row := at("board", 29)
			game.step(&g)
			steps += 1
			g.charms[29], g.columns[29] = game.Charm(row >> 6), i8(row & 63) // the new row is the cartridge's own
			charms[g.charms[29]] += 1
			column_count[row & 63] += 1
			if g.money > money {coins += 1}
			if g.in_play && g.bank > bank_before {banked += 1}
		}
		check()
		check_screen(board, tail)
		if folder != "" && index == 0 && (steps - began == 45 || steps - began == 90) && last == 1 {picture(fmt.tprintf("play%d", steps - began))}
	}
	ends[0 if g.tail[0] <= 0 || g.tail[0] >= 39 else 1] += 1
	if index == 0 {picture("crash")}
	for _ in 0 ..< 90 {frame()}
	if at("mode") != 3 {fail("no results after a crash")}
	if number("score") != g.score || number("high") != g.high || number("bank") != g.bank {fail("the results are not the run's")}
	if index == 0 {picture("results")}
}

main :: proc() {
	runs := strconv.parse_int(os.args[1]) or_else 10
	rand.reset(u64(strconv.parse_int(os.args[2]) or_else 1))
	if len(os.args) > 3 {folder = os.args[3]}
	text, _ := os.read_entire_file("build/names.txt", context.allocator)
	for line in strings.split_lines(string(text)) {
		if parts := strings.fields(line); len(parts) == 2 {names[parts[0]] = strconv.parse_int(parts[1]) or_else 0}
	}
	rom, err := os.read_entire_file("build/jetlag.a26", context.allocator)
	if err != nil || !vcs.cart_load(&c.cart, rom) {fail("no cartridge")}
	vcs.palette_init()
	vcs.power_on(&c)
	g = game.new_game(1)
	for _ in 0 ..< 60 {frame()}
	picture("title")
	if at("mode") != 0 {fail("no title")}
	for i in 0 ..< runs {play(0.97 if i % 4 != 3 else 0.5, i)}
	// Reset in the middle of a run
	frame({.Fire})
	for _ in 0 ..< 30 {frame()}
	c.input.switches = {.Reset}
	frame()
	c.input.switches = {}
	if at("mode") != 1 || number("score") != 0 || at("tail") != 19 {fail("Reset did not start over")}
	// The caps, which no run gets near: a full purse and a full score.
	poke :: proc(name: string, v: ..u8) {for b, i in v {c.riot.ram[names[name] - 0x80 + i] = b}}
	for r in 8 ..< 30 {c.riot.ram[r] = 0x80 | u8(19 + r - 7)} // coins all along the way right
	poke("money", 0x98)
	for _ in 0 ..< 18 {frame()}
	if at("money") != 0x99 {fail("money past 99:", at("money"))}
	poke("score", 0x98, 0x99, 0x09)
	for _ in 0 ..< 12 {frame()}
	frame({.Left})
	if number("score") != 99999 || number("high") != 99999 {fail("score past 99999:", number("score"), number("high"))}
	for _ in 0 ..< 200 {frame()}
	fmt.println(runs, "runs,", steps, "steps and", screens, "screens agree; best", g.high, "bank", g.bank, "; coins", coins, "banks", banked, "bombs", bombs_used, "; hit walls", ends[0], "blocks", ends[1])
	fmt.println("  charms", charms, "; board", c.cart.mapper)
	fmt.println("  columns", column_count)
	fmt.printfln("  frames not 262 lines: %d; the stack went down to $%02X ($F7 is as low as it may go)", frames_bad, int(low_sp) + 1)
	os.exit(1 if frames_bad > 0 || low_sp < 0xF6 else 0)
}
