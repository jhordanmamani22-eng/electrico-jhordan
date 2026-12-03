import os
import runpy
import unittest
from pathlib import Path
from unittest.mock import patch


class PortConfigurationTest(unittest.TestCase):
    def test_local_app_uses_port_environment_variable(self):
        self.assert_app_run_called({"PORT": "43123"}, port=43123)

    def test_local_app_falls_back_to_port_5000(self):
        self.assert_app_run_called({}, port=5000)

    def assert_app_run_called(self, environment, port):
        with patch("flask.app.Flask.run") as run_mock:
            with patch.dict(os.environ, environment):
                if "PORT" not in environment:
                    os.environ.pop("PORT", None)
                runpy.run_path(
                    str(Path(__file__).resolve().parents[1] / "app.py"),
                    run_name="__main__",
                )

        run_mock.assert_called_once_with(
            port=port,
            debug=False,
        )


if __name__ == "__main__":
    unittest.main()
