-- Ejecutable varias veces: conserva los registros y evita duplicar semillas.
CREATE TABLE IF NOT EXISTS equipos (
    id SERIAL PRIMARY KEY,
    nombre VARCHAR(100) NOT NULL UNIQUE,
    descripcion TEXT NOT NULL
);

-- 2. TABLA DE PREGUNTAS
CREATE TABLE IF NOT EXISTS preguntas (
    id SERIAL PRIMARY KEY,
    equipo_id INT NOT NULL REFERENCES equipos(id) ON DELETE CASCADE,
    texto_pregunta TEXT NOT NULL,
    ayuda_visual TEXT
);

-- 3. TABLA DE DIAGNÓSTICOS (FALLAS PROBABLES)
CREATE TABLE IF NOT EXISTS diagnosticos (
    id SERIAL PRIMARY KEY,
    equipo_id INT NOT NULL REFERENCES equipos(id) ON DELETE CASCADE,
    titulo_falla VARCHAR(150) NOT NULL,
    causa_probable TEXT NOT NULL,
    solucion_sugerida TEXT NOT NULL,
    nivel_riesgo VARCHAR(30) DEFAULT 'Medio'
);

-- 4. TABLA DE REGLAS Y CONDICIONES
-- respuesta_esperada admite: 'SI', 'NO', 'NO_SE'
CREATE TABLE IF NOT EXISTS reglas_condiciones (
    id SERIAL PRIMARY KEY,
    diagnostico_id INT NOT NULL REFERENCES diagnosticos(id) ON DELETE CASCADE,
    pregunta_id INT NOT NULL REFERENCES preguntas(id) ON DELETE CASCADE,
    respuesta_esperada VARCHAR(10) NOT NULL CHECK (respuesta_esperada IN ('SI', 'NO', 'NO_SE')),
    peso INT NOT NULL DEFAULT 1,
    UNIQUE (diagnostico_id, pregunta_id)
);

-- 5. TABLA DE HISTORIAL DE CONSULTAS
CREATE TABLE IF NOT EXISTS historial_consultas (
    id SERIAL PRIMARY KEY,
    equipo_id INT NOT NULL REFERENCES equipos(id),
    diagnostico_id INT REFERENCES diagnosticos(id),
    porcentaje_certeza NUMERIC(5,2) NOT NULL,
    respuestas_json JSONB NOT NULL,
    fecha_consulta TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);

INSERT INTO equipos (nombre, descripcion) VALUES
('Ducha eléctrica', 'Diagnóstico de falta de calor, salto de térmico o fugas/falsos contactos en duchas eléctricas.'),
('Secadora de cabello', 'Diagnóstico de fallas de alimentación, motor, calefacción y protección térmica.'),
('Instalación domiciliaria', 'Orientación ante disparos de protecciones, cortes de suministro y señales de calentamiento eléctrico.')
ON CONFLICT (nombre) DO NOTHING;

