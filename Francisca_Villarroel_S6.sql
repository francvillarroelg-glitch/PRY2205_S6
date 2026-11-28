/* ACTIVIDAD SUMATIVA SEMANA 6 - Insertando, eliminando y manipulando datos
   Autor: <Francisca Villarroel>   Fecha: <28/11/2026> 
   *//* =====================================================================
   ACTIVIDAD SUMATIVA SEMANA 6 - "Insertando, eliminando y manipulando datos"
   Asignatura : Consulta de Bases de Datos (PRY2205)
   Usuario BD : PRY2205_S6
   Autor      : <TU NOMBRE>            Fecha: <FECHA>

   Convenciones del script
   - Todos los periodos se calculan desde SYSDATE (sin fechas ni años fijos).
   - "Año anterior"  = [01-ENE del año pasado , 01-ENE del año actual)
     ADD_MONTHS(TRUNC(SYSDATE,'YYYY'),-12)  <=  fecha  <  TRUNC(SYSDATE,'YYYY')
     (se usa rango y no EXTRACT para respetar la hora de la transaccion).
   - Formato numerico chileno: separador de miles "." (NLS_NUMERIC_CHARACTERS).
   ===================================================================== */

SET SERVEROUTPUT ON
SET VERIFY OFF

/* =====================================================================
   CASO 1: REPORTERIA DE CLIENTES
   - Tarjetas con actividad en el año anterior que cumplan A LA VEZ:
       (a) >= N transacciones (N se pide por variable de sustitucion)
       (b) al menos 1 "Avance en Efectivo" o "Super Avance en Efectivo"
   - Ambas condiciones se resuelven con subconsulta + operador SET (INTERSECT)
   ===================================================================== */

-- Variable de sustitucion: cantidad minima de transacciones (se pide una sola vez)
ACCEPT p_min_transacciones NUMBER PROMPT 'Ingrese la cantidad minima de transacciones: '

SELECT
    -- Nombre en formato titulo; si el ap. materno es nulo se muestra igual
    INITCAP(c.pnombre) || ' ' || INITCAP(c.appaterno)
        || NVL2(c.apmaterno, ' ' || INITCAP(c.apmaterno), '')           AS "Nombre Cliente",
    -- RUN con separador de miles, guion y DV en mayuscula
    TO_CHAR(c.numrun, 'FM999G999G999', 'NLS_NUMERIC_CHARACTERS='',.''')
        || '-' || UPPER(c.dvrun)                                        AS "RUT Cliente",
    -- Fecha de inscripcion en formato MES-AÑO (ej: SEP-2006)
    TO_CHAR(c.fecha_inscripcion, 'MON-YYYY', 'NLS_DATE_LANGUAGE=SPANISH') AS "Fecha Inscripción",
    -- Zona segun region de residencia
    CASE
        WHEN c.cod_region IN (1, 2, 3, 4, 15)       THEN 'Zona Norte'
        WHEN c.cod_region IN (5, 6, 7, 8, 13, 16)   THEN 'Zona Centro'
        WHEN c.cod_region IN (9, 10, 11, 12, 14)    THEN 'Zona Sur'
        ELSE 'Sin Clasificar'
    END                                                                 AS "Zona cliente",
    tcl.nombre_tipo_cliente                                             AS "Tipo cliente",
    COUNT(*)                                                            AS "Transacciones",
    tc.nro_tarjeta                                                      AS "Número tarjeta",
    TO_CHAR(tc.cupo_compra, 'FM$999G999G999', 'NLS_NUMERIC_CHARACTERS='',.''')      AS "Cupo compra",
    TO_CHAR(tc.cupo_disp_compra, 'FM$999G999G999', 'NLS_NUMERIC_CHARACTERS='',.''') AS "Cupo disponible",
    -- % disponible redondeado, controlando cupo total igual a cero
    CASE
        WHEN tc.cupo_compra = 0 THEN 0
        ELSE ROUND(tc.cupo_disp_compra / tc.cupo_compra * 100)
    END                                                                 AS "Disponibilidad %"
FROM cliente c
     JOIN tipo_cliente                 tcl ON tcl.cod_tipo_cliente = c.cod_tipo_cliente
     JOIN tarjeta_cliente              tc  ON tc.numrun            = c.numrun
     JOIN transaccion_tarjeta_cliente  t   ON t.nro_tarjeta        = tc.nro_tarjeta
