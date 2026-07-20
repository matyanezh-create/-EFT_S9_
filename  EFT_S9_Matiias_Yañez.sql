/*
===============================================================================
 PRY2206 - EVALUACION FINAL TRANSVERSAL - SEMANA 9
 Solucion Caso 1 - Forma A

 Ejecutar conectado como PRY2206_P9, despues de ejecutar:
   1) PRY2206_EFT_S9_Crea_usuario.sql (solo la seccion XE o Cloud pertinente)
   2) PRY2206_EFT_S9_Crea_pobla_tablas.sql

 El proceso implementa:
   - Package con variable publica y funcion de puntaje extra.
   - Dos funciones almacenadas externas con control y registro de errores.
   - Procedimiento principal parametrizado.
   - Trigger que genera RESULTADO_POSTULACION automaticamente.
   - Bloque de ejecucion y consultas de validacion.
===============================================================================
*/

SET SERVEROUTPUT ON;

/* ---------------------------------------------------------------------------
   1. PACKAGE: calcula el puntaje extra de la regla de negocio 1.3.
      Solo existe puntaje extra cuando el postulante trabaja en mas de un
      establecimiento y la suma de sus horas semanales es mayor que 30.
--------------------------------------------------------------------------- */
CREATE OR REPLACE PACKAGE pkg_puntajes_postulacion AS
    g_ptje_extra NUMBER(4) := 0;

    FUNCTION fn_calcular_ptje_extra(
        p_numrun       IN antecedentes_personales.numrun%TYPE,
        p_ptje_annos   IN detalle_puntaje_postulacion.ptje_annos_exp%TYPE,
        p_ptje_pais    IN detalle_puntaje_postulacion.ptje_pais_postula%TYPE,
        p_porcentaje   IN NUMBER
    ) RETURN NUMBER;
END pkg_puntajes_postulacion;
/

CREATE OR REPLACE PACKAGE BODY pkg_puntajes_postulacion AS
    FUNCTION fn_calcular_ptje_extra(
        p_numrun       IN antecedentes_personales.numrun%TYPE,
        p_ptje_annos   IN detalle_puntaje_postulacion.ptje_annos_exp%TYPE,
        p_ptje_pais    IN detalle_puntaje_postulacion.ptje_pais_postula%TYPE,
        p_porcentaje   IN NUMBER
    ) RETURN NUMBER IS
        v_cant_establecimientos NUMBER;
        v_total_horas           NUMBER;
        v_mensaje_error         VARCHAR2(250);
    BEGIN
        /* Se obtienen cantidad de establecimientos y total de horas por SELECT. */
        SELECT COUNT(DISTINCT establecimiento), NVL(SUM(horas_semanales), 0)
          INTO v_cant_establecimientos, v_total_horas
          FROM antecedentes_laborales
         WHERE numrun = p_numrun;

        /* El calculo requerido tambien se obtiene mediante una sentencia SELECT. */
        SELECT CASE
                   WHEN v_cant_establecimientos > 1 AND v_total_horas > 30
                   THEN ROUND((p_ptje_annos + p_ptje_pais) * p_porcentaje / 100)
                   ELSE 0
               END
          INTO g_ptje_extra
          FROM dual;

        RETURN g_ptje_extra;
    EXCEPTION
        WHEN OTHERS THEN
            g_ptje_extra := 0;
            v_mensaje_error := SUBSTR(SQLERRM, 1, 250);
            INSERT INTO error_proceso (id_error, rutina_error, mensaje_error)
            VALUES (
                seq_error.NEXTVAL,
                'PKG_PUNTAJES_POSTULACION.FN_CALCULAR_PTJE_EXTRA - RUN ' || p_numrun,
                v_mensaje_error
            );
            RETURN 0;
    END fn_calcular_ptje_extra;
END pkg_puntajes_postulacion;
/

