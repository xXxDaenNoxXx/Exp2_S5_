/*
**************************************************
SE INICIA EL BLOQUE PL/SQL
**************************************************
*/
-- SE ABRE LA SALIDA DE LOS MENSAJES DBMS
SET SERVEROUTPUT ON;

DECLARE

-- VARIABLE PARA EL AÑO
v_anno_ejecucion NUMBER := &v_anno_ejecucion;

-- CONTADORES
v_contador_procesados NUMBER := 0;
v_total_registros NUMBER := 0;

-- PARA CALCULAR EL APORTE SBIF
v_aporte_sbif NUMBER;
v_porcentaje_aporte NUMBER;

-- VARRAY CON LOS TIPOS DE TRANSACCION
TYPE t_tipos_transaccion IS VARRAY(2) OF VARCHAR2(50);
v_tipos_transaccion t_tipos_transaccion;

-- RECORD PARA EL CURSOR
TYPE r_detalle IS RECORD(
    numrun_cliente CLIENTE.numrun%TYPE,
    dvrun_cliente CLIENTE.dvrun%TYPE,
    nro_tarjeta TARJETA_CLIENTE.nro_tarjeta%TYPE,
    nro_transaccion TRANSACCION_TARJETA_CLIENTE.nro_transaccion%TYPE,
    fecha_transaccion TRANSACCION_TARJETA_CLIENTE.fecha_transaccion%TYPE,
    tipo_transaccion TIPO_TRANSACCION_TARJETA.nombre_tptran_tarjeta%TYPE,
    monto_total TRANSACCION_TARJETA_CLIENTE.monto_total_transaccion%TYPE
);
v_reg_detalle r_detalle;

-- CURSOR PARA EL RESUMEN CON PARAMETROS 
CURSOR cur_resumen(p_anio NUMBER) IS
    SELECT
        TO_CHAR(ttc.fecha_transaccion, 'MMYYYY') AS mes_anno,
        ttt.nombre_tptran_tarjeta AS tipo_transaccion,
        SUM(ttc.monto_total_transaccion) AS monto_total
    FROM TRANSACCION_TARJETA_CLIENTE ttc
    INNER JOIN TIPO_TRANSACCION_TARJETA ttt ON ttc.cod_tptran_tarjeta = ttt.cod_tptran_tarjeta
    WHERE ttt.nombre_tptran_tarjeta IN ('Avance en Efectivo', 'S�per Avance en Efectivo')
        AND EXTRACT(YEAR FROM ttc.fecha_transaccion) = p_anio
    GROUP BY TO_CHAR(ttc.fecha_transaccion, 'MMYYYY'), ttt.nombre_tptran_tarjeta
    ORDER BY TO_CHAR(ttc.fecha_transaccion, 'MMYYYY') ASC,
             ttt.nombre_tptran_tarjeta ASC;

-- CURSOR PARA LA TABLA DETALLADA
CURSOR cur_detalle IS
    SELECT 
        c.numrun,
        c.dvrun,
        tc.nro_tarjeta,
        ttc.nro_transaccion,
        ttc.fecha_transaccion,
        tit.nombre_tptran_tarjeta,
        ttc.monto_total_transaccion
    FROM CLIENTE c
    INNER JOIN TARJETA_CLIENTE tc ON c.numrun = tc.numrun
    INNER JOIN TRANSACCION_TARJETA_CLIENTE ttc ON tc.nro_tarjeta = ttc.nro_tarjeta
    INNER JOIN TIPO_TRANSACCION_TARJETA tit ON ttc.cod_tptran_tarjeta = tit.cod_tptran_tarjeta
    WHERE (tit.nombre_tptran_tarjeta = 'S�per Avance en Efectivo' 
        OR tit.nombre_tptran_tarjeta = 'Avance en Efectivo')
        AND EXTRACT(YEAR FROM ttc.fecha_transaccion) = v_anno_ejecucion
    ORDER BY ttc.fecha_transaccion ASC, c.numrun ASC;

-- EXCEPCIONES 
-- Excepcion definida por el usuario
e_procesamiento_incompleto EXCEPTION;
-- Excepcion no predefinida y en caso de violacion de la FK
e_error_integridad EXCEPTION;
PRAGMA EXCEPTION_INIT(e_error_integridad, -2291);
    
BEGIN
-- SE INICIA EL PROCESO 
    DBMS_OUTPUT.PUT_LINE('****************************************');
    DBMS_OUTPUT.PUT_LINE('INICIO PROCESO APORTES SBIF');
    DBMS_OUTPUT.PUT_LINE('Año procesado: ' || v_anno_ejecucion);
    DBMS_OUTPUT.PUT_LINE('****************************************');
    
