SET client_encoding = 'UTF8';

DO $$
BEGIN
    IF (
        SELECT pg_encoding_to_char(encoding)
        FROM pg_database
        WHERE datname = current_database()
    ) <> 'UTF8' THEN
        RAISE EXCEPTION 'La base de datos debe usar codificación UTF8.';
    END IF;
END;
$$;

BEGIN;

CREATE TEMP TABLE inicio_temporal (id INT) ON COMMIT DROP;
DROP TABLE pg_temp.inicio_temporal;

CREATE OR REPLACE FUNCTION pg_temp.normalizar_mojibake(text)
RETURNS text
LANGUAGE plpgsql
IMMUTABLE
AS $$
DECLARE
    valor text := $1;
BEGIN
    valor := replace(valor, chr(195) || chr(131) || chr(194) || chr(161), chr(195) || chr(161));
    valor := replace(valor, chr(195) || chr(131) || chr(194) || chr(169), chr(195) || chr(169));
    valor := replace(valor, chr(195) || chr(131) || chr(194) || chr(173), chr(195) || chr(173));
    valor := replace(valor, chr(195) || chr(131) || chr(194) || chr(179), chr(195) || chr(179));
    valor := replace(valor, chr(195) || chr(131) || chr(194) || chr(186), chr(195) || chr(186));
    valor := replace(valor, chr(195) || chr(131) || chr(194) || chr(177), chr(195) || chr(177));
    valor := replace(valor, chr(195) || chr(129), chr(193));
    valor := replace(valor, chr(195) || chr(161), chr(225));
    valor := replace(valor, chr(195) || chr(169), chr(233));
    valor := replace(valor, chr(195) || chr(173), chr(237));
    valor := replace(valor, chr(195) || chr(179), chr(243));
    valor := replace(valor, chr(195) || chr(186), chr(250));
    valor := replace(valor, chr(195) || chr(177), chr(241));
    valor := replace(valor, chr(195) || chr(137), chr(201));
    valor := replace(valor, chr(195) || chr(141), chr(205));
    valor := replace(valor, chr(195) || chr(147), chr(211));
    valor := replace(valor, chr(195) || chr(154), chr(218));
    valor := replace(valor, chr(195) || chr(145), chr(209));
    valor := replace(valor, chr(194) || chr(191), chr(191));
    valor := replace(valor, chr(194) || chr(161), chr(161));
    valor := replace(valor, chr(194) || chr(186), chr(186));
    valor := replace(valor, chr(194) || chr(170), chr(170));
    valor := replace(valor, chr(194), '');
    valor := replace(valor, chr(65533), '');
    RETURN valor;
END;
$$;

