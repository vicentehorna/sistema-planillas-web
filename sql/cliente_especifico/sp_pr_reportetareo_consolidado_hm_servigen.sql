/*
    Reporte consolidado de tareos — hm_servigen.
    Usa códigos Servigen en PR_REGISTERHOUR.RegisterType:
      AS, DO, FI, FJ, VC, DM, LCG, LSG, LP, FR, DU, RT, SP, DT, PF, ...

    Independiente de hm_ngservicios (allí RegisterType es A/D/F/V/M/...).
*/
CREATE OR ALTER PROCEDURE [dbo].[sp_pr_reportetareo_consolidado]
    @company         VARCHAR(4),
    @payrolltype_all CHAR(1),
    @payrolltype     VARCHAR(20),
    @fecha_all       CHAR(1),
    @fecha_ini       DATETIME,
    @fecha_fin       DATETIME,
    @person_all      CHAR(1),
    @person          VARCHAR(20),
    @costcenter_all  CHAR(1),
    @costcenter      VARCHAR(20),
    @repunit_all     CHAR(1),
    @repunit         VARCHAR(20),
    @tipodia_all     CHAR(1),
    @tipodia         CHAR(5)
AS
BEGIN
    SET NOCOUNT ON;

    SET @payrolltype_all = UPPER(LEFT(LTRIM(RTRIM(ISNULL(@payrolltype_all, 'Y'))), 1));
    SET @fecha_all = UPPER(LEFT(LTRIM(RTRIM(ISNULL(@fecha_all, 'Y'))), 1));
    SET @person_all = UPPER(LEFT(LTRIM(RTRIM(ISNULL(@person_all, 'Y'))), 1));
    SET @costcenter_all = UPPER(LEFT(LTRIM(RTRIM(ISNULL(@costcenter_all, 'Y'))), 1));
    SET @repunit_all = UPPER(LEFT(LTRIM(RTRIM(ISNULL(@repunit_all, 'Y'))), 1));
    SET @tipodia_all = UPPER(LEFT(LTRIM(RTRIM(ISNULL(@tipodia_all, 'Y'))), 1));

    SET @payrolltype = LTRIM(RTRIM(ISNULL(@payrolltype, '')));
    SET @person = LTRIM(RTRIM(ISNULL(@person, '')));
    SET @costcenter = LTRIM(RTRIM(ISNULL(@costcenter, '')));
    SET @repunit = LTRIM(RTRIM(ISNULL(@repunit, '')));
    SET @tipodia = LTRIM(RTRIM(ISNULL(@tipodia, '')));
    IF @repunit IN ('0', '*') SET @repunit = '';
    IF @repunit = '' SET @repunit_all = 'Y';

    SELECT
        dni,
        nombre,
        SUM(horas) AS horas,
        SUM(h25) AS h25,
        SUM(h35) AS h35,
        SUM(hnoc) AS hnoc,
        SUM(faltas) AS faltas,
        SUM(vacas) AS vacas,
        SUM(dm) AS dm,
        SUM(suspen) AS suspen,
        SUM(lcg) AS lcg,
        SUM(lsg) AS lsg,
        SUM(lpat) AS lpat,
        SUM(fer) AS fer,
        SUM(descanso) AS descanso,
        /* Plantilla Asistencia TOTAL = AS+DO+FR+DT + FI+FJ+VC+DM+RT + DU+LSG */
        SUM(diastrab) AS diastrab
    FROM (
        SELECT
            b.DocumentNumber AS dni,
            b.Name AS nombre,
            a.RegisterDate AS fecha,
            ISNULL(a.hourday, 0) AS horas,
            ISNULL(a.extrahour25, 0) AS h25,
            ISNULL(a.extrahour35, 0) AS h35,
            ISNULL(a.movilidad, 0) AS hnoc,
            CASE WHEN RTRIM(a.RegisterType) = 'AS' THEN 1 ELSE 0 END AS normal,
            CASE WHEN RTRIM(a.RegisterType) IN ('FI', 'FJ') THEN 1 ELSE 0 END AS faltas,
            CASE WHEN RTRIM(a.RegisterType) = 'VC' THEN 1 ELSE 0 END AS vacas,
            CASE WHEN RTRIM(a.RegisterType) = 'DM' THEN 1 ELSE 0 END AS dm,
            CASE WHEN RTRIM(a.RegisterType) IN ('SP', 'DU') THEN 1 ELSE 0 END AS suspen,
            CASE WHEN RTRIM(a.RegisterType) = 'LCG' THEN 1 ELSE 0 END AS lcg,
            CASE WHEN RTRIM(a.RegisterType) = 'LSG' THEN 1 ELSE 0 END AS lsg,
            CASE WHEN RTRIM(a.RegisterType) = 'LP' THEN 1 ELSE 0 END AS lpat,
            CASE WHEN RTRIM(a.RegisterType) = 'FR' THEN 1 ELSE 0 END AS fer,
            CASE WHEN RTRIM(a.RegisterType) IN ('DO', 'DT') THEN 1 ELSE 0 END AS descanso,
            CASE WHEN RTRIM(a.RegisterType) IN (
                'AS', 'DO', 'DT', 'FR', 'FI', 'FJ', 'VC', 'DM', 'RT', 'DU', 'LSG'
            ) THEN 1 ELSE 0 END AS diastrab
        FROM PR_REGISTERHOUR a WITH (NOLOCK)
            INNER JOIN SY_Person b WITH (NOLOCK)
                ON a.Person = b.Person
            INNER JOIN AC_CostCenter c WITH (NOLOCK)
                ON a.CostCenter = c.CostCenter
               AND c.Company = @company
            INNER JOIN PR_Employee d WITH (NOLOCK)
                ON a.Person = d.Person
               AND d.Status = 'N'
               AND d.Company = @company
            INNER JOIN SY_Company e WITH (NOLOCK)
                ON e.Company = d.Company
        WHERE LTRIM(RTRIM(a.Company)) = LTRIM(RTRIM(@company))
          AND (@payrolltype_all = 'Y' OR a.Payrolltype = @payrolltype)
          AND (
                @fecha_all = 'Y'
                OR CONVERT(VARCHAR(8), a.RegisterDate, 112) BETWEEN
                    CONVERT(VARCHAR(8), CONVERT(DATETIME, @fecha_ini), 112)
                    AND CONVERT(VARCHAR(8), CONVERT(DATETIME, @fecha_fin), 112)
              )
          AND (@person_all = 'Y' OR a.Person = @person OR b.DocumentNumber = @person)
          AND (@costcenter_all = 'Y' OR a.CostCenter = @costcenter)
          AND (
                @repunit_all = 'Y'
                OR LTRIM(RTRIM(ISNULL(a.ReplicationUnit, ''))) = @repunit
                OR LTRIM(RTRIM(ISNULL(b.ReplicationUnit, ''))) = @repunit
              )
          AND (@tipodia_all = 'Y' OR RTRIM(a.RegisterType) = @tipodia)
    ) T
    GROUP BY dni, nombre
    ORDER BY 2;
END
GO