WHERE
    -- Solo transacciones del año calendario anterior (dinamico)
    t.fecha_transaccion >= ADD_MONTHS(TRUNC(SYSDATE, 'YYYY'), -12)
AND t.fecha_transaccion <  TRUNC(SYSDATE, 'YYYY')
    -- Tarjetas que cumplen AMBAS condiciones: subconsulta con operador SET
AND tc.nro_tarjeta IN (
        -- Condicion (a): tarjetas con N o mas transacciones en el año anterior
        SELECT t1.nro_tarjeta
        FROM   transaccion_tarjeta_cliente t1
        WHERE  t1.fecha_transaccion >= ADD_MONTHS(TRUNC(SYSDATE, 'YYYY'), -12)
        AND    t1.fecha_transaccion <  TRUNC(SYSDATE, 'YYYY')
        GROUP  BY t1.nro_tarjeta
        HAVING COUNT(*) >= &&p_min_transacciones
        INTERSECT
        -- Condicion (b): tarjetas con al menos un Avance / Super Avance en Efectivo
        SELECT t2.nro_tarjeta
        FROM   transaccion_tarjeta_cliente t2
               JOIN tipo_transaccion_tarjeta tt ON tt.cod_tptran_tarjeta = t2.cod_tptran_tarjeta
        WHERE  t2.fecha_transaccion >= ADD_MONTHS(TRUNC(SYSDATE, 'YYYY'), -12)
        AND    t2.fecha_transaccion <  TRUNC(SYSDATE, 'YYYY')
        AND    UPPER(tt.nombre_tptran_tarjeta) LIKE '%AVANCE EN EFECTIVO%'  -- incluye "Super Avance en Efectivo"
    )
GROUP BY c.numrun, c.dvrun, c.pnombre, c.appaterno, c.apmaterno, c.fecha_inscripcion,
         c.cod_region, tcl.nombre_tipo_cliente,
         tc.nro_tarjeta, tc.cupo_compra, tc.cupo_disp_compra
HAVING COUNT(*) >= &&p_min_transacciones            -- restriccion de grupo
ORDER BY "Transacciones" DESC, "Zona cliente" ASC, "Nombre Cliente" ASC;

UNDEFINE p_min_transacciones   -- la proxima ejecucion vuelve a pedir el valor


/* =====================================================================
   CASO 2: RESUMEN DE COMPRAS Y AVANCES  ->  RESUMEN_COMPRA_AVANCE_PUNTOS
   - Clientes inscritos en los 10 años calendario anteriores (sin el actual)
   - Con al menos una tarjeta BCARD (JOIN interno con TARJETA_CLIENTE)
   - Monto = suma de transacciones del año anterior (0 si no tiene)
   ===================================================================== */

-- Se vacia la tabla para que el proceso pueda ejecutarse cada año sin duplicar datos
DELETE FROM resumen_compra_avance_puntos;

INSERT INTO resumen_compra_avance_puntos
       (run_cliente, nombre_cliente, monto_compras_avances, categorizacion_cliente, puntos)
SELECT
    -- RUN con ceros a la izquierda (8 digitos), miles con punto y DV en minuscula
    TO_CHAR(c.numrun, 'FM00G000G000', 'NLS_NUMERIC_CHARACTERS='',.''')
        || '-' || LOWER(c.dvrun)                                        AS run_cliente,
    -- Nombre completo en formato titulo; los componentes nulos no rompen el nombre
    INITCAP(c.pnombre)
        || NVL2(c.snombre,   ' ' || INITCAP(c.snombre),   '')
        || ' ' || INITCAP(c.appaterno)
        || NVL2(c.apmaterno, ' ' || INITCAP(c.apmaterno), '')           AS nombre_cliente,
    -- Monto acumulado en formato monetario (clientes sin transacciones = $0)
    TO_CHAR(NVL(SUM(t.monto_total_transaccion), 0), 'FM$999G999G999',
            'NLS_NUMERIC_CHARACTERS='',.''')                            AS monto_compras_avances,
    -- Categoria segun monto acumulado
    CASE
        WHEN NVL(SUM(t.monto_total_transaccion), 0) <=    99999 THEN 'SIN CATEGORIA'
        WHEN NVL(SUM(t.monto_total_transaccion), 0) <=  1000000 THEN 'BRONCE'
        WHEN NVL(SUM(t.monto_total_transaccion), 0) <=  4000000 THEN 'PLATA'
        WHEN NVL(SUM(t.monto_total_transaccion), 0) <=  8000000 THEN 'SILVER'
        WHEN NVL(SUM(t.monto_total_transaccion), 0) <= 15000000 THEN 'GOLD'
        ELSE 'PLATINUM'
    END                                                                 AS categorizacion_cliente,
    0                                                                   AS puntos   -- valor inicial
