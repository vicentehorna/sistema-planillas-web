/*
    hm_zilicom — sp_pr_dias_vacaciones_normales (adaptado)

    Completa en la planilla (PR_EmployeePayRollConcept, proceso FIN_DE_MES) los días de
    vacaciones registrados en PR_VacationDetail que NO figuran en los conceptos:
        VacationType 'D'  ->  DIAS_VACAC_NORMAL
        VacationType 'V'  ->  DIAS_VACAC_VENTA

    Diferencias vs. versión antigua (PR_VacationPay):
      - NO borra lo existente: solo inserta periodos faltantes y corrige los que difieren.
      - Fuente: PR_VacationDetail (la que edita el Registro de Vacaciones).
      - Solo afecta el trabajador indicado (@person).
      - @simular = 1 solo devuelve el plan (no modifica nada).

    Parámetros:
      @cia        compañía (ej. SB02)
      @person     DNI / código trabajador
      @xlastuser  usuario auditoría (default 'MASIVO')
      @simular    1 = solo mostrar, 0 = aplicar

    Resultset: prperiod, formulacode, dias_detalle, dias_planilla, accion
               accion: INSERTAR / ACTUALIZAR / OK  (SIMULAR no cambia datos)
*/
CREATE OR ALTER PROCEDURE [dbo].[sp_pr_dias_vacaciones_normales]
    @cia       VARCHAR(4),
    @person    VARCHAR(20),
    @xlastuser VARCHAR(30) = 'MASIVO',
    @simular   BIT = 0
AS
BEGIN
    SET NOCOUNT ON;

    SET @cia = LTRIM(RTRIM(ISNULL(@cia, '')));
    SET @person = LTRIM(RTRIM(ISNULL(@person, '')));
    SET @xlastuser = LEFT(ISNULL(NULLIF(LTRIM(RTRIM(@xlastuser)), ''), 'MASIVO'), 30);

    IF @cia = '' OR @person = ''
    BEGIN
        RAISERROR('Indique compañía y trabajador.', 16, 1);
        RETURN;
    END;

    DECLARE @process VARCHAR(20), @payroll VARCHAR(20), @unit VARCHAR(20);

    SELECT @process = ProcessType
    FROM PR_ProcessType (NOLOCK)
    WHERE ShortName = 'FIN_DE_MES' AND Company = @cia;

    SELECT @payroll = PayRollType, @unit = ReplicationUnit
    FROM PR_Employee (NOLOCK)
    WHERE Company = @cia AND Person = @person;

    IF @process IS NULL
    BEGIN
        RAISERROR('No existe el proceso FIN_DE_MES en la compañía.', 16, 1);
        RETURN;
    END;
    IF @payroll IS NULL
    BEGIN
        RAISERROR('El trabajador no existe en la compañía.', 16, 1);
        RETURN;
    END;

    CREATE TABLE #plan (
        prperiod      VARCHAR(20),
        concept       VARCHAR(20),
        formulacode   VARCHAR(30),
        dias_detalle  INT,
        dias_planilla DECIMAL(18, 4) NULL,
        accion        VARCHAR(12)
    );

    INSERT INTO #plan (prperiod, concept, formulacode, dias_detalle, dias_planilla, accion)
    SELECT
        d.PRPeriod,
        c.Concept,
        c.FormulaCode,
        d.dias,
        e.ConceptValue,
        CASE
            WHEN e.Concept IS NULL THEN 'INSERTAR'
            WHEN ISNULL(e.ConceptValue, 0) <> d.dias THEN 'ACTUALIZAR'
            ELSE 'OK'
        END
    FROM (
        SELECT PRPeriod,
               CASE VacationType WHEN 'D' THEN 'DIAS_VACAC_NORMAL' ELSE 'DIAS_VACAC_VENTA' END AS formulacode,
               SUM(Days) AS dias
        FROM PR_VacationDetail (NOLOCK)
        WHERE Company = @cia AND Person = @person AND VacationType IN ('D', 'V')
          AND LTRIM(RTRIM(ISNULL(PRPeriod, ''))) <> ''
        GROUP BY PRPeriod, CASE VacationType WHEN 'D' THEN 'DIAS_VACAC_NORMAL' ELSE 'DIAS_VACAC_VENTA' END
    ) d
    INNER JOIN PR_Concept c (NOLOCK)
        ON c.Company = @cia AND c.FormulaCode = d.formulacode
    LEFT JOIN PR_EmployeePayRollConcept e (NOLOCK)
        ON e.Company = @cia AND e.Person = @person AND e.Concept = c.Concept
       AND e.ProcessType = @process AND e.PayRollType = @payroll
       AND e.PRPeriod = d.PRPeriod
    WHERE d.dias > 0;

    IF ISNULL(@simular, 0) = 0
    BEGIN
        BEGIN TRY
            BEGIN TRAN;

            UPDATE e
            SET ConceptValue = p.dias_detalle,
                ConceptValueLo = p.dias_detalle,
                XLastUser = @xlastuser,
                XLastDate = GETDATE()
            FROM PR_EmployeePayRollConcept e
            INNER JOIN #plan p
                ON p.concept = e.Concept AND p.prperiod = e.PRPeriod
            WHERE e.Company = @cia AND e.Person = @person
              AND e.ProcessType = @process AND e.PayRollType = @payroll
              AND p.accion = 'ACTUALIZAR';

            INSERT INTO PR_EmployeePayRollConcept
                (Concept, Person, Company, ProcessType, PayRollType, PRPeriod,
                 ConceptValue, FlagIsMonetary, ConceptCurrency, ConceptValueLo, ConceptValueEx,
                 ExchangeRate, ReplicationUnit, XLastUser, XLastDate, flagPayment)
            SELECT p.concept, @person, @cia, @process, @payroll, p.prperiod,
                   p.dias_detalle, 'N', 'LO', p.dias_detalle, p.dias_detalle,
                   3, ISNULL(@unit, '10'), @xlastuser, GETDATE(), 'N'
            FROM #plan p
            WHERE p.accion = 'INSERTAR';

            COMMIT TRAN;
        END TRY
        BEGIN CATCH
            IF @@TRANCOUNT > 0 ROLLBACK TRAN;
            DECLARE @msg NVARCHAR(2000) = ERROR_MESSAGE();
            RAISERROR(@msg, 16, 1);
            RETURN;
        END CATCH;
    END;

    SELECT prperiod, formulacode, dias_detalle, dias_planilla, accion
    FROM #plan
    ORDER BY prperiod, formulacode;
END
GO
