from database import get_connection


class MotorDiagnostico:
    """Evalúa reglas ponderadas cargadas para un equipo desde PostgreSQL."""

    RESPUESTAS_VALIDAS = {"SI", "NO", "NO_SE"}

    def __init__(self, equipo_id, connection_factory=get_connection):
        self.equipo_id = int(equipo_id)
        self.preguntas = []
        self.diagnosticos = []
        self.reglas_por_diagnostico = {}
        self._cargar_datos(connection_factory)
        if not self.preguntas or not self.diagnosticos:
            raise ValueError("El equipo no tiene preguntas o diagnósticos configurados.")

    def _cargar_datos(self, connection_factory):
        connection = connection_factory()
        try:
            with connection.cursor() as cursor:
                cursor.execute(
                    "SELECT id, texto_pregunta, ayuda_visual "
                    "FROM preguntas WHERE equipo_id = %s ORDER BY id",
                    (self.equipo_id,),
                )
                self.preguntas = list(cursor.fetchall())

                cursor.execute(
                    "SELECT id, titulo_falla, causa_probable, solucion_sugerida, nivel_riesgo "
                    "FROM diagnosticos d WHERE d.equipo_id = %s "
                    "AND EXISTS (SELECT 1 FROM reglas_condiciones r "
                    "WHERE r.diagnostico_id = d.id) ORDER BY id",
                    (self.equipo_id,),
                )
                self.diagnosticos = list(cursor.fetchall())

                cursor.execute(
                    "SELECT r.diagnostico_id, r.pregunta_id, r.respuesta_esperada, r.peso "
                    "FROM reglas_condiciones r "
                    "JOIN diagnosticos d ON d.id = r.diagnostico_id "
                    "JOIN preguntas p ON p.id = r.pregunta_id "
                    "WHERE d.equipo_id = %s AND p.equipo_id = %s "
                    "ORDER BY r.diagnostico_id, r.pregunta_id",
                    (self.equipo_id, self.equipo_id),
                )
                rules = cursor.fetchall()
        finally:
            connection.close()

        for rule in rules:
            self.reglas_por_diagnostico.setdefault(rule["diagnostico_id"], []).append(rule)

    def evaluar(self, respuestas):
        """Devuelve el ranking, las explicaciones y el estado del asistente."""
        normalizadas = {}
        for pregunta_id, respuesta in (respuestas or {}).items():
            try:
                pregunta_id = int(pregunta_id)
            except (TypeError, ValueError):
                continue
            respuesta = str(respuesta).strip().upper()
            if respuesta in self.RESPUESTAS_VALIDAS:
                normalizadas[pregunta_id] = respuesta

        ranking = []
        preguntas_por_id = {pregunta["id"]: pregunta for pregunta in self.preguntas}
        for diagnostico in self.diagnosticos:
            reglas = self.reglas_por_diagnostico.get(diagnostico["id"], [])
            compatibles = 0
            contradictorias = 0
            peso_evaluado = 0
            apoyos = []
            contradicciones = []

            for regla in reglas:
                respuesta = normalizadas.get(regla["pregunta_id"])
                if respuesta is None or respuesta == "NO_SE":
                    continue
                peso = max(int(regla["peso"]), 0)
                if peso == 0:
                    continue
                peso_evaluado += peso
                pregunta = preguntas_por_id.get(regla["pregunta_id"])
                texto = pregunta["texto_pregunta"] if pregunta else str(regla["pregunta_id"])
                esperada = regla["respuesta_esperada"]

                if esperada == "NO_SE":
                    continue
                if respuesta == esperada:
                    compatibles += peso
                    apoyos.append(f'“{texto}”: la respuesta {respuesta} coincide con esta hipótesis.')
                else:
                    contradictorias += peso
                    contradicciones.append(
                        f'“{texto}”: la respuesta {respuesta} no coincide con esta hipótesis.'
                    )

            certeza = (
                0.0
                if peso_evaluado == 0
                else compatibles / peso_evaluado * 100
            )
            partes = []
            if apoyos:
                partes.append("Indicios compatibles: " + " ".join(apoyos))
            if contradicciones:
                partes.append("Indicios no compatibles: " + " ".join(contradicciones))
            if not partes:
                partes.append(
                    "Aún no hay respuestas conocidas que aporten evidencia para esta hipótesis."
                )

            ranking.append(
                {
                    **dict(diagnostico),
                    "porcentaje_certeza": round(certeza, 2),
                    "explicacion": " ".join(partes),
                    "_peso_evaluado": peso_evaluado,
                    "_compatibles": compatibles,
                    "_contradictorias": contradictorias,
                }
            )

        ranking.sort(
            key=lambda item: (
                item["porcentaje_certeza"],
                item["_peso_evaluado"],
                item["_compatibles"],
            ),
            reverse=True,
        )
        pregunta_siguiente = self._siguiente_pregunta(ranking, normalizadas)
        mejor = ranking[0] if ranking else None
        finalizado = pregunta_siguiente is None

        resultado = {
            "estado": "finalizado" if finalizado else "en_progreso",
            "pregunta_actual": None,
            "ranking_hipotesis": [
                {
                    "id": item["id"],
                    "titulo_falla": item["titulo_falla"],
                    "porcentaje_certeza": item["porcentaje_certeza"],
                    "nivel_riesgo": item["nivel_riesgo"],
                }
                for item in ranking
            ],
        }
        if pregunta_siguiente and not finalizado:
            resultado["pregunta_actual"] = {
                "id": pregunta_siguiente["id"],
                "texto_pregunta": pregunta_siguiente["texto_pregunta"],
                "ayuda_visual": pregunta_siguiente["ayuda_visual"],
                "numero": len(normalizadas) + 1,
                "total": len(self.preguntas),
                "progreso": round(len(normalizadas) / len(self.preguntas) * 100),
            }
        if finalizado and mejor:
            resultado["diagnostico_final"] = {
                key: mejor[key]
                for key in (
                    "id", "titulo_falla", "causa_probable", "solucion_sugerida",
                    "nivel_riesgo", "porcentaje_certeza",
                )
            }
            resultado["explicacion"] = mejor["explicacion"]
            if mejor["_peso_evaluado"] == 0:
                resultado["explicacion"] += (
                    " La información disponible no permite confirmar la causa; "
                    "el resultado es solo una hipótesis y conviene una revisión profesional."
                )
        return resultado

    def _siguiente_pregunta(self, ranking, respuestas):
        if not ranking:
            return None
        if (
            len(ranking) > 1
            and ranking[0]["_peso_evaluado"] >= 8
            and ranking[0]["porcentaje_certeza"] >= 85
            and ranking[0]["porcentaje_certeza"] - ranking[1]["porcentaje_certeza"] >= 50
        ):
            return None
        candidatos = ranking[: min(4, len(ranking))]
        if (
            len(candidatos) > 2
            and candidatos[0]["porcentaje_certeza"] >= 85
            and candidatos[0]["porcentaje_certeza"] - candidatos[1]["porcentaje_certeza"] >= 25
        ):
            candidatos = candidatos[:2]
        reglas_por_pregunta = {}
        for candidato in candidatos:
            for regla in self.reglas_por_diagnostico.get(candidato["id"], []):
                if (
                    regla["pregunta_id"] not in respuestas
                    and regla["respuesta_esperada"] in {"SI", "NO"}
                ):
                    reglas_por_pregunta.setdefault(regla["pregunta_id"], []).append(regla)

        if not reglas_por_pregunta:
            return None
        ids_pregunta = {pregunta["id"]: pregunta for pregunta in self.preguntas}

        def discriminacion(item):
            pregunta_id, reglas = item
            grupos = {"SI": 0, "NO": 0}
            cobertura = set()
            for regla in reglas:
                peso = max(int(regla["peso"]), 0)
                grupos[regla["respuesta_esperada"]] += peso
                cobertura.add(regla["diagnostico_id"])
            total = grupos["SI"] + grupos["NO"]
            equilibrio = min(grupos.values())
            return (equilibrio, len(cobertura), total, -pregunta_id)

        discriminantes = [
            item
            for item in reglas_por_pregunta.items()
            if len({regla["respuesta_esperada"] for regla in item[1]}) > 1
        ]
        if not discriminantes:
            return None
        pregunta_id, _ = max(discriminantes, key=discriminacion)
        return ids_pregunta.get(pregunta_id)


