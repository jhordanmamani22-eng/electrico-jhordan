import os
import unittest
from unittest.mock import patch

import database
from psycopg2.extras import RealDictCursor


class DatabaseConfigurationTest(unittest.TestCase):
    def test_database_url_uses_utf8_and_optional_sslmode(self):
        environment = {
            "DATABASE_URL": "postgres://db.example/sistema",
            "DB_SSLMODE": "require",
        }
        with (
            patch.dict(os.environ, environment),
            patch.object(database.psycopg2, "connect") as connect,
        ):
            database.get_connection()

        args, kwargs = connect.call_args
        self.assertEqual(args[0], "postgresql://db.example/sistema")
        self.assertIs(kwargs["cursor_factory"], RealDictCursor)
        self.assertEqual(kwargs["client_encoding"], "UTF8")
        self.assertEqual(kwargs["sslmode"], "require")

    def test_local_database_connection_uses_utf8(self):
        environment = {
            "DB_HOST": "db.example",
            "DB_PORT": "5433",
            "DB_NAME": "sistema",
            "DB_USER": "diagnostico",
            "DB_PASSWORD": "con contraseña",
        }
        with (
            patch.dict(os.environ, environment, clear=True),
            patch.object(database.psycopg2, "connect") as connect,
        ):
            database.get_connection()

        _, kwargs = connect.call_args
        self.assertEqual(kwargs["host"], "db.example")
        self.assertEqual(kwargs["port"], 5433)
        self.assertEqual(kwargs["dbname"], "sistema")
        self.assertEqual(kwargs["password"], "con contraseña")
        self.assertEqual(kwargs["client_encoding"], "UTF8")


if __name__ == "__main__":
    unittest.main()