/* ---------------------------------------------------------------------------
   2. FUNCION EXTERNA: puntaje por anos de experiencia (regla 1.1).
      Considera la fecha de contrato mas antigua y calcula la experiencia a la
      fecha de ejecucion, sin usar fechas fijas.
--------------------------------------------------------------------------- */
CREATE OR REPLACE FUNCTION fn_ptje_annos_experiencia(
    p_numrun IN antecedentes_personales.numrun%TYPE
) RETURN NUMBER IS
    v_annos_experiencia NUMBER;
    v_puntaje           ptje_annos_experiencia.ptje_experiencia%TYPE;
    v_mensaje_error     VARCHAR2(250);
BEGIN
    SELECT TRUNC(MONTHS_BETWEEN(TRUNC(SYSDATE), MIN(fecha_contrato)) / 12)
      INTO v_annos_experiencia
      FROM antecedentes_laborales
     WHERE numrun = p_numrun;

    SELECT ptje_experiencia
      INTO v_puntaje
      FROM ptje_annos_experiencia
     WHERE v_annos_experiencia BETWEEN rango_annos_ini AND rango_annos_ter;

    RETURN v_puntaje;
EXCEPTION
    WHEN NO_DATA_FOUND THEN
        INSERT INTO error_proceso (id_error, rutina_error, mensaje_error)
        VALUES (
            seq_error.NEXTVAL,
            'FN_PTJE_ANNOS_EXPERIENCIA - RUN ' || p_numrun,
            SUBSTR('No existe tramo para los anos de experiencia calculados: ' ||
                   NVL(TO_CHAR(v_annos_experiencia), 'NULL'), 1, 250)
        );
        RETURN 0;
    WHEN TOO_MANY_ROWS THEN
        INSERT INTO error_proceso (id_error, rutina_error, mensaje_error)
        VALUES (
            seq_error.NEXTVAL,
            'FN_PTJE_ANNOS_EXPERIENCIA - RUN ' || p_numrun,
            'Existe mas de un tramo de puntaje aplicable'
        );
        RETURN 0;
    WHEN OTHERS THEN
        v_mensaje_error := SUBSTR(SQLERRM, 1, 250);
        INSERT INTO error_proceso (id_error, rutina_error, mensaje_error)
        VALUES (
            seq_error.NEXTVAL,
            'FN_PTJE_ANNOS_EXPERIENCIA - RUN ' || p_numrun,
            v_mensaje_error
        );
        RETURN 0;
END fn_ptje_annos_experiencia;
/

/* ---------------------------------------------------------------------------
   3. FUNCION EXTERNA: puntaje del pais de la institucion (regla 1.2).
--------------------------------------------------------------------------- */
CREATE OR REPLACE FUNCTION fn_ptje_pais_postulacion(
    p_numrun IN antecedentes_personales.numrun%TYPE
) RETURN NUMBER IS
    v_puntaje       ptje_pais_postula.ptje_pais%TYPE;
    v_mensaje_error VARCHAR2(250);
BEGIN
    SELECT ppp.ptje_pais
      INTO v_puntaje
      FROM postulacion_pasantia_perfec post
      JOIN pasantia_perfeccionamiento pas
        ON pas.cod_programa = post.cod_programa
      JOIN institucion i
        ON i.cod_inst = pas.cod_inst
      JOIN ptje_pais_postula ppp
        ON ppp.cod_pais = i.cod_pais
     WHERE post.numrun = p_numrun;

    RETURN v_puntaje;
EXCEPTION
    WHEN NO_DATA_FOUND THEN
        INSERT INTO error_proceso (id_error, rutina_error, mensaje_error)
        VALUES (
            seq_error.NEXTVAL,
            'FN_PTJE_PAIS_POSTULACION - RUN ' || p_numrun,
            'No existe puntaje para el pais de la institucion seleccionada'
        );
        RETURN 0;
    WHEN TOO_MANY_ROWS THEN
        INSERT INTO error_proceso (id_error, rutina_error, mensaje_error)
        VALUES (
            seq_error.NEXTVAL,
            'FN_PTJE_PAIS_POSTULACION - RUN ' || p_numrun,
            'Se obtuvo mas de un puntaje de pais para el postulante'
        );
        RETURN 0;
    WHEN OTHERS THEN
        v_mensaje_error := SUBSTR(SQLERRM, 1, 250);
        INSERT INTO error_proceso (id_error, rutina_error, mensaje_error)
        VALUES (
            seq_error.NEXTVAL,
            'FN_PTJE_PAIS_POSTULACION - RUN ' || p_numrun,
            v_mensaje_error
        );
        RETURN 0;