FROM cliente c
     JOIN tarjeta_cliente tc ON tc.numrun = c.numrun          -- exige tener tarjeta
     LEFT JOIN transaccion_tarjeta_cliente t                  -- LEFT: mantiene clientes sin transacciones
            ON  t.nro_tarjeta        = tc.nro_tarjeta
            AND t.fecha_transaccion >= ADD_MONTHS(TRUNC(SYSDATE, 'YYYY'), -12)   -- solo año anterior
            AND t.fecha_transaccion <  TRUNC(SYSDATE, 'YYYY')
WHERE
    -- Periodo de inscripcion: 10 años calendario anteriores, excluyendo el actual
    c.fecha_inscripcion >= ADD_MONTHS(TRUNC(SYSDATE, 'YYYY'), -120)
AND c.fecha_inscripcion <  TRUNC(SYSDATE, 'YYYY')
GROUP BY c.numrun, c.dvrun, c.pnombre, c.snombre, c.appaterno, c.apmaterno;

COMMIT;

-- Verificacion (el orden se comprueba con SELECT, no al insertar)
SELECT run_cliente, nombre_cliente, monto_compras_avances, categorizacion_cliente, puntos
FROM   resumen_compra_avance_puntos
ORDER  BY nombre_cliente ASC;


/* =====================================================================
   CASO 3: CALCULO DE PUNTOS  (UPDATE)
   - Beneficiarios: categoria <> 'SIN CATEGORIA' Y al menos una tarjeta
     con cupo de compra >= $1.000.000
   - Puntos = 250 por cada $10.000 acumulados en el año anterior (redondeado)
   - SET  : subconsulta CORRELACIONADA (calcula el monto del cliente de cada fila)
   - WHERE: subconsulta que identifica clientes con tarjeta de cupo >= 1.000.000
   El RUN de la tabla resumen se convierte nuevamente a NUMRUN quitando
   puntos y el DV: '09.558.062-8' -> 9558062
   ===================================================================== */

UPDATE resumen_compra_avance_puntos r
SET r.puntos = (
        -- Subconsulta correlacionada: puntos del cliente de la fila r
        SELECT ROUND(NVL(SUM(t.monto_total_transaccion), 0) / 10000 * 250)
        FROM   tarjeta_cliente tc
               JOIN transaccion_tarjeta_cliente t ON t.nro_tarjeta = tc.nro_tarjeta
        WHERE  tc.numrun = TO_NUMBER(REPLACE(SUBSTR(r.run_cliente, 1, INSTR(r.run_cliente, '-') - 1), '.'))
        AND    t.fecha_transaccion >= ADD_MONTHS(TRUNC(SYSDATE, 'YYYY'), -12)
        AND    t.fecha_transaccion <  TRUNC(SYSDATE, 'YYYY')
    )
WHERE r.categorizacion_cliente <> 'SIN CATEGORIA'
AND   TO_NUMBER(REPLACE(SUBSTR(r.run_cliente, 1, INSTR(r.run_cliente, '-') - 1), '.')) IN (
        -- Clientes con al menos una tarjeta con cupo de compra >= $1.000.000
        SELECT tc2.numrun
        FROM   tarjeta_cliente tc2
        WHERE  tc2.cupo_compra >= 1000000
    );

COMMIT;

-- Verificacion final
SELECT run_cliente, nombre_cliente, monto_compras_avances, categorizacion_cliente, puntos
FROM   resumen_compra_avance_puntos
ORDER  BY nombre_cliente ASC;
