-- ============================================================================
-- MODELO FISICO DW FUTBOL  (V2)  -  PostgreSQL
-- Sincronizado con el DFM V19 y el modelo logico (V9 + equipo Propio/Rival)
--
-- Criterios de diseno
--   SCD1 (sobrescribir, sin historial):  dim_arbitro, dim_entrenador
--        -> PK = identificador natural de la fuente (no hay clave sustituta)
--   SCD2 (con historial):                dim_equipo, dim_estadio, dim_competicion, dim_jugador
--        -> clave sustituta (SERIAL) + version, fecha_inicio, fecha_fin
--   Dimensiones sin historial con clave propia: dim_fecha, dim_instante,
--        dim_coordenada, dim_posicion
--   Junk: dim_junk_jugada (tipo de evento + patron de juego + bajo presion)
-- ============================================================================

-- Para recrear el esquema desde cero (borra todos los datos):
DROP TABLE IF EXISTS hecho_jugada_partido, hecho_partido,
    dim_junk_jugada, dim_posicion, dim_coordenada, dim_instante, dim_fecha,
    dim_jugador, dim_competicion, dim_estadio, dim_equipo,
    dim_entrenador, dim_arbitro CASCADE;

-- ----------------------------------------------------------------------------
-- DIMENSIONES SCD1
-- ----------------------------------------------------------------------------

CREATE TABLE dim_arbitro (
    id_arbitro       INTEGER PRIMARY KEY,
    nombre           VARCHAR(100),
    fecha_nacimiento DATE,
    sexo             VARCHAR(20),
    nacionalidad     VARCHAR(50)
);

CREATE TABLE dim_entrenador (
    id_entrenador    INTEGER PRIMARY KEY,
    nombre           VARCHAR(100),
    fecha_nacimiento DATE,
    nacionalidad     VARCHAR(50),
    rango_edad       VARCHAR(20)
);

-- ----------------------------------------------------------------------------
-- DIMENSIONES SCD2
-- ----------------------------------------------------------------------------

CREATE TABLE dim_equipo (
    id_equipo_sk  SERIAL PRIMARY KEY,
    id_equipo     INTEGER NOT NULL,
    nombre        VARCHAR(100),
    fundacion     SMALLINT,
    ciudad        VARCHAR(50),
    id_entrenador INTEGER,
    version       INTEGER NOT NULL DEFAULT 1,
    fecha_inicio  DATE NOT NULL,
    fecha_fin     DATE,
    CONSTRAINT uq_equipo_version UNIQUE (id_equipo, version),
    CONSTRAINT fk_equipo_entrenador
        FOREIGN KEY (id_entrenador) REFERENCES dim_entrenador (id_entrenador)
);

CREATE TABLE dim_estadio (
    id_estadio_sk SERIAL PRIMARY KEY,
    id_estadio    INTEGER NOT NULL,
    nombre        VARCHAR(100),
    aforo         INTEGER,
    pais          VARCHAR(50),
    version       INTEGER NOT NULL DEFAULT 1,
    fecha_inicio  DATE NOT NULL,
    fecha_fin     DATE,
    CONSTRAINT uq_estadio_version UNIQUE (id_estadio, version)
);

CREATE TABLE dim_competicion (
    id_competicion_sk SERIAL PRIMARY KEY,
    id_competicion    INTEGER NOT NULL,
    nombre            VARCHAR(100),
    tipo              VARCHAR(50),
    num_participantes INTEGER,
    pais              VARCHAR(50),
    version           INTEGER NOT NULL DEFAULT 1,
    fecha_inicio      DATE NOT NULL,
    fecha_fin         DATE,
    CONSTRAINT uq_competicion_version UNIQUE (id_competicion, version)
);

CREATE TABLE dim_jugador (
    id_jugador_sk    SERIAL PRIMARY KEY,
    id_jugador       INTEGER NOT NULL,
    nombre           VARCHAR(100),
    fecha_nacimiento DATE,
    rango_edad       VARCHAR(20),
    nacionalidad     VARCHAR(50),
    valor            NUMERIC(15,2),
    apodo            VARCHAR(100),
    pierna_buena     VARCHAR(20),
    altura           SMALLINT,
    version          INTEGER NOT NULL DEFAULT 1,
    fecha_inicio     DATE NOT NULL,
    fecha_fin        DATE,
    CONSTRAINT uq_jugador_version UNIQUE (id_jugador, version)
);