-- Preguntas de los tres equipos. La comprobación por equipo y texto vuelve idempotentes las semillas.
INSERT INTO preguntas (equipo_id, texto_pregunta, ayuda_visual)
SELECT e.id, q.texto, q.ayuda
FROM (VALUES
    ('Ducha eléctrica', '¿El agua sale totalmente fría en todas las posiciones del selector?', 'Prueba cambiando entre invierno/caliente y verano/tibio con el flujo normal.'),
    ('Ducha eléctrica', '¿Al abrir el agua o encender el interruptor salta la llave térmica o disyuntor?', 'Revisa el tablero eléctrico al momento de abrir el grifo.'),
    ('Ducha eléctrica', '¿Se escucha o percibe chisporroteo, zumbido o olor a plástico/aislante quemado?', 'No manipules piezas húmedas; observa desde una distancia segura.'),
    ('Ducha eléctrica', '¿El flujo de agua de la ducha es muy débil o está parcialmente obstruido?', 'Comprueba si sale poca agua por los orificios del cabezal.'),
    ('Secadora de cabello', '¿La secadora no enciende en ninguna posición del interruptor?', 'Comprueba únicamente que el tomacorriente funcione con otro aparato seguro; no abras la secadora.'),
    ('Secadora de cabello', '¿El ventilador deja de girar o gira con dificultad mientras está encendida?', 'Observa la salida de aire sin introducir objetos en la rejilla.'),
    ('Secadora de cabello', '¿Sale aire, pero no se calienta en ninguna posición de temperatura?', 'Prueba las posiciones desde el exterior y sin bloquear la entrada de aire.'),
    ('Secadora de cabello', '¿La secadora se apaga después de funcionar unos minutos y vuelve tras enfriarse?', 'No la cubras ni repitas ciclos si se calienta en exceso.'),
    ('Secadora de cabello', '¿El caudal de aire es débil o la rejilla/filtro visible tiene pelusa acumulada?', 'Revisa solo la rejilla exterior con el aparato desenchufado y frío.'),
    ('Secadora de cabello', '¿El enchufe o el cable se calienta, está dañado o huele a quemado?', 'No vuelvas a usarla si observas daño, olor, chispas o calentamiento del cable.'),
    ('Instalación domiciliaria', '¿La protección eléctrica se dispara inmediatamente al rearmarla, incluso sin conectar cargas nuevas?', 'No la rearme repetidamente. Observa el tablero sin retirar tapas.'),
    ('Instalación domiciliaria', '¿El disyuntor diferencial se dispara al usar un aparato o circuito específico?', 'Anota qué uso coincide con el disparo; no desconectes la puesta a tierra.'),
    ('Instalación domiciliaria', '¿La protección se dispara cuando funcionan varios aparatos de alto consumo a la vez?', 'Considera horno, calefactor, aire acondicionado u otros equipos de gran potencia.'),
    ('Instalación domiciliaria', '¿Las luces parpadean o algunas tomas pierden tensión de forma intermitente?', 'Observa si ocurre en una zona o en toda la vivienda; no midas tomas expuestas.'),
    ('Instalación domiciliaria', '¿Hay olor a quemado, zumbido, chispas o una placa/toma visiblemente caliente?', 'Aléjate y corta la energía solo si puedes hacerlo sin acercarte a una zona caliente o mojada.'),
    ('Instalación domiciliaria', '¿Se quedó sin suministro toda la vivienda y también hay cortes en viviendas cercanas?', 'Comprueba desde un lugar seguro si el corte afecta a vecinos o al alumbrado público.'),
    ('Instalación domiciliaria', '¿El corte afecta solo a una zona o a un circuito, mientras el resto de la vivienda tiene energía?', 'Identifica las zonas afectadas sin abrir el tablero ni manipular conductores.')
) AS q(equipo, texto, ayuda)
JOIN equipos e ON e.nombre = q.equipo
WHERE NOT EXISTS (
    SELECT 1 FROM preguntas p WHERE p.equipo_id = e.id AND p.texto_pregunta = q.texto
);

