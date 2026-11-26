"""Run a .sql file against the project DuckDB database.
Usage: python3 scripts/run_sql.py sql/01_load_raw.sql
Statements are separated by ';'. A statement preceded by a line
'-- export: results/name.csv' has its result written to that CSV."""
import sys, re, time, pathlib, duckdb

ROOT = pathlib.Path(__file__).resolve().parent.parent
import os
# The .duckdb file is a rebuildable artifact (not committed); default location is outside the repo.
DB = pathlib.Path(os.environ.get("LC_DUCKDB", pathlib.Path.home() / "work" / "lending_club.duckdb"))
TMP = DB.parent / "tmp"

def main(path):
    sql = (ROOT / path).read_text() if not pathlib.Path(path).is_absolute() else pathlib.Path(path).read_text()
    import os; os.chdir(ROOT)
    DB.parent.mkdir(parents=True, exist_ok=True)
    con = duckdb.connect(str(DB))
    con.execute("SET memory_limit='2GB'; SET threads=4; SET preserve_insertion_order=false;")
    con.execute(f"SET temp_directory='{TMP}'")
    for stmt in [s for s in re.split(r";\s*\n", sql) if s.strip()]:
        m = re.search(r"--\s*export:\s*(\S+)", stmt)
        body = "\n".join(l for l in stmt.splitlines() if not l.strip().startswith("--")).strip()
        if not body:
            continue
        t = time.time()
        if m:
            out = ROOT / m.group(1)
            out.parent.mkdir(parents=True, exist_ok=True)
            con.execute(f"COPY ({body}) TO '{out}' (HEADER, DELIMITER ',')")
            print(f"exported {m.group(1)}  ({time.time()-t:.1f}s)")
            df = con.execute(f"SELECT * FROM read_csv_auto('{out}') LIMIT 60").fetchdf()
            print(df.to_string(max_cols=20, max_colwidth=28)); print()
        else:
            con.execute(body)
            print(f"ok: {body.splitlines()[0][:80]}  ({time.time()-t:.1f}s)")
    con.close()

if __name__ == "__main__":
    main(sys.argv[1])
