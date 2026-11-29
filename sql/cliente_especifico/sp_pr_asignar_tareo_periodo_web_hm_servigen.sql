/*
    Asignación de tareo → conceptos + descansos médicos (PLAME) — hm_servigen.

    Equivalente set-based de:
      - sp_pr_interfazplanillas      → PR_EmployeeConcept vía PR_AccountType.code
      - sp_pr_actualiza_descansosmedicos → PR_EmployeeMedicalRest

    Códigos RegisterType Servigen: AS, FI, FJ, VC, DM, DO, FR, LCG, LSG, RT, DU, …
    Independiente de hm_ngservicios / hm_ultra (otros códigos y mapeos).

    Usado por: POST /api/tareo-ng/asignacion/procesar (cuando BD = hm_servigen)
*/
CREATE OR ALTER PROCEDURE [dbo].[sp_pr_asignar_tareo_periodo_web]
    @cia           VARCHAR(4),
    @period        VARCHAR(8),
    @payrolltype   VARCHAR(20),
    @person_all    CHAR(1) = 'Y',
    @person        VARCHAR(20) = NULL,
    @repunit_all   CHAR(1) = 'Y',
    @repunit       VARCHAR(20) = NULL,
    @cesados       CHAR(1) = 'T',
    @xlastuser     VARCHAR(20) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @inicio CHAR(8);
    DECLARE @fin CHAR(8);
    DECLARE @now DATETIME = GETDATE();
    DECLARE @personas INT = 0;
    DECLARE @conceptos INT = 0;
    DECLARE @eventos INT = 0;
    DECLARE @flag31 CHAR(1);

    SET @cia = LTRIM(RTRIM(ISNULL(@cia, '')));
    SET @period = LTRIM(RTRIM(ISNULL(@period, '')));
    SET @payrolltype = LTRIM(RTRIM(ISNULL(@payrolltype, '')));
    SET @person_all = UPPER(LEFT(LTRIM(RTRIM(ISNULL(@person_all, 'Y'))), 1));
    SET @person = NULLIF(LTRIM(RTRIM(ISNULL(@person, ''))), '');
    SET @repunit_all = UPPER(LEFT(LTRIM(RTRIM(ISNULL(@repunit_all, 'Y'))), 1));
    SET @repunit = NULLIF(LTRIM(RTRIM(ISNULL(@repunit, ''))), '');
    IF @repunit IN ('0', '*') SET @repunit = NULL;
    SET @cesados = UPPER(LEFT(LTRIM(RTRIM(ISNULL(@cesados, 'T'))), 1));
    SET @xlastuser = NULLIF(LTRIM(RTRIM(ISNULL(@xlastuser, ''))), '');
    IF @xlastuser IS NULL SET @xlastuser = 'WEB';
    IF @person_all NOT IN ('Y', 'N') SET @person_all = 'Y';
    IF @repunit_all NOT IN ('Y', 'N') SET @repunit_all = 'Y';
    IF @cesados NOT IN ('T', 'Y', 'N') SET @cesados = 'T';

    IF @cia = '' OR @period = '' OR @payrolltype = ''
    BEGIN
        RAISERROR('Indique compañía, periodo y tipo de planilla.', 16, 1);
        RETURN;
    END;

    IF @person_all = 'N' AND @person IS NULL
    BEGIN
        RAISERROR('Indique la persona a procesar.', 16, 1);
        RETURN;
    END;

    IF @repunit_all = 'N' AND @repunit IS NULL
    BEGIN
        RAISERROR('Indique la unidad a procesar.', 16, 1);
        RETURN;
    END;

    SELECT
        @inicio = CONVERT(VARCHAR(8), CADateBegin, 112),
        @fin = CONVERT(VARCHAR(8), CADateEnd, 112)
    FROM PR_Period (NOLOCK)
    WHERE Company = @cia
      AND PRPeriod = @period
      AND PayRollType = @payrolltype;

    IF @inicio IS NULL OR @fin IS NULL
    BEGIN
        RAISERROR('No existe el periodo indicado para la planilla.', 16, 1);
        RETURN;
    END;

    SET @flag31 = CASE
        WHEN DATEDIFF(DAY, CONVERT(DATETIME, @inicio), DATEADD(MONTH, 1, CONVERT(DATETIME, @inicio))) = 31
        THEN 'Y' ELSE 'N'
    END;

    BEGIN TRY
        BEGIN TRAN;

        /* ---------- Agregados por persona (códigos Servigen) ---------- */
        IF OBJECT_ID('tempdb..#agg') IS NOT NULL DROP TABLE #agg;

        SELECT
            B.Person AS dni,
            ISNULL(RH.horas, 0) AS horas,
            ISNULL(RH.h25, 0) AS h25,
            ISNULL(RH.h35, 0) AS h35,
            ISNULL(RH.tarde, 0) AS tarde,
            ISNULL(RH.faltas_inj, 0) AS faltas_inj,
            ISNULL(RH.faltas_jus, 0) AS faltas_jus,
            ISNULL(RH.vacas, 0) AS vacas,
            ISNULL(RH.dm, 0) AS dm,
            ISNULL(RH.durg, 0) AS durg,
            ISNULL(RH.lcg, 0) AS lcg,
            ISNULL(RH.lsg, 0) AS lsg,
            ISNULL(RH.feriados, 0) AS feriados,
            ISNULL(RH.domingo, 0) AS domingo,
            ISNULL(RH.normales, 0) AS normales,
            ISNULL(RH.retorno, 0) AS retorno,
            E.PayRollType AS payrolltype_emp,
            E.CostCenter AS costcenter,
            E.Costcentername AS costcentercode,
            CONVERT(NUMERIC(19, 4), 0) AS dias_as,
            CONVERT(NUMERIC(19, 4), 0) AS horas_as
        INTO #agg
        FROM (
            SELECT DISTINCT RH0.Person
            FROM PR_REGISTERHOUR RH0 (NOLOCK)
            INNER JOIN PR_Employee E0 (NOLOCK)
                ON E0.Person = RH0.Person
               AND E0.Company = @cia
               AND E0.Status = 'N'
            WHERE LTRIM(RTRIM(RH0.Company)) = @cia
              AND RH0.Payrolltype = @payrolltype
              AND CONVERT(VARCHAR(8), RH0.RegisterDate, 112) BETWEEN @inicio AND @fin
              AND (@person_all = 'Y' OR RH0.Person = @person)
              AND (@repunit_all = 'Y' OR RH0.ReplicationUnit = @repunit)
              AND (
                    @cesados = 'T'
                 OR (@cesados = 'Y' AND E0.CeaseDate IS NOT NULL)
                 OR (@cesados = 'N' AND E0.CeaseDate IS NULL)
              )
        ) B
        INNER JOIN PR_Employee E (NOLOCK)
            ON E.Person = B.Person AND E.Company = @cia AND E.Status = 'N'
        LEFT JOIN (
            SELECT
                a.Person,
                SUM(ISNULL(a.hourday, 0)) AS horas,
                SUM(ISNULL(a.extrahour25, 0)) AS h25,
                SUM(ISNULL(a.extrahour35, 0)) AS h35,
                SUM(ISNULL(a.movilidad, 0)) AS tarde,
                SUM(CASE WHEN RTRIM(a.RegisterType) = 'FI' THEN 1 ELSE 0 END) AS faltas_inj,
                SUM(CASE WHEN RTRIM(a.RegisterType) = 'FJ' THEN 1 ELSE 0 END) AS faltas_jus,
                SUM(CASE WHEN RTRIM(a.RegisterType) = 'VC' THEN 1 ELSE 0 END) AS vacas,
                SUM(CASE WHEN RTRIM(a.RegisterType) = 'DM' THEN 1 ELSE 0 END) AS dm,
                SUM(CASE WHEN RTRIM(a.RegisterType) = 'DU' THEN 1 ELSE 0 END) AS durg,
                SUM(CASE WHEN RTRIM(a.RegisterType) = 'LCG' THEN 1 ELSE 0 END) AS lcg,
                SUM(CASE WHEN RTRIM(a.RegisterType) = 'LSG' THEN 1 ELSE 0 END) AS lsg,
                SUM(CASE WHEN RTRIM(a.RegisterType) = 'FR' THEN 1 ELSE 0 END) AS feriados,
                SUM(CASE WHEN RTRIM(a.RegisterType) = 'DO' THEN 1 ELSE 0 END) AS domingo,
                SUM(CASE WHEN RTRIM(a.RegisterType) = 'AS' THEN 1 ELSE 0 END) AS normales,
                SUM(CASE WHEN RTRIM(a.RegisterType) = 'RT' THEN 1 ELSE 0 END) AS retorno
            FROM PR_REGISTERHOUR a (NOLOCK)
            WHERE LTRIM(RTRIM(a.Company)) = @cia
              AND a.Payrolltype = @payrolltype
              AND CONVERT(VARCHAR(8), a.RegisterDate, 112) BETWEEN @inicio AND @fin
              AND (@person_all = 'Y' OR a.Person = @person)
              AND (@repunit_all = 'Y' OR a.ReplicationUnit = @repunit)
            GROUP BY a.Person
        ) RH ON RH.Person = B.Person;

        CREATE CLUSTERED INDEX IX_agg_dni ON #agg (dni);

        /* AS / HRS: misma base que sp_pr_interfazplanillas (f_pr_diasplanilla) */
        UPDATE A
        SET dias_as = ISNULL(dbo.f_pr_diasplanilla(@cia, @period, A.dni), 0),
            horas_as = ISNULL(dbo.f_pr_diasplanilla(@cia, @period, A.dni), 0) * 8
        FROM #agg A;

        /* DM tope 30 en meses de 31 días (legado) */
        IF @flag31 = 'Y'
            UPDATE #agg SET dm = CASE WHEN dm > 30 THEN 30 ELSE dm END;

        SELECT @personas = COUNT(*) FROM #agg;

        /* ---------- Conceptos vía PR_AccountType ---------- */
        IF OBJECT_ID('tempdb..#concept_vals') IS NOT NULL DROP TABLE #concept_vals;
        SELECT
            A.dni AS Person,
            AT.concept AS Concept,
            MAX(V.ConceptValue) AS ConceptValue
        INTO #concept_vals
        FROM #agg A
        CROSS APPLY (
            VALUES
                ('FI',  A.faltas_inj),
                ('FJ',  A.faltas_jus),
                ('VC',  A.vacas),
                ('DM',  A.dm),
                ('DO',  A.domingo),
                ('FR',  A.feriados),
                ('LCG', A.lcg),
                ('LSG', A.lsg),
                ('AS',  A.dias_as),
                ('TAR', A.tarde),
                ('H25', A.h25),
                ('H35', A.h35),
                ('HRS', A.horas_as),
                ('RT',  A.retorno),
                ('DU',  A.durg)
        ) V (code, ConceptValue)
        INNER JOIN PR_AccountType AT (NOLOCK)
            ON AT.Company = @cia
           AND AT.code = V.code
           AND ISNULL(AT.concept, '') <> ''
        WHERE V.ConceptValue > 0
        GROUP BY A.dni, AT.concept;

        /* Igual que el SP legado: borra el concepto del periodo aunque no sea TAREO */
        DELETE EC
        FROM PR_EmployeeConcept EC
        INNER JOIN #concept_vals V
            ON V.Person = EC.Person
           AND V.Concept = EC.Concept
        WHERE EC.Company = @cia
          AND EC.PRPeriodStart = @period
          AND EC.PayRollType = @payrolltype;

        DELETE EC
        FROM PR_EmployeeConcept EC
        INNER JOIN #agg A ON A.dni = EC.Person
        WHERE EC.Company = @cia
          AND EC.XLastUser = 'TAREO'
          AND EC.PRPeriodStart = @period
          AND EC.PayRollType = @payrolltype;

        INSERT INTO PR_EmployeeConcept (
            Person, Company, Concept, PayRollType, PRPeriodStart, CostCenter, PRPeriodEnd,
            ConceptValue, Application, ConceptCurrency, ConceptValueLo, ConceptValueEx,
            ExchangeRate, FlagApplyFormula, FlagFrecuencyType, ReplicationUnit,
            XLastUser, XLastDate, CostCenterCode, PercentageDistribution
        )
        SELECT
            V.Person,
            @cia,
            V.Concept,
            @payrolltype,
            @period,
            A.costcenter,
            @period,
            V.ConceptValue,
            'PR',
            'LO',
            V.ConceptValue,
            0,
            3.00,
            'N',
            'T',
            'LIMA',
            'TAREO',
            @now,
            A.costcentercode,
            'D'
        FROM #concept_vals V
        INNER JOIN #agg A ON A.dni = V.Person;

        SET @conceptos = @@ROWCOUNT;

        /* ---------- Descansos médicos / PLAME (como Ultra + legado Servigen) ---------- */
        DELETE MR
        FROM PR_EmployeeMedicalRest MR
        INNER JOIN #agg A ON A.dni = MR.Person
        WHERE MR.Company = @cia
          AND MR.PRPeriod = @period;

        IF OBJECT_ID('tempdb..#dm_map') IS NOT NULL DROP TABLE #dm_map;
        SELECT v.RegisterType, t.MedicalRestType, t.pdt
        INTO #dm_map
        FROM (VALUES
            ('DM', '20'),  -- enfermedad / accidente (primeros 20 días)
            ('FI', '07'),  -- falta no justificada
            ('FJ', '06'),  -- caso fortuito / falta justificada
            ('RT', '08'),  -- retorno / temporada
            ('LSG','05'),  -- licencia sin goce
            ('LCG','26'),  -- licencia con goce
            ('DU', '05'),  -- decreto urgencia → sin goce (legado comentado usaba 05)
            ('SP', '01'),  -- sanción disciplinaria
            ('LP', '28')   -- paternidad
        ) v (RegisterType, pdt)
        INNER JOIN PR_MedicalRestType t (NOLOCK)
            ON t.Company = @cia AND t.pdt = v.pdt;

        IF OBJECT_ID('tempdb..#dm_base') IS NOT NULL DROP TABLE #dm_base;
        SELECT
            A.dni AS Person,
            ISNULL(MAX(MR.line), 0) AS maxline
        INTO #dm_base
        FROM #agg A
        LEFT JOIN PR_EmployeeMedicalRest MR (NOLOCK)
            ON MR.Company = @cia
           AND MR.Person = A.dni
           AND MR.PRPeriod < @period
        GROUP BY A.dni;

        INSERT INTO PR_EmployeeMedicalRest (
            Person, Company, line, MedicalRestType, DateBegin, DateEnd, Days,
            PRPeriod, PayReponsableFlag, Status, ReplicationUnit, XLastUser, XLastDate,
            CostCenter, CostCenterCode
        )
        SELECT
            S.Person,
            S.Company,
            ROW_NUMBER() OVER (PARTITION BY S.Person ORDER BY S.RegisterDate, S.MedicalRestType)
                + ISNULL(B.maxline, 0) AS line,
            S.MedicalRestType,
            S.RegisterDate,
            S.RegisterDate,
            1,
            @period,
            CASE WHEN S.pdt IN ('21', '22') THEN 'S' ELSE 'E' END,
            'P',
            'LIMA',
            'TAREO',
            @now,
            A.costcenter,
            A.costcentercode
        FROM (
            SELECT
                RH.Person,
                RH.Company,
                RH.RegisterDate,
                M.MedicalRestType,
                M.pdt
            FROM PR_REGISTERHOUR RH (NOLOCK)
            INNER JOIN #agg A0 ON A0.dni = RH.Person
            INNER JOIN #dm_map M ON M.RegisterType = RTRIM(RH.RegisterType)
            WHERE LTRIM(RTRIM(RH.Company)) = @cia
              AND RH.Payrolltype = @payrolltype
              AND CONVERT(VARCHAR(8), RH.RegisterDate, 112) BETWEEN @inicio AND @fin
              AND (@repunit_all = 'Y' OR RH.ReplicationUnit = @repunit)
        ) S
        INNER JOIN #agg A ON A.dni = S.Person
        INNER JOIN #dm_base B ON B.Person = S.Person;

        SET @eventos = @@ROWCOUNT;

        COMMIT TRAN;

        SELECT
            1 AS ok,
            @personas AS personas,
            @conceptos AS conceptos,
            @eventos AS eventos,
            CAST(
                'Asignación Servigen completada (conceptos + descansos médicos).'
                AS VARCHAR(255)
            ) AS mensaje;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRAN;
        DECLARE @err NVARCHAR(4000) = ERROR_MESSAGE();
        RAISERROR(@err, 16, 1);
    END CATCH
END
GO
