SET client_min_messages=ERROR;

\echo
\echo 'Creando base de datos dw_futbol...'
-- Terminar conexiones activas antes de borrar
SELECT pg_terminate_backend(pid)
FROM pg_stat_activity
WHERE datname = 'dw_futbol' AND pid <> pg_backend_pid();

DROP DATABASE IF EXISTS "dw_futbol";
CREATE DATABASE "dw_futbol" OWNER postgres;

\echo 'Base de datos dw_futbol creada correctamente.'
\echo
