#!/usr/bin/env python3
"""Run volvelle-cli under a pty with a faithful mini-terminal: tracks the
cursor (CUP-aware), replies to ESC[6n with the CURRENT cursor position
like a real terminal does. Sizes come from PTY_ROWS/PTY_COLS; the CLI
path and the file argument from VOLVELLE_CLI and PTY_ARG."""
import os, pty, select, sys, time, fcntl, termios, struct

rows = int(os.environ.get("PTY_ROWS", "24"))
cols = int(os.environ.get("PTY_COLS", "80"))
cli = os.environ.get("VOLVELLE_CLI",
    os.path.expanduser("~/Projects/volvelle/platform/macos/build/bin/volvelle-cli"))
rom = sys.argv[1] if len(sys.argv) > 1 else "rom/edit.rom"
arg = sys.argv[2] if len(sys.argv) > 2 else os.environ.get("PTY_ARG", "/tmp/con-live/hello.txt")

pid, fd = pty.fork()
if pid == 0:
    os.execv(cli, ["volvelle-cli", rom, arg])
fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack("HHHH", rows, cols, 0, 0))

def term_cursor_pos(all_bytes):
    """replay the whole output stream; return the final cursor position"""
    d = all_bytes.decode("latin1")
    r, c = 1, 1
    i = 0
    while i < len(d):
        if d[i] == "\x1b" and d[i:i+2] == "\x1b[":
            j = i + 2
            params = ""
            while j < len(d) and (d[j].isdigit() or d[j] == ";"):
                params += d[j]; j += 1
            print('SEQ:', repr(d[i:j+1]), 'params=', params, 'next=', d[j] if j < len(d) else None, file=sys.stderr)
            if j < len(d) and d[j] == "H":
                parts = params.split(";")
                rr = int(parts[0]) if parts[0] else 1
                cc = int(parts[1]) if len(parts) > 1 and parts[1] else 1
                r = min(max(rr, 1), rows)
                c = min(max(cc, 1), cols)
                i = j + 1; continue
            i = j if j > i else i + 1; continue
        i += 1
    print('PARSE DEBUG: r=', r, 'c=', c, 'rows=', rows, file=sys.stderr)
    return r, c

out = bytearray()
replied = False
deadline = time.time() + 8
while time.time() < deadline:
    r, _, _ = select.select([fd], [], [], 0.3)
    if not r:
        if not replied and b"\x1b[6n" in out:
            # the terminal answers based on the cursor state at the moment
            # it processed the 6n — replay only up to and including it
            q = out.find(b"\x1b[6n") + 4
            cr, cc = term_cursor_pos(out[:q])
            print("REPLY-TIME prefix:", repr(bytes(out[:70]).decode("latin1")), file=sys.stderr)
            print("REPLIED:", cr, cc, file=sys.stderr)
            os.write(fd, f"\x1b[{cr};{cc}R".encode())
            replied = True
        continue
    try:
        data = os.read(fd, 65536)
    except OSError:
        break
    if not data:
        break
    out.extend(data)

os.close(fd)
try: os.waitpid(pid, 0)
except ChildProcessError: pass

s = out.decode("latin1")
import re
pretty = re.sub(r"\x1b\[([0-9;?]*)([a-zA-Z])", lambda m: f"<CSI{m.group(1)}{m.group(2)}>", s)
print(pretty[:6000])
print("=== total bytes:", len(out), "| CRLF count:", s.count("\r\n"), "| 2J count:", s.count("\x1b[2J"))
