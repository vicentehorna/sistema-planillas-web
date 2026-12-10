/*
    Validaciones previas al cálculo de planilla (módulo Procesar planilla).

    1) Asignaciones permanentes duplicadas (cualquier proceso):
       Un trabajador activo (PR_Employee.Status = 'N') no puede tener el
       mismo concepto más de una vez con FlagFrecuencyType = 'P' en la planilla.
       Los cesados no se reportan.

    2) Conceptos en más de una vía:
      MENSUAL / FIN_DE_MES:
        M — Maestro: Insertar en = Mensual (flaginsertar = 'M')
        Q — Maestro: Insertar en = Quincena (flaginsertar = 'Q')
        S — Procedimiento de cálculo (literales sp_pr_registrar_concepto)
        F — Fórmulas del proceso (PR_FormulaHeader)
      LIQUIDACION:
        L — Maestro: Insertar en = Liquidación (flaginsertar = 'L')
        S — Procedimiento de cálculo (literales sp_pr_registrar_concepto)
        F — Fórmulas del proceso (PR_FormulaHeader)
        (p. ej. LIQ_OTROS_DESC con Insertar en Liquidación y también en fórmula)

    Excepción hm_aci / hm_aci2 + MENSUAL/FIN_DE_MES:
      No se incluye F (formulador) en la comparación. Se valida solo M vs S.
      En LIQUIDACION siempre se compara L / F / S.

    Usado por: POST /api/procesar-planilla/validar-pre-calculo
    (también al buscar trabajadores) y antes de /ejecutar_calculo_streaming
    y /ejecutar_calculo_planilla.

    El procedimiento de cálculo (p. ej. sp_pr_calcular_finmes_persona) se obtiene de
    PR_ProcessType.ProcedureName en la BD del cliente; no se versiona en sql/ porque
    puede variar por empresa.

    3) Traslape de asignaciones vigentes en el periodo (@period):
       Si un trabajador tiene el mismo concepto más de una vez con
       PRPeriodStart <= @period y (PRPeriodEnd IS NULL o >= @period),
       el cálculo falla con error 512 (subconsulta con más de un valor).
       Se reporta para corregir rangos antes de calcular.

    Parámetros:
      @cia         — compañía
      @payrolltype — tipo de planilla
      @processtype — proceso
      @period      — periodo PRPeriod (opcional; si viene vacío no valida traslapes)
*/
CREATE OR ALTER PROCEDURE [dbo].[sp_pr_validar_pre_calculo_web]
    @cia         VARCHAR(10),
    @payrolltype VARCHAR(20),
    @processtype VARCHAR(20),
    @period      VARCHAR(20) = NULL
