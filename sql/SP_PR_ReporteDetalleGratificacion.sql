/*
    Detalle de Gratificaciones por trabajador (semestre computable).
    Usado por: POST /api/reportes/detalle-grati (reporte_detalle_grati.html).

    Requiere GRATIFICACION calculada en el periodo (PR_ProcessType.ShortName = 'GRATIFICACION').
    Solo periodos de julio (07) o diciembre (12).

    Filas:
      - Diciembre YYYY: Julio..Diciembre del mismo año (desc: Dic→Jul)
      - Julio YYYY: Enero..Junio del mismo año (desc: Jun→Ene)

    Columnas: horas extras, bono, feriado, comisión, ausencias
    (CANT_DIAS_AUSENCIA + LSG + DIASUSPENSION + DIAS_POR_FUERA).

    Usa: f_getSumaConceptoPromedio, f_getMesesDividir.
*/
CREATE OR ALTER PROCEDURE [dbo].[SP_PR_ReporteDetalleGratificacion]
    @cia          VARCHAR(20),
    @payrolltype  VARCHAR(20),
    @period       VARCHAR(20),
    @person       VARCHAR(20)
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @fechaingreso DATETIME;
    DECLARE @ceasedate    DATETIME;
    DECLARE @extras       VARCHAR(50) = 'C_HORASEXTRAS';
    DECLARE @bono         VARCHAR(50) = 'SOBRETASA_NOCHE';
    DECLARE @feriado      VARCHAR(50) = 'FERIADOS';
    DECLARE @comision     VARCHAR(50) = 'COMISION';
    DECLARE @faltas       VARCHAR(50) = 'CANT_DIAS_AUSENCIA';
    DECLARE @lsg          VARCHAR(50) = 'DIASLICSGOCE';
    DECLARE @lsg2         VARCHAR(50) = 'DIAS_LIC_SINGOCE';
    DECLARE @lsg3         VARCHAR(50) = 'DIASLICSINGOCE';
    DECLARE @lsg4         VARCHAR(50) = 'DIASSINGOCE';
    DECLARE @lsg5         VARCHAR(50) = 'DIAS_LICENCIA_SIN_GO';
    DECLARE @susp         VARCHAR(50) = 'DIASUSPENSION';
    DECLARE @porfuera     VARCHAR(50) = 'DIAS_POR_FUERA';
    DECLARE @mes          INT = 0;
    DECLARE @yyyy         INT;
    DECLARE @mm           INT;
    DECLARE @fechaIniSem  DATE;
    DECLARE @fechaFinSem  DATE;
    DECLARE @fechaIniCalc DATE;
    DECLARE @fechaFinCalc DATE;
    DECLARE @basePeriod   DATETIME;
    DECLARE @offsetMes    INT;

    SET @period = LTRIM(RTRIM(ISNULL(@period, '')));
    IF LEN(@period) < 6
        RETURN;

    SET @yyyy = CONVERT(INT, LEFT(@period, 4));
    SET @mm = CONVERT(INT, SUBSTRING(@period, 5, 2));

    IF @mm NOT IN (7, 12)
        RETURN;

    /* Semestre computable según mes de pago de gratificación. */
    IF @mm = 12
    BEGIN
        /* Diciembre: Julio a Diciembre (incluye mes de pago). */
        SET @fechaIniSem = CONVERT(DATE, CONVERT(CHAR(4), @yyyy) + '0701');
        SET @fechaFinSem = CONVERT(DATE, CONVERT(CHAR(4), @yyyy) + '1231');
        SET @offsetMes = 0; /* Dic, Nov, ..., Jul */
    END
    ELSE
    BEGIN
        /* Julio: Enero a Junio (no incluye julio). */
        SET @fechaIniSem = CONVERT(DATE, CONVERT(CHAR(4), @yyyy) + '0101');
        SET @fechaFinSem = CONVERT(DATE, CONVERT(CHAR(4), @yyyy) + '0630');
        SET @offsetMes = 1; /* Jun, May, ..., Ene */
    END;

    SET @basePeriod = CONVERT(DATETIME, LEFT(@period, 6) + '01');

    CREATE TABLE #temp_reporte (
        periodo       VARCHAR(20),
        he_grati      NUMERIC(19, 4),
        bono_grati    NUMERIC(19, 4),
        feriado_grati NUMERIC(19, 4),
        comision_grati NUMERIC(19, 4),
        faltas_grati  NUMERIC(19, 4),
        person        VARCHAR(20)
    );

    /* Datos del trabajador en GRATIFICACION del periodo. */
    SELECT
        @fechaingreso = COALESCE(ep.EntryDate, e.EntryDate),
        @ceasedate = COALESCE(ep.CeaseDate, e.CeaseDate)
    FROM PR_EmployeePayRoll ep
    LEFT JOIN PR_Employee e
        ON e.Person = ep.Person AND e.Company = ep.Company
    WHERE ep.Company = @cia
      AND ep.PRPeriod = @period
      AND ep.Person = @person
      AND ep.PayRollType = @payrolltype
      AND EXISTS (
            SELECT 1
            FROM PR_ProcessType pt
            WHERE pt.ProcessType = ep.ProcessType
              AND pt.Company = ep.Company
              AND UPPER(LTRIM(RTRIM(pt.ShortName))) = 'GRATIFICACION'
      );

    IF @fechaingreso IS NULL
    BEGIN
        SELECT
            @fechaingreso = EntryDate,
            @ceasedate = CeaseDate
        FROM PR_Employee
        WHERE Company = @cia AND Person = @person;
    END;

    IF @fechaingreso IS NULL
        RETURN;

    SET @fechaIniCalc = CASE
        WHEN CONVERT(DATE, @fechaingreso) > @fechaIniSem THEN CONVERT(DATE, @fechaingreso)
        ELSE @fechaIniSem
    END;

    SET @fechaFinCalc = CASE
        WHEN @ceasedate IS NOT NULL AND CONVERT(DATE, @ceasedate) < @fechaFinSem
            THEN CONVERT(DATE, @ceasedate)
        ELSE @fechaFinSem
    END;

    IF @fechaIniCalc > @fechaFinCalc
        RETURN;

    /*
      Filas: 6 meses del semestre.
      Dic -> Dic..Jul; Jul -> Jun..Ene.
    */
    WHILE @mes <= 5
    BEGIN
        INSERT INTO #temp_reporte (periodo, he_grati, bono_grati, feriado_grati, comision_grati, faltas_grati, person)
        VALUES (
            CONVERT(VARCHAR(6), DATEADD(MONTH, -(@offsetMes + @mes), @basePeriod), 112)
                + RIGHT(CONVERT(VARCHAR(6), DATEADD(MONTH, -(@offsetMes + @mes), @basePeriod), 112), 2),
            0, 0, 0, 0, 0,
            @person
        );
        SET @mes = @mes + 1;
    END;

    UPDATE #temp_reporte
    SET
        he_grati = dbo.f_getSumaConceptoPromedio(@fechaIniCalc, @fechaFinCalc, @cia, @person, @extras, periodo),
        bono_grati = dbo.f_getSumaConceptoPromedio(@fechaIniCalc, @fechaFinCalc, @cia, @person, @bono, periodo),
        feriado_grati = dbo.f_getSumaConceptoPromedio(@fechaIniCalc, @fechaFinCalc, @cia, @person, @feriado, periodo),
        comision_grati = dbo.f_getSumaConceptoPromedio(@fechaIniCalc, @fechaFinCalc, @cia, @person, @comision, periodo),
        faltas_grati =
            ISNULL(dbo.f_getSumaConceptoPromedio(@fechaIniCalc, @fechaFinCalc, @cia, @person, @faltas, periodo), 0)
          + ISNULL(dbo.f_getSumaConceptoPromedio(@fechaIniCalc, @fechaFinCalc, @cia, @person, @lsg, periodo), 0)
          + ISNULL(dbo.f_getSumaConceptoPromedio(@fechaIniCalc, @fechaFinCalc, @cia, @person, @lsg2, periodo), 0)
          + ISNULL(dbo.f_getSumaConceptoPromedio(@fechaIniCalc, @fechaFinCalc, @cia, @person, @lsg3, periodo), 0)
          + ISNULL(dbo.f_getSumaConceptoPromedio(@fechaIniCalc, @fechaFinCalc, @cia, @person, @lsg4, periodo), 0)
          + ISNULL(dbo.f_getSumaConceptoPromedio(@fechaIniCalc, @fechaFinCalc, @cia, @person, @lsg5, periodo), 0)
          + ISNULL(dbo.f_getSumaConceptoPromedio(@fechaIniCalc, @fechaFinCalc, @cia, @person, @susp, periodo), 0)
          + ISNULL(dbo.f_getSumaConceptoPromedio(@fechaIniCalc, @fechaFinCalc, @cia, @person, @porfuera, periodo), 0);

    SELECT
        LEFT(periodo, 4) + '-' + SUBSTRING(periodo, 5, 2) AS periodo_fmt,
        he_grati,
        bono_grati,
        feriado_grati,
        comision_grati,
        faltas_grati,
        dbo.f_getMesesDividir(@fechaIniCalc, @fechaFinCalc) AS gratiCant,
        SY_Person.Name,
        CONVERT(VARCHAR(20), @fechaingreso, 103) AS fechaingreso,
        CASE
            WHEN @ceasedate IS NULL THEN ''
            ELSE CONVERT(VARCHAR(20), @ceasedate, 103)
        END AS fechacese
    FROM #temp_reporte
    INNER JOIN SY_Person
        ON #temp_reporte.person = SY_Person.Person
    ORDER BY periodo DESC;
END
GO