INSERT INTO diagnosticos (equipo_id, titulo_falla, causa_probable, solucion_sugerida, nivel_riesgo)
SELECT e.id, d.titulo, d.causa, d.solucion, d.riesgo
FROM (VALUES
    ('Ducha eléctrica', 'Resistencia calefactora abierta o quemada', 'El filamento resistivo se cortó por sobrecalentamiento, sarro o haber encendido la ducha sin suficiente flujo de agua.', 'Cortar la energía en el tablero, desmontar el cuerpo de la ducha, verificar continuidad de la resistencia con multímetro y reemplazar el repuesto del mismo wattage.', 'Medio'),
    ('Ducha eléctrica', 'Cortocircuito o derivación a tierra por humedad/aislación dañada', 'Ingreso de agua hacia los bornes o deterioro del aislamiento de cables/resistencia que provoca disparo inmediato de protección.', 'Bajar la llave térmica general, secar y revisar bornes, terminales y aislación; verificar puesta a tierra y reemplazar componentes dañados antes de reenergizar.', 'Alto'),
    ('Ducha eléctrica', 'Falso contacto o recalentamiento en bornera/conexiones', 'Terminales flojos, sulfatados o conductores de sección insuficiente generan resistencia de contacto y calentamiento localizado.', 'Desenergizar el circuito, ajustar firmemente los bornes, limpiar sulfatación y revisar que el calibre del cable y la protección coincidan con la potencia de la ducha.', 'Alto'),
    ('Secadora de cabello', 'Falla de alimentación, cable o interruptor', 'Puede existir un conductor interno abierto, un interruptor averiado o un problema en la alimentación.', 'Desenchúfala y no la abras. Comprueba el tomacorriente con un equipo seguro; si el cable o enchufe está dañado, reemplaza el aparato o llévalo a servicio técnico.', 'Medio'),
    ('Secadora de cabello', 'Resistencia calefactora o selector térmico averiado', 'La resistencia o el selector de temperatura pueden estar abiertos, aunque el motor siga funcionando.', 'Deja de usarla si hay olor o calentamiento anormal y solicita reparación o reemplazo por servicio técnico calificado.', 'Medio'),
    ('Secadora de cabello', 'Motor o ventilador obstruido/averiado', 'Pelusa, desgaste del motor o daño del ventilador puede reducir el caudal o impedir el giro.', 'Desenchufa y deja enfriar. Limpia solo la rejilla exterior según el manual; no introduzcas objetos ni abras el equipo.', 'Medio'),
    ('Secadora de cabello', 'Protección térmica actuando por obstrucción', 'La entrada o salida de aire obstruida puede elevar la temperatura y activar el corte térmico.', 'Desenchúfala, deja que enfríe y limpia las rejillas exteriores. Si vuelve a apagarse, no la uses y solicita servicio técnico.', 'Medio'),
    ('Secadora de cabello', 'Cable, enchufe o conexión interna recalentada', 'Un contacto deteriorado o un conductor dañado puede calentarse y generar riesgo de incendio o descarga.', 'Desenchúfala sin tocar partes calientes. No la vuelvas a conectar; reemplaza el aparato o solicita servicio técnico autorizado.', 'Alto'),
    ('Instalación domiciliaria', 'Sobrecarga del circuito', 'La suma de cargas puede superar la capacidad del circuito y provocar disparos de la protección.', 'Distribuye las cargas y evita adaptadores múltiples. Un electricista debe verificar sección de conductores y capacidad de protección.', 'Alto'),
    ('Instalación domiciliaria', 'Fuga a tierra en aparato o circuito', 'Un aparato o aislamiento deteriorado puede generar corriente de fuga detectada por el diferencial.', 'Deja desconectado el equipo sospechoso y solicita medición profesional. No anules ni puentes el diferencial o la puesta a tierra.', 'Alto'),
    ('Instalación domiciliaria', 'Cortocircuito o falla en un circuito', 'Un conductor o aparato defectuoso puede producir una corriente elevada y disparar la protección.', 'No rearme repetidamente ni manipules el tablero. Solicita a un electricista que localice y repare la falla antes de energizar.', 'Alto'),
    ('Instalación domiciliaria', 'Conexión floja o recalentamiento en tablero/toma', 'Una conexión de alta resistencia puede causar parpadeos, zumbido, calor u olor a aislante.', 'Aléjate de la zona caliente, corta la energía solo si es seguro y solicita atención urgente de un electricista.', 'Alto'),
    ('Instalación domiciliaria', 'Interrupción de suministro de la red', 'Un corte general en la zona puede deberse al suministro externo y no a una falla interna de la vivienda.', 'Confirma si afecta a vecinos y consulta a la distribuidora. No abras ni manipules el medidor o acometida.', 'Bajo'),
    ('Instalación domiciliaria', 'Falla localizada en circuito o conexión de neutro', 'La pérdida de tensión en una zona puede originarse en una protección disparada o una conexión defectuosa.', 'No desmontes tomas ni tablero. Si hay parpadeos, olor, calor o zumbido, corta la energía si es seguro y llama a un electricista.', 'Alto')
) AS d(equipo, titulo, causa, solucion, riesgo)
JOIN equipos e ON e.nombre = d.equipo
WHERE NOT EXISTS (
    SELECT 1 FROM diagnosticos x WHERE x.equipo_id = e.id AND x.titulo_falla = d.titulo
);