END fn_ptje_pais_postulacion;
/

/* ---------------------------------------------------------------------------
   4. TRIGGER: al insertar el detalle genera inmediatamente el resultado.
--------------------------------------------------------------------------- */
CREATE OR REPLACE TRIGGER trg_resultado_postulacion
AFTER INSERT ON detalle_puntaje_postulacion
FOR EACH ROW
DECLARE
    v_ptje_final resultado_postulacion.ptje_final_post%TYPE;
    v_resultado  resultado_postulacion.resultado_post%TYPE;
BEGIN
    SELECT ROUND(:NEW.ptje_annos_exp + :NEW.ptje_pais_postula + :NEW.ptje_extra),
           CASE
               WHEN ROUND(:NEW.ptje_annos_exp + :NEW.ptje_pais_postula +
                          :NEW.ptje_extra) >= 2500
               THEN 'SELECCIONADO'
               ELSE 'NO SELECCIONADO'
           END
      INTO v_ptje_final, v_resultado
      FROM dual;

    INSERT INTO resultado_postulacion
        (run_postulante, ptje_final_post, resultado_post)
    VALUES
        (:NEW.run_postulante, v_ptje_final, v_resultado);
END;
/

/* ---------------------------------------------------------------------------
   5. PROCEDIMIENTO PRINCIPAL: limpia las tablas y procesa a todos los
      postulantes en orden ascendente por RUN.
--------------------------------------------------------------------------- */
CREATE OR REPLACE PROCEDURE sp_procesar_postulaciones(
    p_porcentaje_extra IN NUMBER
) IS
    CURSOR c_postulantes IS
        SELECT ap.numrun,
               TO_CHAR(ap.numrun, 'FM99G999G999',
                       'NLS_NUMERIC_CHARACTERS='',.''') || '-' || ap.dvrun AS run_formateado,
               TRIM(ap.pnombre || ' ' || NVL(ap.snombre || ' ', '') ||
                    ap.apaterno || ' ' || ap.amaterno) AS nombre_completo
          FROM antecedentes_personales ap
          JOIN postulacion_pasantia_perfec post
            ON post.numrun = ap.numrun
         ORDER BY ap.numrun;

    v_ptje_annos detalle_puntaje_postulacion.ptje_annos_exp%TYPE;
    v_ptje_pais  detalle_puntaje_postulacion.ptje_pais_postula%TYPE;
    v_ptje_extra detalle_puntaje_postulacion.ptje_extra%TYPE;
    v_procesados PLS_INTEGER := 0;
BEGIN
    IF p_porcentaje_extra IS NULL OR p_porcentaje_extra < 0 OR
       p_porcentaje_extra > 100 THEN
        RAISE_APPLICATION_ERROR(-20001,
            'El porcentaje extra debe estar entre 0 y 100');
    END IF;

    /* TRUNCATE es DDL; por eso se ejecuta dinamicamente en tiempo de ejecucion. */
    EXECUTE IMMEDIATE 'TRUNCATE TABLE DETALLE_PUNTAJE_POSTULACION';
    EXECUTE IMMEDIATE 'TRUNCATE TABLE RESULTADO_POSTULACION';
    EXECUTE IMMEDIATE 'TRUNCATE TABLE ERROR_PROCESO';

    FOR r IN c_postulantes LOOP
        v_ptje_annos := fn_ptje_annos_experiencia(r.numrun);
        v_ptje_pais  := fn_ptje_pais_postulacion(r.numrun);
        v_ptje_extra := pkg_puntajes_postulacion.fn_calcular_ptje_extra(
                            r.numrun,
                            v_ptje_annos,
                            v_ptje_pais,
                            p_porcentaje_extra
                        );

        INSERT INTO detalle_puntaje_postulacion
            (run_postulante, nombre_postulante, ptje_annos_exp,
             ptje_pais_postula, ptje_extra)
        VALUES
            (r.run_formateado, r.nombre_completo, ROUND(v_ptje_annos),
             ROUND(v_ptje_pais), ROUND(v_ptje_extra));
        /* El trigger genera RESULTADO_POSTULACION en este mismo instante. */
        v_procesados := v_procesados + 1;
    END LOOP;

    COMMIT;
    DBMS_OUTPUT.PUT_LINE('Proceso finalizado. Postulantes procesados: ' ||
                         v_procesados);
