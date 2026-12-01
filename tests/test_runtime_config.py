import os
import runpy
import unittest
from pathlib import Path
from unittest.mock import patch

import database


class RuntimeConfigurationTest(unittest.TestCase):
    def test_database_url_uses_utf8_and_optional_sslmode(self):
        environment = {
            "DATABASE_URL": "postgres://db.example/sistema",
            "DB_SSLMODE": "require",
        }
        with patch.dict(os.environ, environment), patch.object(database.psycopg2, "connect") as connect:
            database.get_connection()

        args, kwargs = connect.call_args
        self.assertEqual(args[0], "postgresql://db.example/sistema")
        self.assertEqual(kwargs["client_encoding"], "UTF8")
        self.assertEqual(kwargs["sslmode"], "require")

    def test_local_app_uses_port_environment_variable(self):
        self._run_app_with_environment({"PORT": "43123", "FLASK_DEBUG": "false"})
        self.assert_app_run_called(port=43123, debug=False)

    def test_local_app_falls_back_to_port_5000(self):
        self._run_app_with_environment({"FLASK_DEBUG": "false"})
        self.assert_app_run_called(port=5000, debug=False)

    def _run_app_with_environment(self, environment):
        self.run_mock = patch("flask.app.Flask.run").start()
        self.addCleanup(patch.stopall)
        with patch.dict(os.environ, environment):
            if "PORT" not in environment:
                os.environ.pop("PORT", None)
            runpy.run_path(
                str(Path(__file__).resolve().parents[1] / "app.py"),
                run_name="__main__",
            )

    def assert_app_run_called(self, **expected_kwargs):
        self.run_mock.assert_called_once_with(**expected_kwargs)


if __name__ == "__main__":
    unittest.main()