-- ----------------------------------------------------------------------------
-- FILA 0 "DESCONOCIDO" de las dimensiones SCD2
-- Hop (Dimension lookup/update) comprueba al arrancar si existe la clave 0 y, si no,
-- intenta crearla solo con (sk, version): falla con las columnas NOT NULL.
-- Al crearla aqui, Hop la encuentra y no inserta nada. Los hechos sin dimension
-- (lookup fallido) pueden apuntar a la clave 0 en lugar de quedar en NULL.
-- ----------------------------------------------------------------------------

INSERT INTO dim_equipo      (id_equipo_sk, id_equipo, nombre, version, fecha_inicio, fecha_fin)
VALUES (0, 0, 'Desconocido', 1, DATE '1900-01-01', NULL);
INSERT INTO dim_estadio     (id_estadio_sk, id_estadio, nombre, version, fecha_inicio, fecha_fin)
VALUES (0, 0, 'Desconocido', 1, DATE '1900-01-01', NULL);
INSERT INTO dim_competicion (id_competicion_sk, id_competicion, nombre, version, fecha_inicio, fecha_fin)
VALUES (0, 0, 'Desconocido', 1, DATE '1900-01-01', NULL);
INSERT INTO dim_jugador     (id_jugador_sk, id_jugador, nombre, version, fecha_inicio, fecha_fin)
VALUES (0, 0, 'Desconocido', 1, DATE '1900-01-01', NULL);

-- ----------------------------------------------------------------------------
-- DIMENSIONES SIN HISTORIAL
-- ----------------------------------------------------------------------------

CREATE TABLE dim_fecha (
    id_fecha      INTEGER PRIMARY KEY,         -- AAAAMMDD
    fecha         DATE NOT NULL UNIQUE,
    semana_año    INTEGER NOT NULL,
    mes_año       INTEGER NOT NULL,            -- AAAAMM
    trimestre_año INTEGER NOT NULL,            -- AAAAT
    año           INTEGER NOT NULL,
    dia_semana    INTEGER NOT NULL,            -- 1 = lunes ... 7 = domingo
    dia_mes       INTEGER NOT NULL,
    mes           INTEGER NOT NULL,
    trimestre     INTEGER NOT NULL
);

INSERT INTO dim_fecha
SELECT
    TO_CHAR(d, 'YYYYMMDD')::INTEGER,
    d::DATE,
    EXTRACT(WEEK FROM d)::INTEGER,
    TO_CHAR(d, 'YYYYMM')::INTEGER,
    (EXTRACT(YEAR FROM d) * 10 + EXTRACT(QUARTER FROM d))::INTEGER,
    EXTRACT(YEAR FROM d)::INTEGER,
    EXTRACT(ISODOW FROM d)::INTEGER,
    EXTRACT(DAY FROM d)::INTEGER,
    EXTRACT(MONTH FROM d)::INTEGER,
    EXTRACT(QUARTER FROM d)::INTEGER
FROM generate_series('2015-07-01'::DATE, '2016-06-30'::DATE, '1 day'::INTERVAL) d;

CREATE TABLE dim_instante (
    id_instante         INTEGER PRIMARY KEY,
    minuto              INTEGER NOT NULL,
    segundo             INTEGER NOT NULL,
    periodo             INTEGER NOT NULL,
    descripcion_periodo VARCHAR(30) NOT NULL
);

INSERT INTO dim_instante (id_instante, minuto, segundo, periodo, descripcion_periodo)
SELECT
    p.periodo * 10000 + m * 100 + s,
    m,
    s,
    p.periodo,
    p.descripcion
FROM (VALUES
        (1,   0,  59, '1ª Parte'),
        (2,  45, 109, '2ª Parte'),
        (3,  90, 119, 'Prórroga (1ª parte)'),
        (4, 105, 134, 'Prórroga (2ª parte)'),
        (5, 120, 129, 'Tanda de penaltis')
     ) AS p(periodo, min_ini, min_fin, descripcion),
     generate_series(p.min_ini, p.min_fin) AS m,
     generate_series(0, 59) AS s;

