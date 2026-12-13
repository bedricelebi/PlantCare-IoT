"""CLI access without echoing private response bodies or credentials."""
import json
import os
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parents[1]
CLI = ROOT / "node_modules" / "supabase" / "dist" / "supabase.js"
PROJECT = "aejwolodpbdzzxczgydp"


def run_cli(*arguments):
    result = subprocess.run(["node", str(CLI), *arguments, "--output-format", "json"],
                            cwd=ROOT, capture_output=True, text=True, encoding="utf-8", timeout=90)
    if result.returncode:
        # Never echo stdout/stderr: a secret-returning query may include credentials.
        raise RuntimeError(f"Supabase CLI request failed (exit {result.returncode}); private output suppressed")
    try:
        return json.loads(result.stdout)
    except ValueError as error:
        raise RuntimeError("Supabase CLI returned an unexpected format; output suppressed") from error


def read_query(file):
    return run_cli("db", "query", "--remote=" + PROJECT, "--read-only", "--file", str(file))["rows"]


def api_keys():
    """Retrieve into process memory only; never print/persist administrative keys."""
    return run_cli("projects", "api-keys", "--remote=" + PROJECT, "--reveal")["keys"]


def private_write(path, text):
    """Create restricted storage before writing any credentials."""
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.touch(exist_ok=True)
    if os.name == "nt":
        identity = subprocess.run(["whoami"], capture_output=True, text=True, check=True).stdout.strip()
        subprocess.run(["icacls", str(path), "/inheritance:r", "/grant:r", identity + ":F"],
                       capture_output=True, check=True)
    else:
        path.chmod(0o600)
    path.write_text(text, encoding="utf-8")


if __name__ == "__main__":
    rows = read_query(ROOT / "supabase/audit_live.sql")
    audit = rows[0]["plantcare_audit"]
    if isinstance(audit, str):
        audit = json.loads(audit)
    output = ROOT / "build/integration/live-audit.json"
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(json.dumps(audit, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"project":PROJECT,"tables":audit["tables"],"functions":audit["functions"],
        "triggers":audit["triggers"],"devices":audit["devices"],"registered_users":audit["registered_users"],
        "settings":audit["settings"],"row_counts":audit["row_counts"],"publication":audit["publication"]}, indent=2))