if __name__ == "__main__":
    try:
        equipo = int(input("ID del equipo (1=ducha, 2=secadora, 3=instalación): ").strip())
        motor = MotorDiagnostico(equipo)
        respuestas = {}
        while True:
            paso = motor.evaluar(respuestas)
            print("\nRanking:")
            for hipotesis in paso["ranking_hipotesis"]:
                print(
                    f'- {hipotesis["titulo_falla"]}: '
                    f'{hipotesis["porcentaje_certeza"]:.2f}% '
                    f'({hipotesis["nivel_riesgo"]})'
                )
            if paso["estado"] == "finalizado":
                print("\nDiagnóstico probable:", paso["diagnostico_final"]["titulo_falla"])
                print(paso["explicacion"])
                break
            pregunta = paso["pregunta_actual"]
            print(f'\n{pregunta["texto_pregunta"]}')
            if pregunta["ayuda_visual"]:
                print(pregunta["ayuda_visual"])
            respuesta = input("Respuesta (SI/NO/NO_SE): ").strip().upper()
            while respuesta not in MotorDiagnostico.RESPUESTAS_VALIDAS:
                respuesta = input("Escribe SI, NO o NO_SE: ").strip().upper()
            respuestas[pregunta["id"]] = respuesta
    except (ValueError, OSError) as error:
        print(f"No se pudo ejecutar la prueba del motor: {error}")