CREATE TABLE dim_coordenada (
    id_coordenada_sk SERIAL PRIMARY KEY,
    posicion_x       NUMERIC(4,1) NOT NULL,
    posicion_y       NUMERIC(4,1) NOT NULL,
    zona_campo       VARCHAR(40)  NOT NULL,
    tercio_campo     VARCHAR(20)  NOT NULL,
    carril_campo     VARCHAR(20)  NOT NULL,
    CONSTRAINT uq_coordenada UNIQUE (posicion_x, posicion_y)
);

INSERT INTO dim_coordenada (posicion_x, posicion_y, zona_campo, tercio_campo, carril_campo)
SELECT
    x.pos,
    y.pos,
    CASE
        WHEN x.pos < 40.0 AND y.pos < 26.67 THEN 'Tercio Defensivo - Banda Izquierda'
        WHEN x.pos < 40.0 AND y.pos >= 26.67 AND y.pos < 53.33 THEN 'Tercio Defensivo - Centro'
        WHEN x.pos < 40.0 AND y.pos >= 53.33 THEN 'Tercio Defensivo - Banda Derecha'
        WHEN x.pos >= 40.0 AND x.pos < 80.0 AND y.pos < 26.67 THEN 'Tercio Medio - Banda Izquierda'
        WHEN x.pos >= 40.0 AND x.pos < 80.0 AND y.pos >= 26.67 AND y.pos < 53.33 THEN 'Tercio Medio - Centro'
        WHEN x.pos >= 40.0 AND x.pos < 80.0 AND y.pos >= 53.33 THEN 'Tercio Medio - Banda Derecha'
        WHEN x.pos >= 80.0 AND y.pos < 26.67 THEN 'Tercio Ofensivo - Banda Izquierda'
        WHEN x.pos >= 80.0 AND y.pos >= 26.67 AND y.pos < 53.33 THEN 'Tercio Ofensivo - Centro'
        ELSE 'Tercio Ofensivo - Banda Derecha'
    END,
    CASE
        WHEN x.pos < 40.0 THEN 'Tercio Defensivo'
        WHEN x.pos >= 40.0 AND x.pos < 80.0 THEN 'Tercio Medio'
        ELSE 'Tercio Ofensivo'
    END,
    CASE
        WHEN y.pos < 26.67 THEN 'Banda Izquierda'
        WHEN y.pos >= 26.67 AND y.pos < 53.33 THEN 'Centro'
        ELSE 'Banda Derecha'
    END
FROM
    generate_series(0.0, 120.0, 0.5) AS x(pos),
    generate_series(0.0, 80.0, 0.5)  AS y(pos);

-- Posicion del jugador en el evento (las 25 posiciones de StatsBomb se cargan por ETL)
CREATE TABLE dim_posicion (
    id_posicion SMALLINT PRIMARY KEY,
    nombre      VARCHAR(50) NOT NULL,
    abreviatura VARCHAR(10),
    linea       VARCHAR(20),     -- Portero / Defensa / Centrocampista / Delantero
    lado        VARCHAR(20)      -- Izquierdo / Central / Derecho
);

-- Junk: contexto del evento. Una fila por combinacion existente

CREATE TABLE dim_junk_jugada (
    id_junk_jugada  SERIAL PRIMARY KEY,
    tipo_evento     VARCHAR(50) NOT NULL,
    patron_de_juego VARCHAR(50),
    bajo_presion    BOOLEAN NOT NULL DEFAULT FALSE
);
-- evita combinaciones repetidas aunque el patron sea nulo
CREATE UNIQUE INDEX uq_junk_jugada
    ON dim_junk_jugada (tipo_evento, COALESCE(patron_de_juego, ''), bajo_presion);

-- ----------------------------------------------------------------------------
-- HECHOS
-- ----------------------------------------------------------------------------

