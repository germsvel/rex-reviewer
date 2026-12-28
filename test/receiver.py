"""Disposable terminal for testing reviewer pastes. Never executes input."""
import sys
import termios
import tty


def report(state):
    print(f"\033]7501;state={state}:app=review-probe\033\\", end="", flush=True)


if __name__ == "__main__":
    fd = sys.stdin.fileno()
    saved = termios.tcgetattr(fd)
    try:
        tty.setraw(fd)
        print("\033[?2004hReview receiver: w work, i idle, b block, q quit", end="\r\n")
        report("idle")
        while True:
            key = sys.stdin.buffer.read(1)
            if key in (b"", b"q", b"\x03"):
                break
            if key == b"\x1b" and sys.stdin.buffer.read(5) == b"[200~":
                data = bytearray()
                while not data.endswith(b"\x1b[201~"):
                    byte = sys.stdin.buffer.read(1)
                    if not byte:
                        sys.exit()
                    data.extend(byte)
                print("Paste:", repr(bytes(data[:-6])), end="\r\n", flush=True)
            elif key in (b"w", b"i", b"b"):
                report({b"w": "working", b"i": "idle", b"b": "blocked:kind=permission"}[key])
            else:
                print("Extra key:", repr(key), end="\r\n", flush=True)
    finally:
        report("clear")
        print("\033[?2004l", end="", flush=True)
        termios.tcsetattr(fd, termios.TCSADRAIN, saved)
