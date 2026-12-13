"""Offline SQL/PLpgSQL parsing and contract checks. NEVER connects to a database."""
from pathlib import Path
import hashlib
import json
from pglast import parse_sql, parse_plpgsql, ast

ROOT = Path(__file__).resolve().parent.parent
MIGRATION = ROOT / "supabase/migrations/202612130001_harden_contract.sql"
BASELINE = ROOT / "supabase_schema.sql"


def columns(tree):
    return {
        s.stmt.relation.relname: [c.colname for c in s.stmt.tableElts if isinstance(c, ast.ColumnDef)]
        for s in tree if isinstance(s.stmt, ast.CreateStmt)
    }


def main():
    sql = MIGRATION.read_text(encoding="utf-8")
    tree = parse_sql(sql)
    original = parse_sql(BASELINE.read_text(encoding="utf-8"))
    assert columns(tree) == columns(original), "Contract tables/columns changed"
    assert isinstance(tree[0].stmt, ast.TransactionStmt)
    assert tree[0].stmt.kind.name == "TRANS_STMT_BEGIN"
    assert tree[-1].stmt.kind.name == "TRANS_STMT_COMMIT"
    expected = {
        "device_heartbeat_and_get_settings": ["p_device_id", "p_device_secret", "p_payload"],
        "device_ingest_readings": ["p_device_id", "p_device_secret", "p_readings"],
        "device_ingest_events": ["p_device_id", "p_device_secret", "p_events"],
    }
    functions = {s.stmt.funcname[-1].sval: s.stmt for s in tree if isinstance(s.stmt, ast.CreateFunctionStmt)}
    available = set()
    for statement in tree:
        node = statement.stmt
        if isinstance(node, ast.CreateFunctionStmt):
            available.add(node.funcname[-1].sval)
        if isinstance(node, ast.GrantStmt) and node.objtype.name == "OBJECT_FUNCTION":
            for obj in node.objects:
                assert obj.objname[-1].sval in available, "Function privilege change precedes fresh-project function creation"
    for name, params in expected.items():
        fn = functions[name]
        assert [p.name for p in fn.parameters] == params, name
        assert [p.argType.names[-1].sval for p in fn.parameters] == ["uuid", "text", "jsonb"], name
        assert any(o.defname == "security" and o.arg.boolval for o in fn.options), name
    # PLpgSQL parsing validates syntax, not privileges, RLS behavior, or catalog resolution.
    procedural = parse_plpgsql(sql)
    digest = hashlib.sha256(MIGRATION.read_bytes()).hexdigest()
    baseline_digest = hashlib.sha256(BASELINE.read_bytes()).hexdigest()
    assert baseline_digest in sql, "Baseline fingerprint mismatch"
    manifest = {
        "status": "awaiting_user_approval",
        "migration": MIGRATION.relative_to(ROOT).as_posix(),
        "sha256": digest,
        "supplied_schema_sha256": baseline_digest,
        "validation": {
            "sql_statements_parsed": len(tree),
            "procedural_definitions_parsed": len(procedural),
            "contract_tables": list(columns(tree)),
            "firmware_rpc_signatures": "unchanged",
            "database_execution": "NOT PERFORMED; requires explicit user approval",
        },
    }
    (ROOT / "supabase/approval-manifest.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(manifest, indent=2))


if __name__ == "__main__":
    main()
