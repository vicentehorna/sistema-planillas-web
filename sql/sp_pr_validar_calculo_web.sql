/*
    Validaciones post-cálculo de planilla (módulo Procesar planilla).

    Usado por: POST /api/procesar-planilla/validar-calculo
    y al finalizar /ejecutar_calculo_streaming.

    Basado en: sp_pr_validar_calculo (legacy).

    Parámetros:
      @cia         — compañía
      @payrolltype — tipo de planilla
      @processtype — proceso
      @period      — periodo PRPeriod (ej. 20260505)

    Solo valida trabajadores con ingreso/reingreso <= ultimo dia del mes del periodo.
*/
CREATE OR ALTER PROCEDURE [dbo].[sp_pr_validar_calculo_web]
    @cia         VARCHAR(10),
    @payrolltype VARCHAR(20),
    @processtype VARCHAR(20),
    @period      VARCHAR(20)
AS
BEGIN
    SET NOCOUNT ON;

    SET @cia = LTRIM(RTRIM(ISNULL(@cia, '')));
    SET @payrolltype = LTRIM(RTRIM(ISNULL(@payrolltype, '')));
    SET @processtype = LTRIM(RTRIM(ISNULL(@processtype, '')));
    SET @period = LTRIM(RTRIM(ISNULL(@period, '')));

    DECLARE @fecha_fin_mes DATE;
    DECLARE @period_ym CHAR(6);
    DECLARE @proceso_shortname VARCHAR(50);

    SET @period_ym = LEFT(@period, 6);
    IF LEN(@period_ym) = 6 AND @period_ym NOT LIKE '%[^0-9]%'
        SET @fecha_fin_mes = EOMONTH(CONVERT(DATE, @period_ym + '01', 112));

    SELECT @proceso_shortname = LTRIM(RTRIM(ISNULL(PT.ShortName, '')))
    FROM PR_ProcessType PT (NOLOCK)
    WHERE PT.Company = @cia
      AND PT.ProcessType = @processtype;

    CREATE TABLE #errores (
        person      VARCHAR(20) NULL,
        name        VARCHAR(200) NULL,
        observacion VARCHAR(500) NOT NULL
    );

    CREATE TABLE #lista_rem_basica (
        person VARCHAR(20) NOT NULL PRIMARY KEY
    );

    CREATE TABLE #empleados_periodo (
        person VARCHAR(20) NOT NULL PRIMARY KEY
    );

    INSERT INTO #empleados_periodo (person)
    SELECT E.Person
    FROM PR_Employee E (NOLOCK)
    WHERE E.Company = @cia
      AND E.PayRollType = @payrolltype
      AND E.Status = 'N'
      AND (
            @fecha_fin_mes IS NULL
            OR CONVERT(DATE, ISNULL(E.ReEntryDate, E.EntryDate)) <= @fecha_fin_mes
          );

    /* Forma de pago EFECTIVO: no requiere banco, tipo ni número de cuenta de haberes. */
    CREATE TABLE #pago_efectivo (
        person VARCHAR(20) NOT NULL PRIMARY KEY
    );

    INSERT INTO #pago_efectivo (person)
    SELECT DISTINCT E.Person
    FROM PR_Employee E (NOLOCK)
        INNER JOIN #empleados_periodo EP ON E.Person = EP.person
        INNER JOIN TE_CollectionForm CF (NOLOCK)
            ON CF.CollectionForm = E.CollectionForm
           AND CF.Company = E.Company
    WHERE E.Company = @cia
      AND E.PayRollType = @payrolltype
      AND (
            UPPER(LTRIM(RTRIM(ISNULL(CF.Name, '')))) = 'EFECTIVO'
            OR UPPER(LTRIM(RTRIM(ISNULL(CF.Description, '')))) = 'EFECTIVO'
          );

    /* Permanente vigente: última P con PRPeriodStart <= @period.
       No mezclar temporales en el MAX (un T posterior invalidaba la P vigente). */
    INSERT INTO #lista_rem_basica (person)
    SELECT EC.Person
    FROM PR_EmployeeConcept EC (NOLOCK)
        INNER JOIN #empleados_periodo EP ON EC.Person = EP.person
        INNER JOIN PR_Concept C (NOLOCK)
            ON EC.Concept = C.Concept
           AND C.Company = @cia
    WHERE EC.Company = @cia
      AND EC.PayRollType = @payrolltype
      AND C.FormulaCode = 'REM_BASICA'
      AND EC.FlagFrecuencyType IN ('P', 'T')
      AND (
            (EC.FlagFrecuencyType = 'P' AND EC.PRPeriodStart <= @period)
            OR (EC.FlagFrecuencyType = 'T' AND @period BETWEEN EC.PRPeriodStart AND ISNULL(EC.PRPeriodEnd, EC.PRPeriodStart))
          )
      AND (
            EC.FlagFrecuencyType = 'T'
            OR (
                EC.FlagFrecuencyType = 'P'
                AND EC.PRPeriodStart = (
                    SELECT MAX(T.PRPeriodStart)
                    FROM PR_EmployeeConcept T (NOLOCK)
                    WHERE T.Company = EC.Company
                      AND T.Person = EC.Person
                      AND T.Concept = EC.Concept
                      AND T.PayRollType = EC.PayRollType
                      AND T.FlagFrecuencyType = 'P'
                      AND T.PRPeriodStart <= @period
                )
            )
          )
    GROUP BY EC.Person;

    /* hm_lumat2 (empresa del Estado): no existe Remuneración Básica como tal,
       por lo que no se exige el concepto REM_BASICA. */
    IF DB_NAME() <> 'hm_lumat2'
    BEGIN
        INSERT INTO #errores (person, name, observacion)
        SELECT
            E.Person,
            LTRIM(RTRIM(
                ISNULL(P.LastName1, '') + ' ' +
                ISNULL(P.LastName2, '') + ' ' +
                ISNULL(P.Name1, '') + ' ' +
                ISNULL(P.Name2, '')
            )),
            'No registra Remuneración Básica'
        FROM PR_Employee E (NOLOCK)
            INNER JOIN SY_Person P (NOLOCK) ON E.Person = P.Person
            INNER JOIN #empleados_periodo EP ON E.Person = EP.person
        WHERE E.Company = @cia
          AND E.PayRollType = @payrolltype
          AND E.Status = 'N'
          AND NOT EXISTS (
                SELECT 1 FROM #lista_rem_basica L WHERE L.person = E.Person
          );
    END

    IF @proceso_shortname = 'FIN_DE_MES'
    BEGIN
        ;WITH Totales AS (
            SELECT
                EPC.Person,
                SUM(CASE WHEN C.FormulaCode = 'TOTALINGRESO' THEN ISNULL(EPC.ConceptValueLo, 0) ELSE 0 END) AS total_ingresos,
                SUM(CASE WHEN C.FormulaCode = 'TOTALEGRESOS' THEN ISNULL(EPC.ConceptValueLo, 0) ELSE 0 END) AS total_egresos,
                SUM(CASE WHEN C.FormulaCode = 'NETO' THEN ISNULL(EPC.ConceptValueLo, 0) ELSE 0 END) AS neto
            FROM PR_EmployeePayRollConcept EPC (NOLOCK)
                INNER JOIN PR_Concept C (NOLOCK)
                    ON EPC.Concept = C.Concept
                   AND C.Company = @cia
            WHERE EPC.Company = @cia
              AND EPC.PayRollType = @payrolltype
              AND EPC.ProcessType = @processtype
              AND EPC.PRPeriod = @period
            GROUP BY EPC.Person
        )
        INSERT INTO #errores (person, name, observacion)
        SELECT
            E.Person,
            LTRIM(RTRIM(
                ISNULL(P.LastName1, '') + ' ' +
                ISNULL(P.LastName2, '') + ' ' +
                ISNULL(P.Name1, '') + ' ' +
                ISNULL(P.Name2, '')
            )),
            'Neto no coincide con Ingresos - Egresos'
        FROM Totales T
            INNER JOIN PR_Employee E (NOLOCK)
                ON T.Person = E.Person
               AND E.Company = @cia
               AND E.PayRollType = @payrolltype
               AND E.Status = 'N'
            INNER JOIN #empleados_periodo EP ON E.Person = EP.person
            INNER JOIN SY_Person P (NOLOCK) ON E.Person = P.Person
        /* Tolerancia 0.01: solo avisa si la diferencia supera un céntimo (redondeo). */
        WHERE ABS(
                (ROUND(T.total_ingresos, 2) - ROUND(T.total_egresos, 2))
                - ROUND(T.neto, 2)
              ) > 0.01;
    END

    /* Código PDT: solo conceptos de Ingresos (I) y Descuentos (D) con movimiento en el periodo. */
    INSERT INTO #errores (person, name, observacion)
    SELECT NULL, NULL, T.Description + ' no tiene código PDT'
    FROM (
        SELECT DISTINCT C.Description
        FROM PR_EmployeePayRollConcept EPC (NOLOCK)
            INNER JOIN PR_Concept C (NOLOCK) ON EPC.Concept = C.Concept
            INNER JOIN PR_ConceptType CT (NOLOCK)
                ON C.ConceptType = CT.ConceptType
        WHERE EPC.Company = @cia
          AND EPC.PayRollType = @payrolltype
          AND EPC.ProcessType = @processtype
          AND EPC.PRPeriod = @period
          AND ISNULL(C.pdt, '') = ''
          AND (
                LTRIM(RTRIM(CT.ShortName)) = 'I'
                OR (
                    LTRIM(RTRIM(CT.ShortName)) = 'D'
                    AND ISNULL(C.FormulaCode, '') <> 'ONP'
                )
              )
    ) T;

    /* Régimen de pensión: ficha (PR_Employee). Sin régimen = vacío o PDT 99 (SIN REGIMEN PENSIONARIO). */
    INSERT INTO #errores (person, name, observacion)
    SELECT
        E.Person,
        LTRIM(RTRIM(
            ISNULL(P.LastName1, '') + ' ' +
            ISNULL(P.LastName2, '') + ' ' +
            ISNULL(P.Name1, '') + ' ' +
            ISNULL(P.Name2, '')
        )),
        'Trabajador no tiene régimen de pensión'
    FROM PR_Employee E (NOLOCK)
        INNER JOIN SY_Person P (NOLOCK) ON E.Person = P.Person
        INNER JOIN #empleados_periodo EP ON E.Person = EP.person
        INNER JOIN PR_EmployeeCategory ECAT (NOLOCK)
            ON E.EmployeeCategory = ECAT.EmployeeCategory
           AND ECAT.PDT = '1'
        LEFT JOIN PR_PensionType PT (NOLOCK)
            ON PT.PensionType = E.PensionType
           AND (
                LTRIM(RTRIM(ISNULL(PT.Company, ''))) = ''
                OR LTRIM(RTRIM(PT.Company)) = E.Company
           )
    WHERE E.Company = @cia
      AND E.PayRollType = @payrolltype
      AND E.Status = 'N'
      AND (
            LTRIM(RTRIM(ISNULL(E.PensionType, ''))) = ''
            OR LTRIM(RTRIM(ISNULL(PT.PDT, ''))) = '99'
          );

    INSERT INTO #errores (person, name, observacion)
    SELECT T.Person, T.Name, 'Trabajador no tiene cargo'
    FROM (
        SELECT
            E.Person,
            LTRIM(RTRIM(
                ISNULL(P.LastName1, '') + ' ' +
                ISNULL(P.LastName2, '') + ' ' +
                ISNULL(P.Name1, '') + ' ' +
                ISNULL(P.Name2, '')
            )) AS Name,
            E.Position
        FROM PR_Employee E (NOLOCK)
            INNER JOIN SY_Person P (NOLOCK) ON E.Person = P.Person
            INNER JOIN #empleados_periodo EP ON E.Person = EP.person
        WHERE E.Company = @cia
          AND E.PayRollType = @payrolltype
          AND E.Status = 'N'
    ) T
    WHERE ISNULL(T.Position, '') = '';

    INSERT INTO #errores (person, name, observacion)
    SELECT T.Person, T.Name, 'Trabajador no tiene cuenta bancaria'
    FROM (
        SELECT
            E.Person,
            LTRIM(RTRIM(
                ISNULL(P.LastName1, '') + ' ' +
                ISNULL(P.LastName2, '') + ' ' +
                ISNULL(P.Name1, '') + ' ' +
                ISNULL(P.Name2, '')
            )) AS Name,
            E.SalaryAccount
        FROM PR_Employee E (NOLOCK)
            INNER JOIN SY_Person P (NOLOCK) ON E.Person = P.Person
            INNER JOIN #empleados_periodo EP ON E.Person = EP.person
        WHERE E.Company = @cia
          AND E.PayRollType = @payrolltype
          AND E.Status = 'N'
    ) T
    WHERE ISNULL(T.SalaryAccount, '') = ''
      AND NOT EXISTS (SELECT 1 FROM #pago_efectivo PE WHERE PE.person = T.Person);

    INSERT INTO #errores (person, name, observacion)
    SELECT T.Person, T.Name, 'Trabajador no tiene banco de haberes'
    FROM (
        SELECT
            E.Person,
            LTRIM(RTRIM(
                ISNULL(P.LastName1, '') + ' ' +
                ISNULL(P.LastName2, '') + ' ' +
                ISNULL(P.Name1, '') + ' ' +
                ISNULL(P.Name2, '')
            )) AS Name,
            E.SalaryBank
        FROM PR_Employee E (NOLOCK)
            INNER JOIN SY_Person P (NOLOCK) ON E.Person = P.Person
            INNER JOIN #empleados_periodo EP ON E.Person = EP.person
        WHERE E.Company = @cia
          AND E.PayRollType = @payrolltype
          AND E.Status = 'N'
    ) T
    WHERE ISNULL(T.SalaryBank, '') = ''
      AND NOT EXISTS (SELECT 1 FROM #pago_efectivo PE WHERE PE.person = T.Person);

    INSERT INTO #errores (person, name, observacion)
    SELECT T.Person, T.Name, 'Trabajador no tiene tipo cuenta de haberes'
    FROM (
        SELECT
            E.Person,
            LTRIM(RTRIM(
                ISNULL(P.LastName1, '') + ' ' +
                ISNULL(P.LastName2, '') + ' ' +
                ISNULL(P.Name1, '') + ' ' +
                ISNULL(P.Name2, '')
            )) AS Name,
            E.SalaryAccountType
        FROM PR_Employee E (NOLOCK)
            INNER JOIN SY_Person P (NOLOCK) ON E.Person = P.Person
            INNER JOIN #empleados_periodo EP ON E.Person = EP.person
        WHERE E.Company = @cia
          AND E.PayRollType = @payrolltype
          AND E.Status = 'N'
    ) T
    WHERE ISNULL(T.SalaryAccountType, '') = ''
      AND NOT EXISTS (SELECT 1 FROM #pago_efectivo PE WHERE PE.person = T.Person);

    INSERT INTO #errores (person, name, observacion)
    SELECT T.Person, T.Name, 'Trabajador no tiene perfil contable'
    FROM (
        SELECT
            E.Person,
            LTRIM(RTRIM(
                ISNULL(P.LastName1, '') + ' ' +
                ISNULL(P.LastName2, '') + ' ' +
                ISNULL(P.Name1, '') + ' ' +
                ISNULL(P.Name2, '')
            )) AS Name,
            E.AccountProfile
        FROM PR_Employee E (NOLOCK)
            INNER JOIN SY_Person P (NOLOCK) ON E.Person = P.Person
            INNER JOIN #empleados_periodo EP ON E.Person = EP.person
        WHERE E.Company = @cia
          AND E.PayRollType = @payrolltype
          AND E.Status = 'N'
    ) T
    WHERE ISNULL(T.AccountProfile, '') = '';

    /* Traslapes vigentes en el periodo: provoca error 512 al calcular. */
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
            + ' vigentes en el periodo. Corrija los rangos de inicio/fin.'
    FROM (
        SELECT
            EC.Person,
            EC.Concept,
            COUNT(*) AS cnt
        FROM PR_EmployeeConcept EC (NOLOCK)
            INNER JOIN #empleados_periodo EP ON EC.Person = EP.person
        WHERE EC.Company = @cia
          AND EC.PayRollType = @payrolltype
          AND EC.PRPeriodStart <= @period
          AND (EC.PRPeriodEnd IS NULL OR EC.PRPeriodEnd >= @period)
        GROUP BY EC.Person, EC.Concept
        HAVING SUM(CASE WHEN EC.FlagFrecuencyType = 'T' THEN 1 ELSE 0 END) > 1
            OR SUM(CASE WHEN EC.FlagFrecuencyType = 'P' THEN 1 ELSE 0 END) > 1
    ) D
        INNER JOIN PR_Concept C (NOLOCK)
            ON C.Concept = D.Concept
           AND C.Company = @cia
        LEFT JOIN SY_Person P (NOLOCK)
            ON P.Person = D.Person;

    /* Cruce / inconsistencia Permanente (P) + Temporal (T) para el mismo concepto:
       en el cálculo prima el Permanente, pero se advierte al usuario para depurar. */
    INSERT INTO #errores (person, name, observacion)
    SELECT
        D.Person,
        LTRIM(RTRIM(
            ISNULL(P.LastName1, '') + ' ' +
            ISNULL(P.LastName2, '') + ' ' +
            ISNULL(P.Name1, '') + ' ' +
            ISNULL(P.Name2, '')
        )),
        CASE
            WHEN D.cruce_vigente = 1 THEN
                'Cruce Permanente/Temporal en concepto '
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
                + ' en periodo ' + @period
                + ': prima el Permanente. Revise la asignación temporal.'
            ELSE
                'Inconsistencia en concepto '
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
                + ': tiene Permanente y Temporal (' + D.max_temp_start + '); prima el Permanente. Revise las asignaciones.'
        END
    FROM (
        SELECT
            ECP.Person,
            ECP.Concept,
            MAX(CASE WHEN @period BETWEEN ECT.PRPeriodStart AND ISNULL(ECT.PRPeriodEnd, ECT.PRPeriodStart) THEN 1 ELSE 0 END) AS cruce_vigente,
            MAX(ECT.PRPeriodStart) AS max_temp_start
        FROM PR_EmployeeConcept ECP (NOLOCK)
            INNER JOIN #empleados_periodo EP ON ECP.Person = EP.person
            INNER JOIN PR_EmployeeConcept ECT (NOLOCK)
                ON ECT.Company = ECP.Company
               AND ECT.Person = ECP.Person
               AND ECT.Concept = ECP.Concept
               AND ECT.PayRollType = ECP.PayRollType
               AND ECT.FlagFrecuencyType = 'T'
        WHERE ECP.Company = @cia
          AND ECP.PayRollType = @payrolltype
          AND ECP.FlagFrecuencyType = 'P'
          AND ECP.PRPeriodStart <= @period
          AND (
                (@period BETWEEN ECT.PRPeriodStart AND ISNULL(ECT.PRPeriodEnd, ECT.PRPeriodStart))
                OR ECT.PRPeriodStart >= ECP.PRPeriodStart
              )
        GROUP BY ECP.Person, ECP.Concept
    ) D
        INNER JOIN PR_Concept C (NOLOCK)
            ON C.Concept = D.Concept
           AND C.Company = @cia
        LEFT JOIN SY_Person P (NOLOCK)
            ON P.Person = D.Person;

    SELECT
        LTRIM(RTRIM(ISNULL(person, ''))) AS person,
        LTRIM(RTRIM(ISNULL(name, ''))) AS name,
        LTRIM(RTRIM(observacion)) AS observacion
    FROM #errores
    ORDER BY name, observacion;
END
GO
