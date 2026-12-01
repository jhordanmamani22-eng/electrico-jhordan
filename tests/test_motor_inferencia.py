import unittest

from motor_inferencia import MotorDiagnostico


class MotorDiagnosticoTest(unittest.TestCase):
    def setUp(self):
        self.motor = MotorDiagnostico.__new__(MotorDiagnostico)
        self.motor.preguntas = [
            {"id": 1, "texto_pregunta": "¿El síntoma A está presente?", "ayuda_visual": ""},
            {"id": 2, "texto_pregunta": "¿El síntoma B está presente?", "ayuda_visual": ""},
        ]
        self.motor.diagnosticos = [
            {
                "id": 10,
                "titulo_falla": "Falla A",
                "causa_probable": "Causa A",
                "solucion_sugerida": "Revisión A",
                "nivel_riesgo": "Medio",
            },
            {
                "id": 20,
                "titulo_falla": "Falla B",
                "causa_probable": "Causa B",
                "solucion_sugerida": "Revisión B",
                "nivel_riesgo": "Medio",
            },
        ]
        self.motor.reglas_por_diagnostico = {
            10: [
                {"diagnostico_id": 10, "pregunta_id": 1, "respuesta_esperada": "SI", "peso": 5},
                {"diagnostico_id": 10, "pregunta_id": 2, "respuesta_esperada": "SI", "peso": 4},
            ],
            20: [
                {"diagnostico_id": 20, "pregunta_id": 1, "respuesta_esperada": "NO", "peso": 5},
                {"diagnostico_id": 20, "pregunta_id": 2, "respuesta_esperada": "NO", "peso": 4},
            ],
        }

    def test_no_se_does_not_penalize_or_skip_pending_discriminator(self):
        resultado = self.motor.evaluar({1: "NO_SE"})

        self.assertEqual(resultado["estado"], "en_progreso")
        self.assertEqual(resultado["pregunta_actual"]["id"], 2)
        self.assertEqual(
            [item["porcentaje_certeza"] for item in resultado["ranking_hipotesis"]],
            [0.0, 0.0],
        )

    def test_known_answers_are_explained_and_no_se_is_not_scored(self):
        resultado = self.motor.evaluar({1: "SI", 2: "NO_SE"})

        self.assertEqual(resultado["estado"], "finalizado")
        self.assertEqual(resultado["diagnostico_final"]["titulo_falla"], "Falla A")
        self.assertEqual(resultado["diagnostico_final"]["porcentaje_certeza"], 100.0)
        self.assertIn("Indicios compatibles", resultado["explicacion"])
        self.assertNotIn("respuesta incierta", resultado["explicacion"])


if __name__ == "__main__":
    unittest.main()
