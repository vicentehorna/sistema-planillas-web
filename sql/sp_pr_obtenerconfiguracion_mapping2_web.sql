/*
    Obtiene configuración PR_Mapping2 de una compañía (para pantalla Configuraciones).
    Incluye conceptos de préstamo por proceso y los 8 conceptos de ausencias/descansos.
*/
CREATE OR ALTER PROCEDURE [dbo].[sp_pr_obtenerconfiguracion_mapping2_web]
    @company VARCHAR(10)
AS
BEGIN
    SET NOCOUNT ON;

    SET @company = LTRIM(RTRIM(ISNULL(@company, '')));
    IF @company = ''
    BEGIN
        RAISERROR('Seleccione una empresa.', 16, 1);
        RETURN;
    END;

    SELECT
        c.Company AS company,
        LTRIM(RTRIM(ISNULL(c.Description, ''))) AS description,
        LTRIM(RTRIM(ISNULL(c.Status, 'A'))) AS status,
        LTRIM(RTRIM(ISNULL(m.LoanConceptFinMes, ''))) AS loanconceptfinmes,
        LTRIM(RTRIM(ISNULL(m.LoanConceptVacaciones, ''))) AS loanconceptvacaciones,
        LTRIM(RTRIM(ISNULL(m.LoanConceptUtilidades, ''))) AS loanconceptutilidades,
        LTRIM(RTRIM(ISNULL(m.LoanConceptGratificacion, ''))) AS loanconceptgratificacion,
        LTRIM(RTRIM(ISNULL(m.absencesdaysconcept, ''))) AS absencesdaysconcept,
        LTRIM(RTRIM(ISNULL(m.mrcompanydaysconcept, ''))) AS mrcompanydaysconcept,
        LTRIM(RTRIM(ISNULL(m.mrallowancedaysnotaxconcept, ''))) AS mrallowancedaysnotaxconcept,
        LTRIM(RTRIM(ISNULL(m.mrallowancedaystaxconcept, ''))) AS mrallowancedaystaxconcept,
        LTRIM(RTRIM(ISNULL(m.mrbenefitsdaystaxconcept, ''))) AS mrbenefitsdaystaxconcept,
        LTRIM(RTRIM(ISNULL(m.mrbenefitsdaysnotaxconcept, ''))) AS mrbenefitsdaysnotaxconcept,
        LTRIM(RTRIM(ISNULL(m.mrvacationdaystaxconcept, ''))) AS mrvacationdaystaxconcept,
        LTRIM(RTRIM(ISNULL(m.mrvacationdaysnotaxconcept, ''))) AS mrvacationdaysnotaxconcept,
        LTRIM(RTRIM(ISNULL(m.XLastUser, ''))) AS xlastuser,
        m.XLastDate AS xlastdate
    FROM SY_Company c (NOLOCK)
    LEFT JOIN PR_Mapping2 m (NOLOCK) ON m.Company = c.Company
    WHERE c.Company = @company;
END
GO