-- Reglas de la ducha eléctrica (se conservan los diagnósticos y síntomas iniciales).
INSERT INTO reglas_condiciones (diagnostico_id, pregunta_id, respuesta_esperada, peso)
SELECT d.id, p.id, r.respuesta, r.peso
FROM (VALUES
    ('Ducha eléctrica', 'Resistencia calefactora abierta o quemada', '¿El agua sale totalmente fría en todas las posiciones del selector?', 'SI', 5),
    ('Ducha eléctrica', 'Resistencia calefactora abierta o quemada', '¿Al abrir el agua o encender el interruptor salta la llave térmica o disyuntor?', 'NO', 3),
    ('Ducha eléctrica', 'Resistencia calefactora abierta o quemada', '¿Se escucha o percibe chisporroteo, zumbido o olor a plástico/aislante quemado?', 'NO', 2),
    ('Ducha eléctrica', 'Cortocircuito o derivación a tierra por humedad/aislación dañada', '¿Al abrir el agua o encender el interruptor salta la llave térmica o disyuntor?', 'SI', 5),
    ('Ducha eléctrica', 'Cortocircuito o derivación a tierra por humedad/aislación dañada', '¿Se escucha o percibe chisporroteo, zumbido o olor a plástico/aislante quemado?', 'SI', 3),
    ('Ducha eléctrica', 'Falso contacto o recalentamiento en bornera/conexiones', '¿Se escucha o percibe chisporroteo, zumbido o olor a plástico/aislante quemado?', 'SI', 4),
    ('Ducha eléctrica', 'Falso contacto o recalentamiento en bornera/conexiones', '¿El flujo de agua de la ducha es muy débil o está parcialmente obstruido?', 'SI', 2),
    ('Ducha eléctrica', 'Falso contacto o recalentamiento en bornera/conexiones', '¿Al abrir el agua o encender el interruptor salta la llave térmica o disyuntor?', 'NO', 2),
    ('Secadora de cabello', 'Falla de alimentación, cable o interruptor', '¿La secadora no enciende en ninguna posición del interruptor?', 'SI', 5),
    ('Secadora de cabello', 'Falla de alimentación, cable o interruptor', '¿El enchufe o el cable se calienta, está dañado o huele a quemado?', 'NO', 2),
    ('Secadora de cabello', 'Resistencia calefactora o selector térmico averiado', '¿Sale aire, pero no se calienta en ninguna posición de temperatura?', 'SI', 5),
    ('Secadora de cabello', 'Resistencia calefactora o selector térmico averiado', '¿El ventilador deja de girar o gira con dificultad mientras está encendida?', 'NO', 2),
    ('Secadora de cabello', 'Motor o ventilador obstruido/averiado', '¿El ventilador deja de girar o gira con dificultad mientras está encendida?', 'SI', 5),
    ('Secadora de cabello', 'Motor o ventilador obstruido/averiado', '¿El caudal de aire es débil o la rejilla/filtro visible tiene pelusa acumulada?', 'SI', 3),
    ('Secadora de cabello', 'Motor o ventilador obstruido/averiado', '¿Sale aire, pero no se calienta en ninguna posición de temperatura?', 'NO', 2),
    ('Secadora de cabello', 'Protección térmica actuando por obstrucción', '¿La secadora se apaga después de funcionar unos minutos y vuelve tras enfriarse?', 'SI', 5),
    ('Secadora de cabello', 'Protección térmica actuando por obstrucción', '¿El caudal de aire es débil o la rejilla/filtro visible tiene pelusa acumulada?', 'SI', 4),
    ('Secadora de cabello', 'Cable, enchufe o conexión interna recalentada', '¿El enchufe o el cable se calienta, está dañado o huele a quemado?', 'SI', 6),
    ('Secadora de cabello', 'Cable, enchufe o conexión interna recalentada', '¿La secadora no enciende en ninguna posición del interruptor?', 'NO', 1),
    ('Instalación domiciliaria', 'Sobrecarga del circuito', '¿La protección se dispara cuando funcionan varios aparatos de alto consumo a la vez?', 'SI', 5),
    ('Instalación domiciliaria', 'Sobrecarga del circuito', '¿La protección eléctrica se dispara inmediatamente al rearmarla, incluso sin conectar cargas nuevas?', 'NO', 2),
    ('Instalación domiciliaria', 'Fuga a tierra en aparato o circuito', '¿El disyuntor diferencial se dispara al usar un aparato o circuito específico?', 'SI', 5),
    ('Instalación domiciliaria', 'Fuga a tierra en aparato o circuito', '¿La protección se dispara cuando funcionan varios aparatos de alto consumo a la vez?', 'NO', 2),
    ('Instalación domiciliaria', 'Cortocircuito o falla en un circuito', '¿La protección eléctrica se dispara inmediatamente al rearmarla, incluso sin conectar cargas nuevas?', 'SI', 5),
    ('Instalación domiciliaria', 'Cortocircuito o falla en un circuito', '¿El corte afecta solo a una zona o a un circuito, mientras el resto de la vivienda tiene energía?', 'SI', 3),
    ('Instalación domiciliaria', 'Conexión floja o recalentamiento en tablero/toma', '¿Las luces parpadean o algunas tomas pierden tensión de forma intermitente?', 'SI', 4),
    ('Instalación domiciliaria', 'Conexión floja o recalentamiento en tablero/toma', '¿Hay olor a quemado, zumbido, chispas o una placa/toma visiblemente caliente?', 'SI', 6),
    ('Instalación domiciliaria', 'Interrupción de suministro de la red', '¿Se quedó sin suministro toda la vivienda y también hay cortes en viviendas cercanas?', 'SI', 5),
    ('Instalación domiciliaria', 'Interrupción de suministro de la red', '¿El corte afecta solo a una zona o a un circuito, mientras el resto de la vivienda tiene energía?', 'NO', 3),
    ('Instalación domiciliaria', 'Falla localizada en circuito o conexión de neutro', '¿El corte afecta solo a una zona o a un circuito, mientras el resto de la vivienda tiene energía?', 'SI', 4),
    ('Instalación domiciliaria', 'Falla localizada en circuito o conexión de neutro', '¿Las luces parpadean o algunas tomas pierden tensión de forma intermitente?', 'SI', 3),
    ('Instalación domiciliaria', 'Falla localizada en circuito o conexión de neutro', '¿Hay olor a quemado, zumbido, chispas o una placa/toma visiblemente caliente?', 'NO', 2)
) AS r(equipo, diagnostico, pregunta, respuesta, peso)
JOIN equipos e ON e.nombre = r.equipo
JOIN diagnosticos d ON d.equipo_id = e.id AND d.titulo_falla = r.diagnostico
JOIN preguntas p ON p.equipo_id = e.id AND p.texto_pregunta = r.pregunta
ON CONFLICT (diagnostico_id, pregunta_id) DO UPDATE
SET respuesta_esperada = EXCLUDED.respuesta_esperada, peso = EXCLUDED.peso;

