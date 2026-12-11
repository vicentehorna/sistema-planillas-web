/*
    Detalle de Gratificaciones — listado de trabajadores con proceso GRATIFICACION
    calculado en el periodo.

    Usado por: POST /get_lista_detalle_grati

    Parámetros:
      @cia, @payrolltype, @period, @person ('0' = todos), @nombre (opcional)
*/
CREATE OR ALTER PROCEDURE [dbo].[sp_pr_listadodetallegrati_web]
    @cia         VARCHAR(4),
    @payrolltype VARCHAR(20),
    @period      VARCHAR(20),
    @person      VARCHAR(20),
    @nombre      VARCHAR(80) = NULL
AS
BEGIN
    SET NOCOUNT ON;

    SET @nombre = NULLIF(LTRIM(RTRIM(ISNULL(@nombre, ''))), '');

    SELECT
        ep.Person AS person,
        SY_Person.Name AS nombre,
        ep.entrydate AS fechaingreso,
        ep.ceasedate AS fechacese,
        SY_Person.EMail AS email,
        ISNULL(SY_Person.Sex, 0) AS sex
    FROM PR_EmployeePayRoll ep
        INNER JOIN SY_Person ON ep.Person = SY_Person.Person
        INNER JOIN PR_ProcessType pt (NOLOCK)
            ON ep.ProcessType = pt.ProcessType
           AND ep.Company = pt.Company
    WHERE ep.Company = @cia
      AND ep.PayRollType = @payrolltype
      AND UPPER(LTRIM(RTRIM(pt.ShortName))) = 'GRATIFICACION'
      AND ep.PRPeriod = @period
      AND (@person = '0' OR ep.Person = @person)
      AND (
            @nombre IS NULL
         OR SY_Person.Name LIKE '%' + @nombre + '%'
      )
    ORDER BY 2;
END
GO
