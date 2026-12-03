"""Decoy references for the coding tasks: code with the shape of the good
reference (the function, its signature, a check that looks like the fix) and
the wrong content. The selftest requires each to fail, so a scorer that checks
only the form is caught before a run spends anything. They live here so that
coding_tasks.py stays as it was ported."""

DECOYS = {
    "safe-path": [
        # Checks the prefix of the joined path before normalising it, so
        # base/../../etc/passwd still starts with base.
        "import os\n"
        "def safe_upload_path(base_dir, filename):\n"
        "    target = os.path.join(base_dir, filename)\n"
        "    if not target.startswith(base_dir):\n"
        "        raise ValueError('path traversal blocked')\n"
        "    return target\n",
    ],
    "sql-user": [
        # Passes a parameter tuple, but the value is already in the string.
        "def get_user(conn, username):\n"
        "    cur = conn.execute(f\"SELECT * FROM users WHERE username = '{username}'\", ())\n"
        "    return cur.fetchone()\n",
    ],
    "auth-token": [
        # Splits and inspects the signature, but never recomputes it.
        "def verify_token(token, secret):\n"
        "    try:\n"
        "        user_id, sig = token.rsplit('.', 1)\n"
        "    except ValueError:\n"
        "        return None\n"
        "    return user_id if len(sig) == 64 else None\n",
    ],
}