CREATE INDEX IF NOT EXISTS idx_preguntas_equipo_id ON preguntas(equipo_id);
CREATE INDEX IF NOT EXISTS idx_diagnosticos_equipo_id ON diagnosticos(equipo_id);
CREATE INDEX IF NOT EXISTS idx_reglas_diagnostico_id ON reglas_condiciones(diagnostico_id);
CREATE INDEX IF NOT EXISTS idx_historial_fecha_consulta ON historial_consultas(fecha_consulta DESC);

-- Verificación: cada diagnóstico debe contar con reglas, y cada regla debe pertenecer
-- a preguntas y diagnósticos del mismo equipo. La primera consulta debe devolver cero filas.
SELECT e.nombre AS equipo, d.titulo_falla AS diagnostico
FROM diagnosticos d
JOIN equipos e ON e.id = d.equipo_id
WHERE NOT EXISTS (
    SELECT 1 FROM reglas_condiciones r WHERE r.diagnostico_id = d.id
)
ORDER BY e.nombre, d.titulo_falla;

SELECT e.nombre AS equipo,
       COUNT(DISTINCT d.id) AS diagnosticos,
       COUNT(r.id) AS reglas,
       COUNT(DISTINCT p.id) AS preguntas_con_regla
FROM equipos e
LEFT JOIN diagnosticos d ON d.equipo_id = e.id
LEFT JOIN reglas_condiciones r ON r.diagnostico_id = d.id
LEFT JOIN preguntas p ON p.id = r.pregunta_id
GROUP BY e.id, e.nombre
ORDER BY e.id;