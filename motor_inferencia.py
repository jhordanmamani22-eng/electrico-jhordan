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
                    "FROM diagnosticos WHERE equipo_id = %s ORDER BY id",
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
        for diagnostico in self.diagnosticos:
            reglas = self.reglas_por_diagnostico.get(diagnostico["id"], [])
            peso_total = sum(max(int(regla["peso"]), 0) for regla in reglas)
            puntaje = 0.0
            apoyos = []
            contradicciones = []
            inciertas = []

            for regla in reglas:
                respuesta = normalizadas.get(regla["pregunta_id"])
                if respuesta is None:
                    continue
                peso = max(int(regla["peso"]), 0)
                pregunta = next(
                    (item for item in self.preguntas if item["id"] == regla["pregunta_id"]),
                    None,
                )
                texto = pregunta["texto_pregunta"] if pregunta else str(regla["pregunta_id"])
                esperada = regla["respuesta_esperada"]

                if respuesta == "NO_SE" or esperada == "NO_SE":
                    puntaje += peso * 0.15
                    inciertas.append(f'“{texto}”: respuesta incierta (evidencia parcial).')
                elif respuesta == esperada:
                    puntaje += peso
                    apoyos.append(f'“{texto}”: {respuesta}, coincide con la regla.')
                else:
                    puntaje -= peso
                    contradicciones.append(
                        f'“{texto}”: {respuesta}, contradice la respuesta esperada {esperada}.'
                    )

            certeza = 0.0 if peso_total == 0 else max(0.0, min(100.0, puntaje / peso_total * 100))
            partes = []
            if apoyos:
                partes.append("Respuestas que apoyan: " + " ".join(apoyos))
            if contradicciones:
                partes.append("Respuestas que contradicen: " + " ".join(contradicciones))
            if inciertas:
                partes.append("Evidencia incierta: " + " ".join(inciertas))
            if not partes:
                partes.append("Aún no hay respuestas que aporten evidencia para esta hipótesis.")

            ranking.append(
                {
                    **dict(diagnostico),
                    "porcentaje_certeza": round(certeza, 2),
                    "explicacion": " ".join(partes),
                    "_puntaje": puntaje,
                }
            )

        ranking.sort(key=lambda item: (item["porcentaje_certeza"], item["_puntaje"]), reverse=True)
        pregunta_siguiente = self._siguiente_pregunta(ranking, normalizadas)
        mejor = ranking[0] if ranking else None
        segundo = ranking[1] if len(ranking) > 1 else None
        preguntas_pendientes = [
            pregunta for pregunta in self.preguntas if pregunta["id"] not in normalizadas
        ]
        finalizado = not preguntas_pendientes

        if mejor and segundo and mejor["porcentaje_certeza"] >= 80:
            margen = mejor["porcentaje_certeza"] - segundo["porcentaje_certeza"]
            if margen >= 20 and not self._pregunta_separa(
                mejor["id"], segundo["id"], preguntas_pendientes
            ):
                finalizado = True

        if not pregunta_siguiente and mejor:
            finalizado = True

        numero = 0
        if pregunta_siguiente:
            numero = next(
                index
                for index, pregunta in enumerate(self.preguntas, start=1)
                if pregunta["id"] == pregunta_siguiente["id"]
            )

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
                "numero": numero,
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
        return resultado

    def _siguiente_pregunta(self, ranking, respuestas):
        if not ranking:
            return None
        candidatos = ranking[: min(5, len(ranking))]
        reglas_por_pregunta = {}
        for candidato in candidatos:
            for regla in self.reglas_por_diagnostico.get(candidato["id"], []):
                if regla["pregunta_id"] not in respuestas:
                    reglas_por_pregunta.setdefault(regla["pregunta_id"], []).append(regla)

        if not reglas_por_pregunta:
            return None
        ids_pregunta = {pregunta["id"]: pregunta for pregunta in self.preguntas}

        def discriminacion(item):
            pregunta_id, reglas = item
            cobertura = len({regla["diagnostico_id"] for regla in reglas})
            peso = sum(max(int(regla["peso"]), 0) for regla in reglas)
            diversidad = len({regla["respuesta_esperada"] for regla in reglas})
            return (cobertura, peso, diversidad, -pregunta_id)

        pregunta_id = max(reglas_por_pregunta.items(), key=discriminacion)[0]
        return ids_pregunta.get(pregunta_id)

    def _pregunta_separa(self, diagnostico_id, alternativo_id, pendientes):
        reglas_a = {
            regla["pregunta_id"]: regla["respuesta_esperada"]
            for regla in self.reglas_por_diagnostico.get(diagnostico_id, [])
        }
        reglas_b = {
            regla["pregunta_id"]: regla["respuesta_esperada"]
            for regla in self.reglas_por_diagnostico.get(alternativo_id, [])
        }
        for pregunta in pendientes:
            pregunta_id = pregunta["id"]
            if pregunta_id in reglas_a or pregunta_id in reglas_b:
                if reglas_a.get(pregunta_id) != reglas_b.get(pregunta_id):
                    return True
        return False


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