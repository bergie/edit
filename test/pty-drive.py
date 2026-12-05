#!/usr/bin/env python3
"""Drive volvelle-cli through a pty: boot, DSR reply, keys, capture the
final screen state by simulating a minimal ANSI terminal."""
import os, pty, select, sys, time, fcntl, termios, struct

rows, cols = 24, 80
rom = sys.argv[1] if len(sys.argv) > 1 else "/Users/bergie/Projects/edit/rom/edit.rom"
arg = sys.argv[2] if len(sys.argv) > 2 else "/tmp/con-live/hello.txt"
cli = os.environ.get("VOLVELLE_CLI",
    os.path.expanduser("~/Projects/volvelle/platform/macos/build/bin/volvelle-cli"))

pid, fd = pty.fork()
if pid == 0:
    os.execv(cli, ["volvelle-cli", rom, arg])

fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack("HHHH", rows, cols, 0, 0))

# a tiny terminal emulator: track cursor, apply SGR-independent text
screen = [[" "] * cols for _ in range(rows)]
cx = cy = 0
def feed(s):
    global cx, cy
    i = 0
    while i < len(s):
        c = s[i]
        if c == "\x1b":
            if s[i:i+3] == "\x1b[2J":
                for y in range(rows): screen[y] = [" "] * cols
                i += 3; continue
            if s[i:i+3] == "\x1b[H":
                cx = cy = 0; i += 3; continue
            m = ""
            j = i + 2
            while j < len(s) and s[j].isdigit(): m += s[j]; j += 1
            if j < len(s):
                code = s[j]
                if code == "m":
                    i = j + 1; continue
                if code == "K":
                    for x in range(cx, cols): screen[cy][x] = " "
                elif code == "H" and m:
                    parts = m.split(";")
                    cy = int(parts[0]) - 1 if parts[0] else 0
                    cx = int(parts[1]) - 1 if len(parts) > 1 and parts[1] else 0
                j += 1
            i = j; continue
        if c == "\r": cx = 0; i += 1; continue
        if c == "\n": cy = min(cy + 1, rows - 1); i += 1; continue
        if 32 <= ord(c) < 127 and cy < rows and cx < cols:
            screen[cy][cx] = c; cx += 1
        i += 1

out = bytearray()
def pump(dur):
    global out
    end = time.time() + dur
    while time.time() < end:
        r, _, _ = select.select([fd], [], [], 0.1)
        if not r: continue
        try: data = os.read(fd, 65536)
        except OSError: return False
        if not data: return False
        out.extend(data)
        feed(data.decode("latin1"))
    return True

replied = False
pump(1.5)
if b"\x1b[6n" in out and not replied:
    os.write(fd, f"\x1b[{rows};{cols}R".encode())
    replied = True
pump(1.0)
print("=== after boot ===")
for y in range(6): print("|" + "".join(screen[y]).rstrip())

# keys: j down, k up, l right, h left, G-ish? just hjkl + arrows
for keys in ["j", "j", "k", "l", "l", "h", "\x1b[B", "\x1b[A"]:
    os.write(fd, keys.encode())
    pump(0.6)
print("=== after hjkl + arrows ===")
for y in range(6): print("|" + "".join(screen[y]).rstrip())

# insert mode typing
os.write(fd, b"iXYZ")
pump(0.8)
os.write(fd, b"\x1b\x1b")  # ESC + a filler byte so the lone ESC emits
pump(0.8)
os.write(fd, b"j")
pump(0.8)
print("=== after iXYZ ESC ===")
for y in range(6): print("|" + "".join(screen[y]).rstrip())

print("=== after j in normal ===")
for y in range(8): print("|" + "".join(screen[y]).rstrip())

os.write(fd, b"q")  # probably unmapped; then quit via EOF
os.write(fd, b"\x03") if False else None
os.close(fd)
try: os.waitpid(pid, 0)
except ChildProcessError: pass
print("=== total bytes:", len(out))