EXCEPTION
    WHEN OTHERS THEN
        ROLLBACK;
        DBMS_OUTPUT.PUT_LINE('Error en SP_PROCESAR_POSTULACIONES: ' || SQLERRM);
        RAISE;
END sp_procesar_postulaciones;
/

/* ---------------------------------------------------------------------------
   6. EJECUCION PARAMETRICA: el porcentaje no esta fijo dentro del proceso.
--------------------------------------------------------------------------- */
VARIABLE b_porcentaje_extra NUMBER;
EXEC :b_porcentaje_extra := 35;
EXEC sp_procesar_postulaciones(:b_porcentaje_extra);

/* ---------------------------------------------------------------------------
   7. PRUEBAS Y EVIDENCIAS PARA LA PRESENTACION.
--------------------------------------------------------------------------- */

-- Verifica que todos los objetos compilaron VALID.
SELECT object_name, object_type, status
  FROM user_objects
 WHERE object_name IN (
       'PKG_PUNTAJES_POSTULACION',
       'FN_PTJE_ANNOS_EXPERIENCIA',
       'FN_PTJE_PAIS_POSTULACION',
       'SP_PROCESAR_POSTULACIONES',
       'TRG_RESULTADO_POSTULACION')
 ORDER BY object_type, object_name;

-- Si algun objeto no esta VALID, muestra el detalle de compilacion.
SELECT name, type, line, position, text
  FROM user_errors
 WHERE name IN (
       'PKG_PUNTAJES_POSTULACION',
       'FN_PTJE_ANNOS_EXPERIENCIA',
       'FN_PTJE_PAIS_POSTULACION',
       'SP_PROCESAR_POSTULACIONES',
       'TRG_RESULTADO_POSTULACION')
 ORDER BY name, sequence;

-- Resultado detallado, ordenado numericamente por RUN.
SELECT *
  FROM detalle_puntaje_postulacion
 ORDER BY TO_NUMBER(REPLACE(SUBSTR(run_postulante, 1,
                         INSTR(run_postulante, '-') - 1), '.', ''));

-- Resultado final creado exclusivamente por el trigger.
SELECT *
  FROM resultado_postulacion
 ORDER BY TO_NUMBER(REPLACE(SUBSTR(run_postulante, 1,
                         INSTR(run_postulante, '-') - 1), '.', ''));

-- Errores controlados; puede quedar vacia si los datos son validos.
SELECT *
  FROM error_proceso
 ORDER BY id_error;

-- Prueba de consistencia: ambas cantidades deben ser iguales.
SELECT (SELECT COUNT(*) FROM postulacion_pasantia_perfec) AS postulantes,
       (SELECT COUNT(*) FROM detalle_puntaje_postulacion) AS detalles,
       (SELECT COUNT(*) FROM resultado_postulacion) AS resultados
  FROM dual;

-- Prueba del umbral de seleccion y de la suma del puntaje final.
SELECT d.run_postulante,
       d.ptje_annos_exp + d.ptje_pais_postula + d.ptje_extra AS suma_calculada,
       r.ptje_final_post,
       r.resultado_post
  FROM detalle_puntaje_postulacion d
  JOIN resultado_postulacion r
    ON r.run_postulante = d.run_postulante
 ORDER BY TO_NUMBER(REPLACE(SUBSTR(d.run_postulante, 1,
                         INSTR(d.run_postulante, '-') - 1), '.', ''));

/* Fin del script. */