-- SE INICIA EL VARRAY 
    v_tipos_transaccion := t_tipos_transaccion('Avance en Efectivo','S�per Avance en Efectivo');
    DBMS_OUTPUT.PUT_LINE('VARRAY inicializado con ' || v_tipos_transaccion.COUNT || ' tipos de transaccion');
    
-- SE TRUNCAN LAS TABLAS EN TIEMPO DE EJECUCION
    BEGIN
        EXECUTE IMMEDIATE 'TRUNCATE TABLE DETALLE_APORTE_SBIF';
        EXECUTE IMMEDIATE 'TRUNCATE TABLE RESUMEN_APORTE_SBIF';
        DBMS_OUTPUT.PUT_LINE('Tablas truncadas correctamente');
    EXCEPTION
        WHEN OTHERS THEN
            DBMS_OUTPUT.PUT_LINE('Error al truncar las tablas: ' || SQLERRM);
            RAISE;
    END;
    
-- CONTAR TOTAL DE REGISTROS A PROCESAR
    SELECT COUNT(*) INTO v_total_registros
    FROM TRANSACCION_TARJETA_CLIENTE ttc
    INNER JOIN TIPO_TRANSACCION_TARJETA tit ON ttc.cod_tptran_tarjeta = tit.cod_tptran_tarjeta
    WHERE (tit.nombre_tptran_tarjeta = 'S�per Avance en Efectivo' 
        OR tit.nombre_tptran_tarjeta = 'Avance en Efectivo')
    AND EXTRACT(YEAR FROM ttc.fecha_transaccion) = v_anno_ejecucion;
    
    DBMS_OUTPUT.PUT_LINE('Total de registros a procesar: ' || v_total_registros);
    DBMS_OUTPUT.PUT_LINE('----------------------------------------');
    DBMS_OUTPUT.PUT_LINE('Procesando tabla DETALLE...');
          
-- SE INICIA EL CICLO FOR
    FOR reg_det IN cur_detalle LOOP
        v_contador_procesados := v_contador_procesados + 1;
        
-- Asignar valores al registro PL/SQL 
        v_reg_detalle.numrun_cliente := reg_det.numrun;
        v_reg_detalle.dvrun_cliente := reg_det.dvrun;
        v_reg_detalle.nro_tarjeta := reg_det.nro_tarjeta;
        v_reg_detalle.nro_transaccion := reg_det.nro_transaccion;
        v_reg_detalle.fecha_transaccion := reg_det.fecha_transaccion;
        v_reg_detalle.tipo_transaccion := reg_det.nombre_tptran_tarjeta;
        v_reg_detalle.monto_total := reg_det.monto_total_transaccion;
        
-- Validar que el tipo este en el VARRAY 
        IF v_reg_detalle.tipo_transaccion NOT IN (v_tipos_transaccion(1), v_tipos_transaccion(2)) THEN
            DBMS_OUTPUT.PUT_LINE('Advertencia: Tipo no válido - ' || v_reg_detalle.tipo_transaccion);
            CONTINUE;
        END IF;
        
-- CALCULAR APORTE SBIF
        BEGIN
            SELECT porc_aporte_sbif
            INTO v_porcentaje_aporte
            FROM TRAMO_APORTE_SBIF
            WHERE v_reg_detalle.monto_total BETWEEN tramo_inf_av_sav AND tramo_sup_av_sav;
            
-- Calculo en PL/SQL
            v_aporte_sbif := ROUND(v_reg_detalle.monto_total * v_porcentaje_aporte / 100);
 
-- Excepcion predefinida           
        EXCEPTION
            WHEN NO_DATA_FOUND THEN 
                v_aporte_sbif := 0;
                DBMS_OUTPUT.PUT_LINE('Advertencia: Monto ' || v_reg_detalle.monto_total || ' fuera de tramos definidos. Aporte=0');
        END;
        
-- Insertar usando el registro 
        INSERT INTO DETALLE_APORTE_SBIF (
            numrun, dvrun, nro_tarjeta, nro_transaccion,
            fecha_transaccion, tipo_transaccion,
            monto_transaccion, aporte_sbif
        ) VALUES (
            v_reg_detalle.numrun_cliente,
            v_reg_detalle.dvrun_cliente,
            v_reg_detalle.nro_tarjeta,
            v_reg_detalle.nro_transaccion,
            v_reg_detalle.fecha_transaccion,
            v_reg_detalle.tipo_transaccion,
            v_reg_detalle.monto_total,
            v_aporte_sbif
        );
        
