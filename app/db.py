import os
import psycopg
from psycopg.rows import dict_row

DATABASE_URL = os.getenv(
    "DATABASE_URL",
    "postgresql://postgres:postgres@localhost:5432/electronics_shop",
)

def get_conn():
    return psycopg.connect(DATABASE_URL, row_factory=dict_row)

def fetch_all(sql: str, params: tuple = ()):
    with get_conn() as conn:
        with conn.cursor() as cur:
            cur.execute(sql, params)
            return cur.fetchall()

def fetch_one(sql: str, params: tuple = ()):
    with get_conn() as conn:
        with conn.cursor() as cur:
            cur.execute(sql, params)
            return cur.fetchone()

def execute_write(sql: str, params: tuple = ()):
    try:
        with get_conn() as conn:
            with conn.cursor() as cur:
                cur.execute(sql, params)
            conn.commit()
        return True, None
    except psycopg.Error as exc:
        msg = (exc.diag.message_primary if exc.diag else None) or str(exc)
        return False, msg
