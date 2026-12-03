import os

import psycopg2
from psycopg2.extras import RealDictCursor

try:
    from dotenv import load_dotenv

    load_dotenv(encoding="utf-8")
except ImportError:
    pass


def get_connection():
    """Abre una conexión PostgreSQL con resultados tipo diccionario."""
    database_url = os.getenv("DATABASE_URL")
    if database_url:
        if database_url.startswith("postgres://"):
            database_url = database_url.replace("postgres://", "postgresql://", 1)
        options = {
            "cursor_factory": RealDictCursor,
            "client_encoding": "UTF8",
        }
        sslmode = os.getenv("DB_SSLMODE")
        if sslmode:
            options["sslmode"] = sslmode
        return psycopg2.connect(database_url, **options)

    return psycopg2.connect(
        host=os.getenv("DB_HOST", "localhost"),
        port=int(os.getenv("DB_PORT", "5432")),
        dbname=os.getenv("DB_NAME", "sistema_experto_db"),
        user=os.getenv("DB_USER", "postgres"),
        password=os.getenv("DB_PASSWORD"),
        sslmode=os.getenv("DB_SSLMODE"),
        cursor_factory=RealDictCursor,
        client_encoding="UTF8",
    )
