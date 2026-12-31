"""Optional desktop confirmation for Bash hooks on macOS and Linux."""
import json
import math
import sys
import time
import unicodedata
from pathlib import Path


CONFIG = json.loads(Path(__file__).with_suffix(".json").read_text(encoding="utf-8"))


def request(agent, kind, call):
    if agent == "Grok Build":
        event, tool, args = call["hookEventName"], call["toolName"], call["toolInput"]
    else:
        event, tool, args = call["hook_event_name"], call["tool_name"], call["tool_input"]
    folder = call["cwd"]
    if event != "PreToolUse" or not folder.strip() or "\n" in folder or "\r" in folder:
        return None
    action = CONFIG["actions"][kind]
    if kind == "edit":
        if tool == "ApplyPatch":
            content = args["input"]
        elif tool == "apply_patch":
            content = args["command"]
        elif tool in ("Create", "Edit", "MultiEdit", "Write", "NotebookEdit"):
            path = args.get("file_path") or args.get("notebook_path") or args["path"]
            if not path.strip():
                return None
            content = path + "\n\n" + json.dumps(args, indent=2, ensure_ascii=False)
        else:
            return None
    elif tool in (("Execute",) if agent == "Droid" else ("Bash", "PowerShell")):
        content = args["command"]
    else:
        return None
    if not content.strip():
        return None
    text = f"{action}\n\nFolder: {folder}\n\n{tool}:\n{content}"
    if any(c not in "\t\n\r" and (ord(c) < 32 or c == "\ufffd" or unicodedata.category(c) in ("Cf", "Cs"))
           for c in text):
        return None
    return text.replace("\r\n", "\n").replace("\r", "\n")


def show(title, text, seconds):
    import tkinter as tk
    from tkinter import ttk

    class Window(tk.Tk):
        # Tk otherwise loads profile scripts from the current directory when HOME is unset.
        def readprofile(self, baseName, className):
            pass

    root = Window()
    try:
        root.title(title)
        root.attributes("-topmost", True)
        root.minsize(510, 230)
        bar = ttk.Frame(root, padding=(12, 0, 12, 12))
        bar.pack(side="bottom", fill="x")
        frame = ttk.Frame(root, padding=12)
        frame.pack(fill="both", expand=True)
        scroll = ttk.Scrollbar(frame)
        scroll.pack(side="right", fill="y")
        height = 9 if len(text) <= 300 and text.count("\n") < 8 else 22
        box = tk.Text(frame, width=78, height=height, wrap="char", yscrollcommand=scroll.set)
        scroll.configure(command=box.yview)
        box.insert("1.0", text)
        box.configure(state="disabled")
        box.pack(fill="both", expand=True)
        if box.get("1.0", "end-1c") != text:
            return False

        approved = False

        def allow():
            nonlocal approved
            approved = time.monotonic() < deadline
            root.quit()

        deny = ttk.Button(bar, text=CONFIG["deny"], command=root.quit, default="active", width=14, padding=5)
        deny.pack(side="right")
        ttk.Button(bar, text=CONFIG["allow"], command=allow, width=14, padding=5).pack(side="right", padx=8)
        countdown = ttk.Label(bar)
        countdown.pack(side="right")
        root.protocol("WM_DELETE_WINDOW", root.quit)
        root.bind("<Escape>", lambda event: root.quit())
        deny.focus_set()
        deadline = time.monotonic() + seconds

        timer = None

        def tick():
            nonlocal timer
            remaining = math.ceil(deadline - time.monotonic())
            if remaining <= 0:
                root.quit()
                return
            countdown.configure(text=CONFIG["countdown"].format(remaining))
            timer = root.after(200, tick)

        tick()
        try:
            root.mainloop()
        finally:
            if timer is not None:
                root.after_cancel(timer)
        return approved and time.monotonic() < deadline
    finally:
        root.destroy()


if __name__ == "__main__":
    try:
        agent, kind = sys.argv[1:]
        text = request(agent, kind, json.loads(sys.stdin.buffer.read().decode("utf-8")))
        if text and show("Silverback - " + agent, text, CONFIG["seconds"]):
            print("confirmed")
    except Exception:
        # Missing Tk, a closed display or invalid input must never release the guard.
        sys.exit(1)