AS
BEGIN
    SET NOCOUNT ON;

    SET @cia = LTRIM(RTRIM(ISNULL(@cia, '')));
    SET @payrolltype = LTRIM(RTRIM(ISNULL(@payrolltype, '')));
    SET @processtype = LTRIM(RTRIM(ISNULL(@processtype, '')));
    SET @period = LTRIM(RTRIM(ISNULL(@period, '')));

    DECLARE @proceso_shortname VARCHAR(50);
    DECLARE @proceso_desc VARCHAR(200);
    DECLARE @procedure_name VARCHAR(128);
    DECLARE @sp_def NVARCHAR(MAX);
    DECLARE @es_mensual BIT = 0;
    DECLARE @es_liquidacion BIT = 0;
    DECLARE @aplica_vias BIT = 0;
    DECLARE @omitir_formulas BIT = 0;

    SELECT
        @proceso_shortname = UPPER(LTRIM(RTRIM(ISNULL(PT.ShortName, '')))),
        @proceso_desc = UPPER(LTRIM(RTRIM(ISNULL(PT.Description, '')))),
        @procedure_name = LTRIM(RTRIM(ISNULL(PT.ProcedureName, '')))
    FROM PR_ProcessType PT (NOLOCK)
    WHERE PT.Company = @cia
      AND PT.ProcessType = @processtype;

    IF @proceso_shortname IN ('FIN_DE_MES', 'MENSUAL')
       OR @proceso_desc = 'MENSUAL'
       OR CHARINDEX('FIN DE MES', @proceso_desc) > 0
        SET @es_mensual = 1;

    IF @proceso_shortname = 'LIQUIDACION'
       OR @proceso_desc = 'LIQUIDACION'
       OR CHARINDEX('LIQUIDACION', @proceso_desc) > 0
        SET @es_liquidacion = 1;

    IF @es_mensual = 1 OR @es_liquidacion = 1
        SET @aplica_vias = 1;

    /* hm_aci / hm_aci2 mensual: no confrontar fórmulas; el SP es la vía de cálculo vigente. */
    IF LOWER(DB_NAME()) IN ('hm_aci', 'hm_aci2') AND @es_mensual = 1
        SET @omitir_formulas = 1;

    CREATE TABLE #errores (
        person      VARCHAR(20) NULL,
        name        VARCHAR(200) NULL,
        observacion VARCHAR(500) NOT NULL
    );

    CREATE TABLE #vias (
        formulacode VARCHAR(50) NOT NULL,
        via         CHAR(1) NOT NULL,
        PRIMARY KEY (formulacode, via)
    );

    CREATE TABLE #sp_nemonicos (
        formulacode VARCHAR(50) NOT NULL PRIMARY KEY
    );

    /* Permanentes duplicados: mismo concepto FlagFrecuencyType='P' más de una vez.
       Solo trabajadores activos (PR_Employee.Status = 'N'). */
    INSERT INTO #errores (person, name, observacion)
    SELECT
        D.Person,
        LTRIM(RTRIM(
            ISNULL(P.LastName1, '') + ' ' +
            ISNULL(P.LastName2, '') + ' ' +
            ISNULL(P.Name1, '') + ' ' +
            ISNULL(P.Name2, '')
        )),
        'tiene ' + CONVERT(VARCHAR(10), D.cnt)
            + ' asignaciones permanentes del concepto '
            + CASE
                WHEN LTRIM(RTRIM(ISNULL(C.FormulaCode, ''))) <> ''
                THEN LTRIM(RTRIM(C.FormulaCode))
                ELSE LTRIM(RTRIM(ISNULL(C.Description, D.Concept)))
              END
            + CASE
                WHEN LTRIM(RTRIM(ISNULL(C.Description, ''))) <> ''
                     AND LTRIM(RTRIM(ISNULL(C.FormulaCode, ''))) <> ''
                THEN ' (' + LTRIM(RTRIM(C.Description)) + ')'
                ELSE ''
              END
            + '. Solo debe tener una.'
    FROM (
        SELECT
            EC.Person,
            EC.Concept,
            COUNT(*) AS cnt
        FROM PR_EmployeeConcept EC (NOLOCK)
            INNER JOIN PR_Employee E (NOLOCK)
                ON E.Company = EC.Company
               AND E.Person = EC.Person
               AND E.PayRollType = EC.PayRollType
               AND UPPER(LTRIM(RTRIM(ISNULL(E.Status, '')))) = 'N'
        WHERE EC.Company = @cia
          AND EC.PayRollType = @payrolltype
          AND EC.FlagFrecuencyType = 'P'
        GROUP BY EC.Person, EC.Concept
        HAVING COUNT(*) > 1
    ) D
        INNER JOIN PR_Concept C (NOLOCK)
            ON C.Concept = D.Concept
           AND C.Company = @cia
        LEFT JOIN SY_Person P (NOLOCK)
            ON P.Person = D.Person
           AND P.Company = @cia;

    /* Traslapes vigentes en el periodo: mismo concepto cubriendo @period más de una vez. */
    IF @period <> ''
    BEGIN
        INSERT INTO #errores (person, name, observacion)
        SELECT
            D.Person,
            LTRIM(RTRIM(
                ISNULL(P.LastName1, '') + ' ' +
                ISNULL(P.LastName2, '') + ' ' +
                ISNULL(P.Name1, '') + ' ' +
                ISNULL(P.Name2, '')
            )),
            'tiene ' + CONVERT(VARCHAR(10), D.cnt)
                + ' asignaciones traslapadas del concepto '
                + CASE
                    WHEN LTRIM(RTRIM(ISNULL(C.FormulaCode, ''))) <> ''
                    THEN LTRIM(RTRIM(C.FormulaCode))
                    ELSE LTRIM(RTRIM(ISNULL(C.Description, D.Concept)))
                  END
                + CASE
                    WHEN LTRIM(RTRIM(ISNULL(C.Description, ''))) <> ''
                         AND LTRIM(RTRIM(ISNULL(C.FormulaCode, ''))) <> ''
                    THEN ' (' + LTRIM(RTRIM(C.Description)) + ')'
                    ELSE ''
                  END
                + ' vigentes en el periodo '
                + @period
                + '. Corrija los rangos de inicio/fin antes de calcular.'
        FROM (
            SELECT
                EC.Person,
                EC.Concept,
                COUNT(*) AS cnt
            FROM PR_EmployeeConcept EC (NOLOCK)
                INNER JOIN PR_Employee E (NOLOCK)
                    ON E.Company = EC.Company
                   AND E.Person = EC.Person
                   AND E.PayRollType = EC.PayRollType
                   AND UPPER(LTRIM(RTRIM(ISNULL(E.Status, '')))) = 'N'
            WHERE EC.Company = @cia
              AND EC.PayRollType = @payrolltype
              AND EC.PRPeriodStart <= @period
              AND (EC.PRPeriodEnd IS NULL OR EC.PRPeriodEnd >= @period)
            GROUP BY EC.Person, EC.Concept
            /* Cruce 1 Permanente + 1 Temporal se resuelve primando el Permanente
               y se advierte en sp_pr_validar_calculo_web; aquí solo bloqueamos
               traslapes con >1 Temporal o >1 Permanente vigentes en @period. */
            HAVING SUM(CASE WHEN EC.FlagFrecuencyType = 'T' THEN 1 ELSE 0 END) > 1
                OR SUM(CASE WHEN EC.FlagFrecuencyType = 'P' THEN 1 ELSE 0 END) > 1
        ) D
            INNER JOIN PR_Concept C (NOLOCK)
                ON C.Concept = D.Concept
               AND C.Company = @cia
            LEFT JOIN SY_Person P (NOLOCK)
                ON P.Person = D.Person;
    END

    /* Vías: mensual (M/F/S) o liquidación (L/F/S). */
    IF @aplica_vias = 0
    BEGIN
        SELECT
            LTRIM(RTRIM(ISNULL(person, ''))) AS person,
            LTRIM(RTRIM(ISNULL(name, ''))) AS name,
            LTRIM(RTRIM(observacion)) AS observacion
        FROM #errores
        ORDER BY observacion, person;
        RETURN;
    END

    /* M — Insertar en mensual (solo fin de mes / mensual; no aplica en liquidación) */
    IF @es_mensual = 1
    BEGIN
        INSERT INTO #vias (formulacode, via)
        SELECT DISTINCT
            UPPER(LTRIM(RTRIM(C.FormulaCode))),
            'M'
        FROM PR_Concept C (NOLOCK)
        WHERE C.Company = @cia
          AND ISNULL(C.flaginsertar, 'N') = 'M'
          AND LTRIM(RTRIM(ISNULL(C.FormulaCode, ''))) <> '';
    END

    /* L — Insertar en liquidación (solo proceso LIQUIDACION) */
    IF @es_liquidacion = 1
    BEGIN
        INSERT INTO #vias (formulacode, via)
        SELECT DISTINCT
            UPPER(LTRIM(RTRIM(C.FormulaCode))),
            'L'
        FROM PR_Concept C (NOLOCK)
        WHERE C.Company = @cia
          AND ISNULL(C.flaginsertar, 'N') = 'L'
          AND LTRIM(RTRIM(ISNULL(C.FormulaCode, ''))) <> '';
    END

    /* F — Fórmulas del proceso (omitido en hm_aci/hm_aci2 + mensual) */
    IF @omitir_formulas = 0
    BEGIN
        INSERT INTO #vias (formulacode, via)
        SELECT DISTINCT
            UPPER(LTRIM(RTRIM(C.FormulaCode))),
            'F'
        FROM PR_FormulaHeader FH (NOLOCK)
            INNER JOIN PR_Concept C (NOLOCK)
                ON FH.Concept = C.Concept
               AND C.Company = @cia
        WHERE FH.Company = @cia
          AND FH.Payrolltype = @payrolltype
          AND FH.Proccestype = @processtype
          AND LTRIM(RTRIM(ISNULL(C.FormulaCode, ''))) <> '';
    END

    /* S — Llamadas literales a sp_pr_registrar_concepto en el SP de cálculo */
    IF @procedure_name <> ''
       AND OBJECT_ID(@procedure_name) IS NOT NULL
    BEGIN
        SELECT @sp_def = OBJECT_DEFINITION(OBJECT_ID(@procedure_name));

        IF @sp_def IS NOT NULL AND LEN(@sp_def) > 0
        BEGIN
            DECLARE @pos INT = 1;
            DECLARE @def_len INT = LEN(@sp_def);
            DECLARE @line_start INT = 1;
            DECLARE @line NVARCHAR(MAX);
            DECLARE @ch NCHAR(1);
            DECLARE @tc_pos INT;
            DECLARE @q1 INT;
            DECLARE @q2 INT;
            DECLARE @code VARCHAR(50);

            WHILE @pos <= @def_len
            BEGIN
                SET @ch = SUBSTRING(@sp_def, @pos, 1);

                IF @ch IN (CHAR(10), CHAR(13))
                BEGIN
                    SET @line = SUBSTRING(@sp_def, @line_start, @pos - @line_start);
                    SET @line = LTRIM(RTRIM(@line));

                    IF CHARINDEX('--', @line) > 0
                        SET @line = LTRIM(RTRIM(LEFT(@line, CHARINDEX('--', @line) - 1)));

                    IF @line <> ''
                       AND @line LIKE '%sp_pr_registrar_concepto%'
                       AND @line NOT LIKE '%@nemonico%'
                    BEGIN
                        SET @tc_pos = CHARINDEX('@tc', @line);
                        IF @tc_pos > 0
                        BEGIN
                            SET @q1 = CHARINDEX('''', @line, @tc_pos);
                            IF @q1 > 0
                            BEGIN
                                SET @q2 = CHARINDEX('''', @line, @q1 + 1);
                                IF @q2 > @q1 + 1
                                BEGIN
                                    SET @code = UPPER(LTRIM(RTRIM(SUBSTRING(@line, @q1 + 1, @q2 - @q1 - 1))));
                                    IF @code <> ''
                                       AND @code NOT LIKE '%@%'
                                       AND NOT EXISTS (SELECT 1 FROM #sp_nemonicos S WHERE S.formulacode = @code)
                                    BEGIN
                                        INSERT INTO #sp_nemonicos (formulacode) VALUES (@code);
                                    END
                                END
                            END
                        END
                    END

                    IF @ch = CHAR(13) AND @pos < @def_len AND SUBSTRING(@sp_def, @pos + 1, 1) = CHAR(10)
                    BEGIN
                        SET @line_start = @pos + 2;
                        SET @pos = @pos + 1;
                    END
                    ELSE
                    BEGIN
                        SET @line_start = @pos + 1;
                    END
                END

                SET @pos = @pos + 1;
            END

            /* Última línea si el texto no termina en salto */
            IF @line_start <= @def_len
            BEGIN
                SET @line = LTRIM(RTRIM(SUBSTRING(@sp_def, @line_start, @def_len - @line_start + 1)));

                IF CHARINDEX('--', @line) > 0
                    SET @line = LTRIM(RTRIM(LEFT(@line, CHARINDEX('--', @line) - 1)));

                IF @line <> ''
                   AND @line LIKE '%sp_pr_registrar_concepto%'
                   AND @line NOT LIKE '%@nemonico%'
                BEGIN
                    SET @tc_pos = CHARINDEX('@tc', @line);
                    IF @tc_pos > 0
                    BEGIN
                        SET @q1 = CHARINDEX('''', @line, @tc_pos);
                        IF @q1 > 0
                        BEGIN
                            SET @q2 = CHARINDEX('''', @line, @q1 + 1);
                            IF @q2 > @q1 + 1
                            BEGIN
                                SET @code = UPPER(LTRIM(RTRIM(SUBSTRING(@line, @q1 + 1, @q2 - @q1 - 1))));
                                IF @code <> ''
                                   AND @code NOT LIKE '%@%'
                                   AND NOT EXISTS (SELECT 1 FROM #sp_nemonicos S WHERE S.formulacode = @code)
                                BEGIN
                                    INSERT INTO #sp_nemonicos (formulacode) VALUES (@code);
                                END
                            END
                        END
                    END
                END
            END
        END

        INSERT INTO #vias (formulacode, via)
        SELECT formulacode, 'S'
        FROM #sp_nemonicos;
    END

    INSERT INTO #errores (person, name, observacion)
    SELECT
        NULL,
        NULL,
        D.formulacode
            + CASE WHEN ISNULL(C.Description, '') <> '' THEN ' (' + LTRIM(RTRIM(C.Description)) + ')' ELSE '' END
            + N': configurado en m'
            + NCHAR(225) + N's de una v' + NCHAR(237) + N'a ('
            + STUFF((
                SELECT N', ' + CASE V2.via
                    WHEN 'M' THEN N'Insertar en mensual'
                    WHEN 'L' THEN N'Insertar en liquidaci' + NCHAR(243) + N'n'
                    WHEN 'Q' THEN N'Insertar en quincena'
                    WHEN 'S' THEN N'Procedimiento de c' + NCHAR(225) + N'lculo'
                    WHEN 'F' THEN N'F' + NCHAR(243) + N'rmulas del proceso'
                END
                FROM #vias V2
                WHERE V2.formulacode = D.formulacode
                ORDER BY V2.via
                FOR XML PATH(''), TYPE
            ).value('.', 'NVARCHAR(MAX)'), 1, 2, N'')
            + N'). Solo debe estar en una.'
    FROM (
        SELECT formulacode
        FROM #vias
        GROUP BY formulacode
        HAVING COUNT(DISTINCT via) > 1
    ) D
        LEFT JOIN PR_Concept C (NOLOCK)
            ON C.Company = @cia
           AND UPPER(LTRIM(RTRIM(C.FormulaCode))) = D.formulacode;

    SELECT
        LTRIM(RTRIM(ISNULL(person, ''))) AS person,
        LTRIM(RTRIM(ISNULL(name, ''))) AS name,
        LTRIM(RTRIM(observacion)) AS observacion
    FROM #errores
    ORDER BY observacion;
END
GO
