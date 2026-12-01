# -*- coding: utf-8 -*-
"""Crea SPs en schema propio de web (owner=web) para poder EXEC en hm_sgp."""
import os
import time
import pyodbc
from dotenv import load_dotenv

load_dotenv()

SPS = [
    "sql/sp_pr_selectorcompanias_web.sql",
    "sql/sp_pr_selectorplanillas_web.sql",
    "sql/sp_pr_selectorprocesos_web.sql",
    "sql/sp_pr_selectorperiodos_web.sql",
    "sql/sp_pr_selectorunidades_web.sql",
    "sql/sp_pr_selectorcostcenter_web.sql",
    "sql/sp_pr_listadogenerarboletas_web.sql",
    "sql/sp_pr_generarboleta_web.sql",
    "sql/sp_pr_detalleboletaingresos_web.sql",
    "sql/sp_pr_detalleboletadescuentos_web.sql",
    "sql/sp_pr_detalleboletaaportes_web.sql",
]


def connect():
    last = None
    for _ in range(5):
        try:
            return pyodbc.connect(
                f"DRIVER={{ODBC Driver 17 for SQL Server}};SERVER={os.getenv('SQL_SERVER')};"
                f"DATABASE=hm_sgp;UID={os.getenv('SQL_USER')};PWD={os.getenv('SQL_PASSWORD')};"
                f"TrustServerCertificate=yes;Connection Timeout=60",
                autocommit=True,
            )
        except Exception as e:
            last = e
            time.sleep(2)
    raise last


def split_batches(sql_text):
    batches, buf = [], []
    for line in sql_text.splitlines():
        if line.strip().upper() == "GO":
            batch = "\n".join(buf).strip()
            if batch:
                batches.append(batch)
            buf = []
        else:
            buf.append(line)
    batch = "\n".join(buf).strip()
    if batch:
        batches.append(batch)
    return batches


def object_name_from_path(path):
    return os.path.splitext(os.path.basename(path))[0]


c = connect()
cur = c.cursor()

# schema web
try:
    cur.execute(
        """
        IF NOT EXISTS (SELECT 1 FROM sys.schemas WHERE name = 'web')
            EXEC('CREATE SCHEMA web AUTHORIZATION web')
        """
    )
    print("schema web OK")
except Exception as e:
    print("schema", e)

# companias especial sin FlagSendEmail
companias_sql = """
CREATE OR ALTER PROCEDURE [web].[sp_pr_selectorcompanias_web]
AS
BEGIN
    SET NOCOUNT ON;
    SELECT
        Company,
        description,
        CAST('Y' AS VARCHAR(1)) AS FlagSendEmail
    FROM SY_Company (NOLOCK)
    WHERE UPPER(LTRIM(RTRIM(ISNULL([status], '')))) = 'A'
    ORDER BY description ASC;
END
"""
cur.execute(companias_sql)
print("web.companias created")

root = os.path.dirname(os.path.abspath(__file__))
for rel in SPS:
    if "selectorcompanias" in rel:
        continue
    path = os.path.join(root, rel)
    name = object_name_from_path(rel)
    if not os.path.exists(path):
        print("MISSING", rel)
        continue
    sql_text = open(path, encoding="utf-8-sig").read()
    sql_text = sql_text.replace("[dbo].", "[web].")
    sql_text = sql_text.replace("dbo.", "web.")
    sql_text = sql_text.replace("CREATE OR ALTER PROCEDURE", "CREATE OR ALTER PROCEDURE")
    ok = True
    for i, batch in enumerate(split_batches(sql_text)):
        try:
            cur.execute(batch)
        except Exception as e:
            print(name, "batch", i, "FAIL", str(e)[:180])
            ok = False
            break
    if not ok:
        continue
    cur.execute(
        "SELECT USER_NAME(OBJECTPROPERTY(OBJECT_ID(?), 'OwnerId')), "
        "HAS_PERMS_BY_NAME(?, 'OBJECT', 'EXECUTE')",
        (f"web.{name}", f"web.{name}"),
    )
    print(name, cur.fetchone())

try:
    cur.execute("EXEC web.sp_pr_selectorcompanias_web")
    print("SMOKE companias", len(cur.fetchall()))
except Exception as e:
    print("SMOKE FAIL", e)

# also recreate dbo companias for other code paths / consistency
try:
    cur.execute(
        """
        CREATE OR ALTER PROCEDURE [dbo].[sp_pr_selectorcompanias_web]
        AS
        BEGIN
            SET NOCOUNT ON;
            SELECT
                Company,
                description,
                CAST('Y' AS VARCHAR(1)) AS FlagSendEmail
            FROM SY_Company (NOLOCK)
            WHERE UPPER(LTRIM(RTRIM(ISNULL([status], '')))) = 'A'
            ORDER BY description ASC;
        END
        """
    )
    print("dbo.companias restored")
except Exception as e:
    print("dbo.companias", e)

c.close()
