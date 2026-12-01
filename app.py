import os

import psycopg2
from flask import Flask, jsonify, render_template, request
from psycopg2.extras import Json

from database import get_connection
from motor_inferencia import MotorDiagnostico

app = Flask(__name__)
app.json.ensure_ascii = False


@app.get("/")
def inicio():
    try:
        connection = get_connection()
        try:
            with connection.cursor() as cursor:
                cursor.execute("SELECT id, nombre, descripcion FROM equipos ORDER BY id")
                equipos = cursor.fetchall()
        finally:
            connection.close()
        return render_template("index.html", equipos=equipos, error_message=None)
    except psycopg2.Error:
        return render_template(
            "index.html", equipos=[], error_message="No se pudo conectar con la base de datos."
        ), 503


@app.get("/diagnostico/<int:equipo_id>")
def diagnostico(equipo_id):
    try:
        connection = get_connection()
        try:
            with connection.cursor() as cursor:
                cursor.execute(
                    "SELECT id, nombre, descripcion FROM equipos WHERE id = %s", (equipo_id,)
                )
                equipo = cursor.fetchone()
        finally:
            connection.close()
    except psycopg2.Error:
        return render_template(
            "diagnostico.html", equipo=None, error_message="No se pudo conectar con la base de datos."
        ), 503
    if not equipo:
        return render_template("404.html"), 404
    return render_template("diagnostico.html", equipo=equipo, error_message=None)


@app.post("/api/siguiente-paso")
def siguiente_paso():
    datos = request.get_json(silent=True)
    if not isinstance(datos, dict):
        return jsonify(error="El cuerpo debe ser un objeto JSON válido."), 400
    try:
        equipo_id = int(datos.get("equipo_id"))
        if equipo_id <= 0:
            raise ValueError
    except (TypeError, ValueError):
        return jsonify(error="equipo_id debe ser un entero positivo."), 400

    respuestas = datos.get("respuestas", {})
    if not isinstance(respuestas, dict):
        return jsonify(error="respuestas debe ser un objeto de pregunta_id a respuesta."), 400
    normalizadas = {}
    for pregunta_id, respuesta in respuestas.items():
        try:
            pregunta_id = int(pregunta_id)
        except (TypeError, ValueError):
            return jsonify(error="Cada clave de respuestas debe ser un pregunta_id entero."), 400
        respuesta = str(respuesta).strip().upper()
        if respuesta not in MotorDiagnostico.RESPUESTAS_VALIDAS:
            return jsonify(error="Las respuestas válidas son SI, NO y NO_SE."), 400
        normalizadas[pregunta_id] = respuesta

    pregunta_id = datos.get("pregunta_id")
    if pregunta_id is not None:
        try:
            pregunta_id = int(pregunta_id)
        except (TypeError, ValueError):
            return jsonify(error="pregunta_id debe ser un entero."), 400

    try:
        motor = MotorDiagnostico(equipo_id)
        pregunta_ids = {pregunta["id"] for pregunta in motor.preguntas}
        if pregunta_id is not None and pregunta_id not in pregunta_ids:
            return jsonify(error="La pregunta no pertenece al equipo seleccionado."), 400
        if not set(normalizadas).issubset(pregunta_ids):
            return jsonify(error="Una o más respuestas no corresponden al equipo seleccionado."), 400
        resultado = motor.evaluar(normalizadas)
        if resultado["estado"] == "finalizado":
            diagnostico_final = resultado["diagnostico_final"]
            connection = get_connection()
            try:
                with connection.cursor() as cursor:
                    cursor.execute(
                        "INSERT INTO historial_consultas "
                        "(equipo_id, diagnostico_id, porcentaje_certeza, respuestas_json) "
                        "VALUES (%s, %s, %s, %s)",
                        (
                            equipo_id,
                            diagnostico_final["id"],
                            diagnostico_final["porcentaje_certeza"],
                            Json({str(key): value for key, value in normalizadas.items()}),
                        ),
                    )
                connection.commit()
            except psycopg2.Error:
                connection.rollback()
                raise
            finally:
                connection.close()
        return jsonify(resultado)
    except ValueError as error:
        return jsonify(error=str(error)), 404
    except psycopg2.Error:
        app.logger.exception("Error de base de datos durante el diagnóstico")
        return jsonify(error="Ocurrió un error al consultar o guardar datos. Inténtalo nuevamente."), 503


@app.get("/historial")
def historial():
    try:
        connection = get_connection()
        try:
            with connection.cursor() as cursor:
                cursor.execute(
                    "SELECT h.id, h.porcentaje_certeza, h.respuestas_json, h.fecha_consulta, "
                    "e.nombre AS equipo, d.titulo_falla AS diagnostico "
                    "FROM historial_consultas h "
                    "JOIN equipos e ON e.id = h.equipo_id "
                    "LEFT JOIN diagnosticos d ON d.id = h.diagnostico_id "
                    "ORDER BY h.fecha_consulta DESC, h.id DESC"
                )
                consultas = cursor.fetchall()
        finally:
            connection.close()
        return render_template("historial.html", consultas=consultas, error_message=None)
    except psycopg2.Error:
        return render_template(
            "historial.html", consultas=[], error_message="No se pudo consultar el historial."
        ), 503


@app.errorhandler(404)
def no_encontrado(_error):
    return render_template("404.html"), 404


if __name__ == "__main__":
    app.run(
        port=int(os.getenv("PORT", "5000")),
        debug=os.getenv("FLASK_DEBUG", "false").lower() == "true",
    )