CREATE TABLE IF NOT EXISTS equipos (
    id SERIAL PRIMARY KEY,
    nombre VARCHAR(100) NOT NULL UNIQUE,
    descripcion TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS preguntas (
    id SERIAL PRIMARY KEY,
    equipo_id INT NOT NULL REFERENCES equipos(id) ON DELETE CASCADE,
    texto_pregunta TEXT NOT NULL,
    ayuda_visual TEXT
);

CREATE TABLE IF NOT EXISTS diagnosticos (
    id SERIAL PRIMARY KEY,
    equipo_id INT NOT NULL REFERENCES equipos(id) ON DELETE CASCADE,
    titulo_falla VARCHAR(150) NOT NULL,
    causa_probable TEXT NOT NULL,
    solucion_sugerida TEXT NOT NULL,
    nivel_riesgo VARCHAR(30) DEFAULT 'Medio'
);

CREATE TABLE IF NOT EXISTS reglas_condiciones (
    id SERIAL PRIMARY KEY,
    diagnostico_id INT NOT NULL REFERENCES diagnosticos(id) ON DELETE CASCADE,
    pregunta_id INT NOT NULL REFERENCES preguntas(id) ON DELETE CASCADE,
    respuesta_esperada VARCHAR(10) NOT NULL
        CHECK (respuesta_esperada IN ('SI', 'NO', 'NO_SE')),
    peso INT NOT NULL DEFAULT 1,
    UNIQUE (diagnostico_id, pregunta_id)
);

CREATE TABLE IF NOT EXISTS historial_consultas (
    id SERIAL PRIMARY KEY,
    equipo_id INT NOT NULL REFERENCES equipos(id),
    diagnostico_id INT REFERENCES diagnosticos(id),
    porcentaje_certeza NUMERIC(5,2) NOT NULL,
    respuestas_json JSONB NOT NULL,
    fecha_consulta TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);

DROP INDEX IF EXISTS uq_diagnosticos_equipo_titulo;
DROP INDEX IF EXISTS uq_preguntas_equipo_texto;

-- Canoniza nombres de equipos corruptos y conserva las referencias existentes.
CREATE TEMP TABLE equipos_canonicos ON COMMIT DROP AS
SELECT id,
       pg_temp.normalizar_mojibake(nombre) AS nombre_limpio,
       MIN(id) OVER (
           PARTITION BY pg_temp.normalizar_mojibake(nombre)
       ) AS id_canonico
FROM equipos;

UPDATE preguntas p
SET equipo_id = c.id_canonico
FROM equipos_canonicos c
WHERE p.equipo_id = c.id AND c.id <> c.id_canonico;

UPDATE diagnosticos d
SET equipo_id = c.id_canonico
FROM equipos_canonicos c
WHERE d.equipo_id = c.id AND c.id <> c.id_canonico;

UPDATE historial_consultas h
SET equipo_id = c.id_canonico
FROM equipos_canonicos c
WHERE h.equipo_id = c.id AND c.id <> c.id_canonico;

DELETE FROM equipos e
USING equipos_canonicos c
WHERE e.id = c.id AND c.id <> c.id_canonico;

UPDATE equipos
SET nombre = pg_temp.normalizar_mojibake(nombre),
    descripcion = pg_temp.normalizar_mojibake(descripcion);
UPDATE preguntas
SET texto_pregunta = pg_temp.normalizar_mojibake(texto_pregunta),
    ayuda_visual = pg_temp.normalizar_mojibake(ayuda_visual);
UPDATE diagnosticos
SET titulo_falla = pg_temp.normalizar_mojibake(titulo_falla),
    causa_probable = pg_temp.normalizar_mojibake(causa_probable),
    solucion_sugerida = pg_temp.normalizar_mojibake(solucion_sugerida),
    nivel_riesgo = pg_temp.normalizar_mojibake(nivel_riesgo);

INSERT INTO equipos (nombre, descripcion) VALUES
    ('Ducha eléctrica', 'Guía segura para identificar fallas de calentamiento, flujo de agua, protecciones y conexiones.'),
    ('Secadora de cabello', 'Guía para revisar fallas de alimentación, motor, flujo de aire, calefacción y protección térmica.'),
    ('Instalación domiciliaria', 'Orientación ante disparos de protecciones, cortes, recalentamientos y variaciones de tensión.')
ON CONFLICT (nombre) DO UPDATE
SET descripcion = EXCLUDED.descripcion;

-- El historial conserva sus diagnósticos; solo se renueva la base de preguntas y reglas.
DELETE FROM reglas_condiciones r
USING diagnosticos d, equipos e
WHERE r.diagnostico_id = d.id
  AND d.equipo_id = e.id
  AND e.nombre IN ('Ducha eléctrica', 'Secadora de cabello', 'Instalación domiciliaria');

DELETE FROM preguntas p
USING equipos e
WHERE p.equipo_id = e.id
  AND e.nombre IN ('Ducha eléctrica', 'Secadora de cabello', 'Instalación domiciliaria');

-- Si había diagnósticos repetidos, conserva uno y redirige el historial antes de depurar.
CREATE TEMP TABLE diagnosticos_canonicos ON COMMIT DROP AS
SELECT id,
       MIN(id) OVER (PARTITION BY equipo_id, titulo_falla) AS id_canonico
FROM diagnosticos;

UPDATE historial_consultas h
SET diagnostico_id = c.id_canonico
FROM diagnosticos_canonicos c
WHERE h.diagnostico_id = c.id AND c.id <> c.id_canonico;

DELETE FROM reglas_condiciones r
USING diagnosticos_canonicos c
WHERE r.diagnostico_id = c.id AND c.id <> c.id_canonico;

DELETE FROM diagnosticos d
USING diagnosticos_canonicos c
WHERE d.id = c.id AND c.id <> c.id_canonico;

-- Depura preguntas duplicadas ajenas a las semillas sin perder claves foráneas válidas.
CREATE TEMP TABLE preguntas_canonicas ON COMMIT DROP AS
SELECT id,
       MIN(id) OVER (PARTITION BY equipo_id, texto_pregunta) AS id_canonico
FROM preguntas;

DELETE FROM reglas_condiciones r
USING preguntas_canonicas c
WHERE r.pregunta_id = c.id AND c.id <> c.id_canonico;

DELETE FROM preguntas p
USING preguntas_canonicas c
WHERE p.id = c.id AND c.id <> c.id_canonico;

CREATE UNIQUE INDEX IF NOT EXISTS uq_diagnosticos_equipo_titulo
    ON diagnosticos (equipo_id, titulo_falla);
CREATE UNIQUE INDEX IF NOT EXISTS uq_preguntas_equipo_texto
    ON preguntas (equipo_id, texto_pregunta);

CREATE TEMP TABLE semillas_diagnosticos (
    equipo TEXT NOT NULL,
    titulo TEXT NOT NULL,
    causa TEXT NOT NULL,
    solucion TEXT NOT NULL,
    riesgo TEXT NOT NULL
) ON COMMIT DROP;

INSERT INTO semillas_diagnosticos (equipo, titulo, causa, solucion, riesgo) VALUES
('Ducha eléctrica', 'Resistencia calefactora abierta o deteriorada',
 'El elemento de nicrom puede estar cortado o degradado por uso, sarro o funcionamiento con caudal insuficiente.',
 '1. Deja de usar la ducha y corta su circuito desde el tablero si puedes hacerlo sin acercarte a humedad o partes calientes. 2. Pide a un electricista que compruebe continuidad, aislamiento, puesta a tierra y compatibilidad del repuesto. 3. No desmontes ni energices la ducha para probarla.',
 'Alto'),
('Ducha eléctrica', 'Selector o contactos internos desgastados',
 'El calor disponible solo en una posición o los cambios inestables pueden deberse a contactos internos deteriorados o a un selector defectuoso.',
 '1. Suspende el uso si hay variaciones bruscas, olor o ruido. 2. Solicita que un técnico revise selector, contactos y bornes con el circuito aislado. 3. Sustituye las piezas dañadas por repuestos compatibles; no hagas puentes.',
 'Alto'),
('Ducha eléctrica', 'Cortocircuito o fuga de corriente a tierra',
 'La humedad, el aislamiento dañado o una resistencia averiada pueden causar disparo de la protección, cosquilleo o derivación a tierra.',
 '1. No vuelvas a usar la ducha ni rearme repetidamente la protección. 2. Corta la alimentación desde un punto seco y seguro. 3. Solicita revisión urgente de aislamiento, diferencial, conductor de protección y puesta a tierra; nunca anules protecciones.',
 'Alto'),
('Ducha eléctrica', 'Caudal insuficiente o sarro con sobrecalentamiento',
 'Un flujo bajo u obstruido reduce la refrigeración del elemento calefactor y puede provocar sobretemperatura o disparo térmico.',
 '1. Apaga la ducha y corta la alimentación antes de cualquier limpieza exterior. 2. Revisa únicamente el cabezal desmontable conforme al manual, sin tocar conexiones. 3. Si el caudal no se normaliza o la protección actúa, solicita revisión técnica antes de volver a usarla.',
 'Alto'),
('Ducha eléctrica', 'Bornera o cableado recalentado',
 'Bornes flojos, sulfatados, conductores inadecuados o contactos deteriorados producen calentamiento localizado, chisporroteo y riesgo de incendio.',
 '1. Suspende el uso; ante humo o chispas, aléjate y corta la energía solo si es seguro. 2. No toques la bornera ni el cableado. 3. Un electricista debe revisar terminales, sección de conductores, protección y potencia del equipo, y reemplazar componentes dañados.',
 'Alto'),
('Secadora de cabello', 'Falla de alimentación, cable o interruptor',
 'Si no enciende ni produce ruido, puede haber falta de alimentación, un cable o enchufe abierto, un interruptor averiado o un fusible térmico abierto.',
 '1. Desenchúfala. 2. Comprueba el tomacorriente con un equipo en buen estado y solo si el lugar está seco. 3. Si la secadora sigue sin funcionar o el cable está dañado, no la abras: reemplázala o llévala a servicio técnico.',
 'Medio'),
('Secadora de cabello', 'Circuito de calefacción abierto',
 'Si el motor sopla pero no calienta, puede estar abierta la resistencia de nicrom, el termostato/fusible térmico de seguridad o el diodo rectificador. Estos elementos requieren comprobación técnica para distinguir la causa.',
 '1. Desenchufa el aparato y deja que se enfríe. 2. No lo abras ni puentes el termostato o fusible. 3. Un técnico debe comprobar continuidad de la resistencia, termostato, fusible y diodo, y usar repuestos especificados por el fabricante.',
 'Medio'),
('Secadora de cabello', 'Motor, bujes o ventilador trabados',
 'Un ventilador bloqueado, pelusa interna, bujes secos o un motor desgastado puede impedir el giro o reducir mucho el caudal de aire.',
 '1. Desenchufa y deja enfriar. 2. Limpia solo las rejillas exteriores según el manual; no introduzcas objetos ni abras la carcasa. 3. Si el motor no gira, hace ruido o el flujo sigue débil, solicita servicio técnico y no la uses.',
 'Medio'),
('Secadora de cabello', 'Sobrecalentamiento por flujo de aire obstruido',
 'La pelusa en la entrada o salida restringe el flujo; la protección térmica puede apagar el aparato y permitir que vuelva a funcionar al enfriarse.',
 '1. Desenchufa y espera a que se enfríe por completo. 2. Limpia las rejillas accesibles según las instrucciones del fabricante. 3. Si vuelve a apagarse, no repitas ciclos: requiere revisión del flujo y de la protección térmica.',
 'Medio'),
('Secadora de cabello', 'Cable, enchufe o conexión recalentada',
 'Un cable, enchufe o contacto deteriorado puede calentarse, chispear o producir olor a aislante quemado, con riesgo de descarga e incendio.',
 '1. Desenchúfala solo si puedes hacerlo sin tocar una parte caliente o dañada; si hay humo o chispas, aléjate y corta la energía desde un punto seguro. 2. No vuelvas a conectarla. 3. Reemplaza el equipo o solicita servicio técnico autorizado.',
 'Alto'),
('Instalación domiciliaria', 'Cortocircuito en un circuito o aparato',
 'Una fase y un neutro en contacto, un conductor dañado o un aparato averiado pueden hacer disparar rápidamente la llave térmica.',
 '1. No rearme repetidamente ni retire tapas del tablero. 2. Deja desconectados los equipos implicados solo si sus enchufes están accesibles y secos. 3. Solicita a un electricista que localice el cortocircuito y verifique conductores y protección antes de reenergizar.',
 'Alto'),
('Instalación domiciliaria', 'Sobrecarga del circuito',
 'La suma de aparatos de alto consumo puede superar la capacidad del circuito y provocar el disparo de la llave térmica.',
 '1. Apaga y desconecta cargas de alto consumo sin tocar partes calientes. 2. No sustituyas la protección por otra de mayor amperaje. 3. Pide a un electricista que verifique distribución de cargas, sección de conductores y capacidad de la protección.',
 'Alto'),
('Instalación domiciliaria', 'Fuga a tierra en aparato o instalación',
 'El disparo del diferencial asociado a un equipo o zona suele indicar corriente de fuga por humedad, aislamiento deteriorado o un aparato defectuoso.',
 '1. Deja de usar y desconecta el aparato sospechoso solo si es seguro y está seco. 2. No anules el diferencial ni la puesta a tierra. 3. Solicita medición profesional de aislamiento y reparación antes de reconectar.',
 'Alto'),
('Instalación domiciliaria', 'Falla localizada en toma, lámpara o circuito',
 'La falta de energía en un punto o una zona puede deberse a una conexión floja, un borne defectuoso, un conductor cortado o una protección disparada.',
 '1. No desmontes tomacorrientes, interruptores ni tablero. 2. Si el resto de la vivienda funciona, informa qué puntos están sin energía. 3. Un electricista debe localizar la interrupción y revisar conexiones y protecciones.',
 'Alto'),
('Instalación domiciliaria', 'Interrupción del suministro o falla en acometida/medidor',
 'La pérdida de energía en toda la vivienda, especialmente si también afecta a vecinos, puede originarse en la red. Si solo afecta a la vivienda, puede existir una falla de acometida o medidor.',
 '1. Comprueba desde un lugar seguro si hay suministro en viviendas cercanas y consulta a la distribuidora. 2. No abras ni manipules el medidor, la acometida o el tablero. 3. Si el corte afecta solo a tu vivienda, contacta a la distribuidora y a un electricista autorizado.',
 'Alto'),
('Instalación domiciliaria', 'Conexión floja o recalentamiento en toma/tablero',
 'Una conexión de alta resistencia puede causar decoloración, calor, zumbido, olor a quemado o parpadeos localizados.',
 '1. No toques la toma o el tablero caliente. 2. Si puedes hacerlo desde un sitio seguro, corta el circuito; ante humo o chispas, aléjate y llama a emergencias. 3. Solicita atención urgente de un electricista para revisar bornes y reemplazar piezas dañadas.',
 'Alto'),
('Instalación domiciliaria', 'Caída de tensión o conexión de neutro defectuosa',
 'Luces que parpadean o bajan de intensidad bajo carga pueden indicar caída de tensión, conductores insuficientes o un neutro/conector defectuoso.',
 '1. Reduce el uso de cargas de alto consumo y no intentes medir en tomas abiertas. 2. Si el parpadeo afecta varias zonas o aparece olor/calor, corta la energía solo si es seguro. 3. Solicita una medición profesional de tensión bajo carga y revisión de conductores, neutro y conexiones.',
 'Alto');

INSERT INTO diagnosticos (equipo_id, titulo_falla, causa_probable, solucion_sugerida, nivel_riesgo)
SELECT e.id, s.titulo, s.causa, s.solucion, s.riesgo
FROM semillas_diagnosticos s
JOIN equipos e ON e.nombre = s.equipo
ON CONFLICT (equipo_id, titulo_falla) DO UPDATE
SET causa_probable = EXCLUDED.causa_probable,
    solucion_sugerida = EXCLUDED.solucion_sugerida,
    nivel_riesgo = EXCLUDED.nivel_riesgo;

DELETE FROM diagnosticos d
USING equipos e
WHERE d.equipo_id = e.id
  AND e.nombre IN ('Ducha eléctrica', 'Secadora de cabello', 'Instalación domiciliaria')
  AND NOT EXISTS (
      SELECT 1
      FROM semillas_diagnosticos s
      WHERE s.equipo = e.nombre AND s.titulo = d.titulo_falla
  )
  AND NOT EXISTS (
      SELECT 1 FROM historial_consultas h WHERE h.diagnostico_id = d.id
  );

INSERT INTO preguntas (equipo_id, texto_pregunta, ayuda_visual)
SELECT e.id, q.texto, q.ayuda
FROM (VALUES
    ('Ducha eléctrica', '¿El agua sale fría en todas las posiciones del selector?', 'Observa el resultado desde una posición segura, con el flujo normal. No toques el cuerpo ni conexiones de la ducha.'),
    ('Ducha eléctrica', '¿El agua calienta solo en una posición o el selector cambia el calor de forma irregular?', 'Compara únicamente las posiciones de uso normal. Si hay saltos, ruido u olor, apaga y deja de usarla; no manipules el selector interno.'),
    ('Ducha eléctrica', '¿La llave térmica se dispara inmediatamente al iniciar la ducha?', 'No rearme repetidamente. Observa qué protección actuó desde una distancia segura y deja la ducha fuera de servicio.'),
    ('Ducha eléctrica', '¿El disyuntor diferencial se dispara al iniciar la ducha?', 'No lo rearme repetidamente. Observa desde una distancia segura qué protección actuó y deja la ducha fuera de servicio.'),
    ('Ducha eléctrica', '¿La protección se dispara después de varios minutos de uso?', 'Anota cuánto tarda y si el caudal era normal. No repitas la prueba para confirmarlo.'),
    ('Ducha eléctrica', '¿Percibes olor a quemado, chispas o chisporroteo cerca de la ducha o sus conexiones?', 'No te acerques ni toques superficies húmedas. Suspende el uso y corta la alimentación solo desde un punto seco y seguro.'),
    ('Ducha eléctrica', '¿El caudal de agua es débil o sale por menos orificios de lo habitual?', 'Observa el flujo sin abrir la ducha. La limpieza exterior del cabezal debe hacerse con la alimentación cortada y según el manual.'),
    ('Ducha eléctrica', '¿Sientes cosquilleo al tocar el agua, la grifería o partes cercanas?', 'Aléjate sin tocar más superficies y no uses la ducha. Corta la energía solo si el tablero está en un lugar seco y seguro; pide ayuda urgente.'),
    ('Ducha eléctrica', '¿Ves una fuga de agua desde el cuerpo de la ducha o cerca de conexiones?', 'No manipules la fuga ni las conexiones. Suspende el uso; si el agua alcanza partes eléctricas, aléjate y corta la energía desde un lugar seguro.'),
    ('Ducha eléctrica', '¿La temperatura fluctúa aunque el caudal de agua se mantenga estable?', 'Observa desde el control exterior. No desmontes ni ajustes contactos; apágala si hay cambios bruscos, olor o ruidos.'),
    ('Secadora de cabello', '¿La secadora no enciende ni hace ruido en ninguna posición?', 'Desenchúfala y comprueba el tomacorriente con otro aparato en buen estado, únicamente si el lugar está seco. No abras la secadora.'),
    ('Secadora de cabello', '¿El motor y el ventilador funcionan, pero no sale aire caliente?', 'Comprueba desde el exterior en una posición normal, sin bloquear rejillas. Si no calienta, desenchúfala; no abras el aparato.'),
    ('Secadora de cabello', '¿Calienta, pero no sopla o el flujo de aire es muy débil?', 'No acerques objetos a la salida. Desenchúfala y revisa solo si la rejilla exterior tiene pelusa visible.'),
    ('Secadora de cabello', '¿El ventilador no gira, gira con dificultad o hace un ruido anormal?', 'Desenchufa y deja enfriar. No introduzcas los dedos ni herramientas en las rejillas.'),
    ('Secadora de cabello', '¿Se apaga sola tras unos minutos y vuelve a funcionar después de enfriarse?', 'Desenchúfala y déjala enfriar. No repitas ciclos; anota si la entrada o salida de aire estaba obstruida.'),
    ('Secadora de cabello', '¿Hay olor a quemado, humo, chispas o chisporroteo?', 'Deja de usarla. Desenchúfala solo si es seguro y no hay partes calientes o dañadas; ante humo, aléjate y corta la energía desde un punto seguro.'),
    ('Secadora de cabello', '¿El cable o el enchufe está caliente, dañado o decolorado?', 'No vuelvas a conectarla ni toques una parte caliente. Desenchúfala solo si puedes hacerlo con seguridad y solicita servicio técnico.'),
    ('Secadora de cabello', '¿La entrada o salida de aire tiene pelusa u otra obstrucción visible?', 'Con la secadora desenchufada y fría, limpia solo las rejillas accesibles según el manual. No abras la carcasa ni uses objetos dentro.'),
    ('Instalación domiciliaria', '¿La llave térmica se dispara inmediatamente al conectar una carga o al intentar restablecer el circuito?', 'No intentes rearmarla varias veces. No retires la tapa del tablero; anota qué circuito o carga estaba en uso.'),
    ('Instalación domiciliaria', '¿La llave térmica se dispara cuando funcionan varios aparatos de alto consumo a la vez?', 'Anota qué cargas coincidían. Reduce el uso de esos equipos; no cambies ni puentes la protección.'),
    ('Instalación domiciliaria', '¿El disyuntor diferencial se dispara al usar un aparato o una zona específica?', 'No anules el diferencial ni la puesta a tierra. Deja de usar el equipo implicado y solicita una revisión profesional.'),
    ('Instalación domiciliaria', '¿Falta energía solo en un tomacorriente o una lámpara y los puntos cercanos sí funcionan?', 'Identifica los puntos afectados sin desmontar tapas ni tocar cables. Si hay olor, calor o chispas, aléjate y pide ayuda urgente.'),
    ('Instalación domiciliaria', '¿Falta energía en todo un circuito o una zona, pero el resto de la vivienda funciona?', 'Anota qué habitaciones o equipos están afectados. No abras el tablero ni manipules conductores.'),
    ('Instalación domiciliaria', '¿Se quedó sin energía toda la vivienda y también hay cortes en viviendas cercanas?', 'Comprueba desde un lugar seguro si el corte afecta a vecinos. Consulta a la distribuidora y no manipules acometida ni medidor.'),
    ('Instalación domiciliaria', '¿Toda la vivienda está sin energía, pero las viviendas cercanas sí tienen suministro?', 'Comprueba desde un lugar seguro si hay suministro en viviendas cercanas. No manipules el medidor, la acometida ni el tablero.'),
    ('Instalación domiciliaria', '¿Hay tomacorrientes, interruptores o partes del tablero calientes, decolorados o con olor a quemado?', 'No toques ni uses el punto afectado. Aléjate; corta la energía solo desde un lugar seguro y contacta urgentemente a un electricista.'),
    ('Instalación domiciliaria', '¿Las luces parpadean o bajan de intensidad cuando se enciende un aparato de alto consumo?', 'Observa si ocurre en una habitación o en toda la vivienda. No midas tomas expuestas; reduce la carga y solicita revisión.'),
    ('Instalación domiciliaria', '¿La tensión parece inestable en varios circuitos o las luces cambian mucho de brillo?', 'Apaga cargas de alto consumo si es seguro. Si el cambio es marcado, afecta toda la vivienda o hay olor/calor, corta la energía de forma segura y llama a un profesional.')
) AS q(equipo, texto, ayuda)
JOIN equipos e ON e.nombre = q.equipo;

INSERT INTO reglas_condiciones (diagnostico_id, pregunta_id, respuesta_esperada, peso)
SELECT d.id, p.id, r.respuesta, r.peso
FROM (VALUES
    ('Ducha eléctrica', 'Resistencia calefactora abierta o deteriorada', '¿El agua sale fría en todas las posiciones del selector?', 'SI', 5),
    ('Ducha eléctrica', 'Resistencia calefactora abierta o deteriorada', '¿La llave térmica se dispara inmediatamente al iniciar la ducha?', 'NO', 3),
    ('Ducha eléctrica', 'Resistencia calefactora abierta o deteriorada', '¿El disyuntor diferencial se dispara al iniciar la ducha?', 'NO', 3),
    ('Ducha eléctrica', 'Resistencia calefactora abierta o deteriorada', '¿El agua calienta solo en una posición o el selector cambia el calor de forma irregular?', 'NO', 2),
    ('Ducha eléctrica', 'Selector o contactos internos desgastados', '¿El agua calienta solo en una posición o el selector cambia el calor de forma irregular?', 'SI', 5),
    ('Ducha eléctrica', 'Selector o contactos internos desgastados', '¿La temperatura fluctúa aunque el caudal de agua se mantenga estable?', 'SI', 4),
    ('Ducha eléctrica', 'Selector o contactos internos desgastados', '¿El agua sale fría en todas las posiciones del selector?', 'NO', 2),
    ('Ducha eléctrica', 'Selector o contactos internos desgastados', '¿El disyuntor diferencial se dispara al iniciar la ducha?', 'NO', 3),
    ('Ducha eléctrica', 'Cortocircuito o fuga de corriente a tierra', '¿La llave térmica se dispara inmediatamente al iniciar la ducha?', 'SI', 5),
    ('Ducha eléctrica', 'Cortocircuito o fuga de corriente a tierra', '¿El disyuntor diferencial se dispara al iniciar la ducha?', 'SI', 6),
    ('Ducha eléctrica', 'Cortocircuito o fuga de corriente a tierra', '¿Sientes cosquilleo al tocar el agua, la grifería o partes cercanas?', 'SI', 6),
    ('Ducha eléctrica', 'Cortocircuito o fuga de corriente a tierra', '¿Ves una fuga de agua desde el cuerpo de la ducha o cerca de conexiones?', 'SI', 4),
    ('Ducha eléctrica', 'Cortocircuito o fuga de corriente a tierra', '¿Percibes olor a quemado, chispas o chisporroteo cerca de la ducha o sus conexiones?', 'SI', 3),
    ('Ducha eléctrica', 'Caudal insuficiente o sarro con sobrecalentamiento', '¿El caudal de agua es débil o sale por menos orificios de lo habitual?', 'SI', 5),
    ('Ducha eléctrica', 'Caudal insuficiente o sarro con sobrecalentamiento', '¿La protección se dispara después de varios minutos de uso?', 'SI', 4),
    ('Ducha eléctrica', 'Caudal insuficiente o sarro con sobrecalentamiento', '¿El agua sale fría en todas las posiciones del selector?', 'NO', 2),
    ('Ducha eléctrica', 'Caudal insuficiente o sarro con sobrecalentamiento', '¿El disyuntor diferencial se dispara al iniciar la ducha?', 'NO', 2),
    ('Ducha eléctrica', 'Bornera o cableado recalentado', '¿Percibes olor a quemado, chispas o chisporroteo cerca de la ducha o sus conexiones?', 'SI', 6),
    ('Ducha eléctrica', 'Bornera o cableado recalentado', '¿La temperatura fluctúa aunque el caudal de agua se mantenga estable?', 'SI', 3),
    ('Ducha eléctrica', 'Bornera o cableado recalentado', '¿La llave térmica se dispara inmediatamente al iniciar la ducha?', 'NO', 2),
    ('Ducha eléctrica', 'Bornera o cableado recalentado', '¿El disyuntor diferencial se dispara al iniciar la ducha?', 'NO', 2),
    ('Secadora de cabello', 'Falla de alimentación, cable o interruptor', '¿La secadora no enciende ni hace ruido en ninguna posición?', 'SI', 6),
    ('Secadora de cabello', 'Falla de alimentación, cable o interruptor', '¿El motor y el ventilador funcionan, pero no sale aire caliente?', 'NO', 3),
    ('Secadora de cabello', 'Circuito de calefacción abierto', '¿El motor y el ventilador funcionan, pero no sale aire caliente?', 'SI', 6),
    ('Secadora de cabello', 'Circuito de calefacción abierto', '¿La secadora no enciende ni hace ruido en ninguna posición?', 'NO', 3),
    ('Secadora de cabello', 'Motor, bujes o ventilador trabados', '¿Calienta, pero no sopla o el flujo de aire es muy débil?', 'SI', 5),
    ('Secadora de cabello', 'Motor, bujes o ventilador trabados', '¿El ventilador no gira, gira con dificultad o hace un ruido anormal?', 'SI', 6),
    ('Secadora de cabello', 'Motor, bujes o ventilador trabados', '¿El motor y el ventilador funcionan, pero no sale aire caliente?', 'NO', 2),
    ('Secadora de cabello', 'Sobrecalentamiento por flujo de aire obstruido', '¿Se apaga sola tras unos minutos y vuelve a funcionar después de enfriarse?', 'SI', 6),
    ('Secadora de cabello', 'Sobrecalentamiento por flujo de aire obstruido', '¿La entrada o salida de aire tiene pelusa u otra obstrucción visible?', 'SI', 5),
    ('Secadora de cabello', 'Sobrecalentamiento por flujo de aire obstruido', '¿Hay olor a quemado, humo, chispas o chisporroteo?', 'NO', 2),
    ('Secadora de cabello', 'Cable, enchufe o conexión recalentada', '¿El cable o el enchufe está caliente, dañado o decolorado?', 'SI', 6),
    ('Secadora de cabello', 'Cable, enchufe o conexión recalentada', '¿Hay olor a quemado, humo, chispas o chisporroteo?', 'SI', 5),
    ('Secadora de cabello', 'Cable, enchufe o conexión recalentada', '¿La secadora no enciende ni hace ruido en ninguna posición?', 'NO', 1),
    ('Instalación domiciliaria', 'Cortocircuito en un circuito o aparato', '¿La llave térmica se dispara inmediatamente al conectar una carga o al intentar restablecer el circuito?', 'SI', 6),
    ('Instalación domiciliaria', 'Cortocircuito en un circuito o aparato', '¿La llave térmica se dispara cuando funcionan varios aparatos de alto consumo a la vez?', 'NO', 2),
    ('Instalación domiciliaria', 'Cortocircuito en un circuito o aparato', '¿Falta energía en todo un circuito o una zona, pero el resto de la vivienda funciona?', 'SI', 3),
    ('Instalación domiciliaria', 'Sobrecarga del circuito', '¿La llave térmica se dispara cuando funcionan varios aparatos de alto consumo a la vez?', 'SI', 6),
    ('Instalación domiciliaria', 'Sobrecarga del circuito', '¿La llave térmica se dispara inmediatamente al conectar una carga o al intentar restablecer el circuito?', 'NO', 2),
    ('Instalación domiciliaria', 'Fuga a tierra en aparato o instalación', '¿El disyuntor diferencial se dispara al usar un aparato o una zona específica?', 'SI', 6),
    ('Instalación domiciliaria', 'Fuga a tierra en aparato o instalación', '¿La llave térmica se dispara cuando funcionan varios aparatos de alto consumo a la vez?', 'NO', 2),
    ('Instalación domiciliaria', 'Falla localizada en toma, lámpara o circuito', '¿Falta energía solo en un tomacorriente o una lámpara y los puntos cercanos sí funcionan?', 'SI', 5),
    ('Instalación domiciliaria', 'Falla localizada en toma, lámpara o circuito', '¿Falta energía en todo un circuito o una zona, pero el resto de la vivienda funciona?', 'SI', 4),
    ('Instalación domiciliaria', 'Falla localizada en toma, lámpara o circuito', '¿Se quedó sin energía toda la vivienda y también hay cortes en viviendas cercanas?', 'NO', 2),
    ('Instalación domiciliaria', 'Interrupción del suministro o falla en acometida/medidor', '¿Se quedó sin energía toda la vivienda y también hay cortes en viviendas cercanas?', 'SI', 6),
    ('Instalación domiciliaria', 'Interrupción del suministro o falla en acometida/medidor', '¿Toda la vivienda está sin energía, pero las viviendas cercanas sí tienen suministro?', 'SI', 5),
    ('Instalación domiciliaria', 'Interrupción del suministro o falla en acometida/medidor', '¿Falta energía solo en un tomacorriente o una lámpara y los puntos cercanos sí funcionan?', 'NO', 3),
    ('Instalación domiciliaria', 'Falla localizada en toma, lámpara o circuito', '¿Toda la vivienda está sin energía, pero las viviendas cercanas sí tienen suministro?', 'NO', 3),
    ('Instalación domiciliaria', 'Conexión floja o recalentamiento en toma/tablero', '¿Hay tomacorrientes, interruptores o partes del tablero calientes, decolorados o con olor a quemado?', 'SI', 7),
    ('Instalación domiciliaria', 'Conexión floja o recalentamiento en toma/tablero', '¿Las luces parpadean o bajan de intensidad cuando se enciende un aparato de alto consumo?', 'SI', 4),
    ('Instalación domiciliaria', 'Conexión floja o recalentamiento en toma/tablero', '¿Falta energía solo en un tomacorriente o una lámpara y los puntos cercanos sí funcionan?', 'SI', 2),
    ('Instalación domiciliaria', 'Caída de tensión o conexión de neutro defectuosa', '¿Las luces parpadean o bajan de intensidad cuando se enciende un aparato de alto consumo?', 'SI', 6),
    ('Instalación domiciliaria', 'Caída de tensión o conexión de neutro defectuosa', '¿La tensión parece inestable en varios circuitos o las luces cambian mucho de brillo?', 'SI', 6),
    ('Instalación domiciliaria', 'Caída de tensión o conexión de neutro defectuosa', '¿Hay tomacorrientes, interruptores o partes del tablero calientes, decolorados o con olor a quemado?', 'NO', 2)
) AS r(equipo, diagnostico, pregunta, respuesta, peso)
JOIN equipos e ON e.nombre = r.equipo
JOIN diagnosticos d ON d.equipo_id = e.id AND d.titulo_falla = r.diagnostico
JOIN preguntas p ON p.equipo_id = e.id AND p.texto_pregunta = r.pregunta
ON CONFLICT (diagnostico_id, pregunta_id) DO UPDATE
SET respuesta_esperada = EXCLUDED.respuesta_esperada,
    peso = EXCLUDED.peso;

CREATE INDEX IF NOT EXISTS idx_preguntas_equipo_id ON preguntas(equipo_id);
CREATE INDEX IF NOT EXISTS idx_diagnosticos_equipo_id ON diagnosticos(equipo_id);
CREATE INDEX IF NOT EXISTS idx_reglas_diagnostico_id ON reglas_condiciones(diagnostico_id);
CREATE INDEX IF NOT EXISTS idx_historial_fecha_consulta
    ON historial_consultas(fecha_consulta DESC);

SELECT e.nombre AS equipo,
       COUNT(DISTINCT p.id) AS preguntas,
       COUNT(DISTINCT d.id) AS diagnosticos,
       COUNT(DISTINCT r.id) AS reglas
FROM equipos e
LEFT JOIN preguntas p ON p.equipo_id = e.id
LEFT JOIN diagnosticos d
    ON d.equipo_id = e.id
   AND EXISTS (
       SELECT 1
       FROM semillas_diagnosticos s
       WHERE s.equipo = e.nombre AND s.titulo = d.titulo_falla
   )
LEFT JOIN reglas_condiciones r ON r.diagnostico_id = d.id
WHERE e.nombre IN ('Ducha eléctrica', 'Secadora de cabello', 'Instalación domiciliaria')
GROUP BY e.id, e.nombre
ORDER BY e.id;

SELECT d.titulo_falla AS diagnostico_sin_reglas
FROM diagnosticos d
JOIN equipos e ON e.id = d.equipo_id
WHERE e.nombre IN ('Ducha eléctrica', 'Secadora de cabello', 'Instalación domiciliaria')
  AND EXISTS (
      SELECT 1
      FROM semillas_diagnosticos s
      WHERE s.equipo = e.nombre AND s.titulo = d.titulo_falla
  )
  AND NOT EXISTS (
      SELECT 1 FROM reglas_condiciones r WHERE r.diagnostico_id = d.id
  )
ORDER BY d.titulo_falla;

COMMIT;
