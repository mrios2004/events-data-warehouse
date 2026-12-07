# 1. Crear la base de datos dw_futbol limpiando sesiones previas
psql -U postgres -d postgres -f creacion.sql

# 2. Crear las tablas del datamart y la dimensión tiempo
psql -U postgres -d dw_futbol -f inicio.sql