-- Mostrar progreso cada 50 registros
        IF MOD(v_contador_procesados, 50) = 0 THEN
            DBMS_OUTPUT.PUT_LINE('  Procesados: ' || v_contador_procesados || ' de ' || v_total_registros);
        END IF;
        
    END LOOP;
    
    DBMS_OUTPUT.PUT_LINE('Detalle completado: ' || v_contador_procesados || ' registros');
    DBMS_OUTPUT.PUT_LINE('----------------------------------------');
    
--PROCESAR RESUMEN EN LA TABLA RESUMEN_APORTE_SBIF
    DBMS_OUTPUT.PUT_LINE('Procesando tabla RESUMEN...');
    
    FOR reg_res IN cur_resumen(v_anno_ejecucion) LOOP
-- Calcular aporte total para este mes/tipo
        v_aporte_sbif := 0;
        
-- Sumar aportes individuales para este grupo
        FOR rec IN (
            SELECT das.aporte_sbif
            FROM DETALLE_APORTE_SBIF das
            WHERE TO_CHAR(das.fecha_transaccion, 'MMYYYY') = reg_res.mes_anno
              AND das.tipo_transaccion = reg_res.tipo_transaccion
        ) LOOP
            v_aporte_sbif := v_aporte_sbif + rec.aporte_sbif;
        END LOOP;
        
-- Insertar en tabla RESUMEN_APORTE_SBIF
        INSERT INTO RESUMEN_APORTE_SBIF (
            mes_anno, tipo_transaccion,
            monto_total_transacciones, aporte_total_abif
        ) VALUES (
            reg_res.mes_anno,
            reg_res.tipo_transaccion,
            reg_res.monto_total,
            v_aporte_sbif
        );
        
        DBMS_OUTPUT.PUT_LINE('  Mes: ' || reg_res.mes_anno || 
                           ' | Tipo: ' || reg_res.tipo_transaccion || 
                           ' | Monto: ' || reg_res.monto_total || 
                           ' | Aporte: ' || v_aporte_sbif);
    END LOOP;
    
    DBMS_OUTPUT.PUT_LINE('Resumen completado');
    DBMS_OUTPUT.PUT_LINE('----------------------------------------');
    
-- VALIDACION Y CONFIRMACION
    DBMS_OUTPUT.PUT_LINE('Validando resultados...');
    
-- Verificar que se procesaron todos los registros
    IF v_contador_procesados = v_total_registros THEN
-- Confirmar transaccion si todo esta correcto
        COMMIT;
        DBMS_OUTPUT.PUT_LINE('****************************************');
        DBMS_OUTPUT.PUT_LINE('PROCESO COMPLETADO EXITOSAMENTE');
        DBMS_OUTPUT.PUT_LINE('Registros procesados: ' || v_contador_procesados);
        DBMS_OUTPUT.PUT_LINE('Transacción CONFIRMADA con COMMIT');
        DBMS_OUTPUT.PUT_LINE('****************************************');
    ELSE
-- Lanzar excepción definida por el usuario
        RAISE e_procesamiento_incompleto;
    END IF;
    
EXCEPTION
-- MANEJO DE EXCEPCIONES
    
-- Excepcion predefinida
    WHEN NO_DATA_FOUND THEN
        DBMS_OUTPUT.PUT_LINE('ERROR: No se encontraron datos para el año ' || v_anno_ejecucion);
        ROLLBACK;
        
-- Excepcion predefinida
    WHEN DUP_VAL_ON_INDEX THEN
        DBMS_OUTPUT.PUT_LINE('ERROR: Intento de insertar registro duplicado');
        ROLLBACK;
        
-- Excepcion no predefinida
    WHEN e_error_integridad THEN
        DBMS_OUTPUT.PUT_LINE('ERROR: Violación de integridad referencial');
        ROLLBACK;
        
-- Excepción definida por el usuario
    WHEN e_procesamiento_incompleto THEN
        DBMS_OUTPUT.PUT_LINE('ERROR: Procesamiento incompleto');
        DBMS_OUTPUT.PUT_LINE('Esperados: ' || v_total_registros || 
                           ', Procesados: ' || v_contador_procesados);
        ROLLBACK;
        
-- Otras excepciones
    WHEN OTHERS THEN
        DBMS_OUTPUT.PUT_LINE('ERROR NO CONTROLADO:');
        DBMS_OUTPUT.PUT_LINE('Código: ' || SQLCODE);
        DBMS_OUTPUT.PUT_LINE('Mensaje: ' || SQLERRM);
        ROLLBACK;
        
END;
/
 