CREATE TABLE hecho_partido (
    cod_partido            BIGINT PRIMARY KEY,
    id_arbitro             INTEGER,
    id_fecha               INTEGER,
    id_equipo_local_sk     INTEGER,
    id_equipo_visita_sk    INTEGER,
    id_competicion_sk      INTEGER,
    id_estadio_sk          INTEGER,
    jornada                INTEGER,
    temporada              VARCHAR(20),
    posesion_local         NUMERIC(5,2),
    posesion_visita        NUMERIC(5,2),
    gol_local              INTEGER,
    gol_visita             INTEGER,
    xg_local               NUMERIC(8,4),
    xg_visita              NUMERIC(8,4),
    xgd                    NUMERIC(8,4),
    deep_local             INTEGER,
    deep_visita            INTEGER,
    num_eventos            INTEGER,
    duracion               INTEGER,
    es_victoria_local      BOOLEAN,
    es_empate              BOOLEAN,
    es_victoria_visita     BOOLEAN,
    asistencia             INTEGER,
    FOREIGN KEY (id_arbitro)          REFERENCES dim_arbitro (id_arbitro),
    FOREIGN KEY (id_fecha)            REFERENCES dim_fecha (id_fecha),
    FOREIGN KEY (id_equipo_local_sk)  REFERENCES dim_equipo (id_equipo_sk),
    FOREIGN KEY (id_equipo_visita_sk) REFERENCES dim_equipo (id_equipo_sk),
    FOREIGN KEY (id_competicion_sk)   REFERENCES dim_competicion (id_competicion_sk),
    FOREIGN KEY (id_estadio_sk)       REFERENCES dim_estadio (id_estadio_sk)
);

CREATE TABLE hecho_jugada_partido (
    cod_partido          BIGINT  NOT NULL,
    indice_evento        INTEGER NOT NULL,
    id_equipo_propio_sk  INTEGER,            -- equipo que realiza el evento
    id_equipo_rival_sk   INTEGER,            -- equipo contrario en el partido
    id_fecha             INTEGER,
    id_estadio_sk        INTEGER,
    id_competicion_sk    INTEGER,
    id_instante          INTEGER NOT NULL,
    id_jugador_sk        INTEGER,            -- nulo en eventos sin jugador (Starting XI, Half Start/End...)
    id_posicion          SMALLINT,           -- nulo en los mismos eventos
    id_coordenada_inicio INTEGER,
    id_coordenada_fin    INTEGER,            -- nulo en eventos sin localizacion final
    id_junk_jugada       INTEGER NOT NULL,
    jornada              INTEGER,
    temporada            VARCHAR(20),
    distancia            NUMERIC(8,2),
    duracion             NUMERIC(8,2),
    exito                BOOLEAN,
    xg                   NUMERIC(8,4),       -- solo los tiros tienen xG

    CONSTRAINT pk_hecho_jugada_partido PRIMARY KEY (cod_partido, indice_evento),

    FOREIGN KEY (id_equipo_propio_sk)  REFERENCES dim_equipo (id_equipo_sk),
    FOREIGN KEY (id_equipo_rival_sk)   REFERENCES dim_equipo (id_equipo_sk),
    FOREIGN KEY (id_fecha)             REFERENCES dim_fecha (id_fecha),
    FOREIGN KEY (id_estadio_sk)        REFERENCES dim_estadio (id_estadio_sk),
    FOREIGN KEY (id_competicion_sk)    REFERENCES dim_competicion (id_competicion_sk),
    FOREIGN KEY (id_instante)          REFERENCES dim_instante (id_instante),
    FOREIGN KEY (id_jugador_sk)        REFERENCES dim_jugador (id_jugador_sk),
    FOREIGN KEY (id_posicion)          REFERENCES dim_posicion (id_posicion),
    FOREIGN KEY (id_coordenada_inicio) REFERENCES dim_coordenada (id_coordenada_sk),
    FOREIGN KEY (id_coordenada_fin)    REFERENCES dim_coordenada (id_coordenada_sk),
    FOREIGN KEY (id_junk_jugada)       REFERENCES dim_junk_jugada (id_junk_jugada)
);

-- Indices sobre las claves foraneas mas consultadas del hecho grande
CREATE INDEX ix_jugada_jugador  ON hecho_jugada_partido (id_jugador_sk);
CREATE INDEX ix_jugada_equipo   ON hecho_jugada_partido (id_equipo_propio_sk);
CREATE INDEX ix_jugada_instante ON hecho_jugada_partido (id_instante);
CREATE INDEX ix_jugada_junk     ON hecho_jugada_partido (id_junk_jugada);
