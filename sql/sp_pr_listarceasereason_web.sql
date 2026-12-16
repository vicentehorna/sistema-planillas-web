/*
    Listado de motivos de cese por compañía (maestro Motivos de Cese — PR_CeaseReason).
    Usado por: POST /api/motivos-cese/listado
*/
CREATE OR ALTER PROCEDURE [dbo].[sp_pr_listarceasereason_web]
    @company  VARCHAR(4),
    @busqueda VARCHAR(100) = NULL
AS
BEGIN
    SET NOCOUNT ON;

    SET @company = LTRIM(RTRIM(ISNULL(@company, '')));
    SET @busqueda = NULLIF(LTRIM(RTRIM(ISNULL(@busqueda, ''))), '');

    SELECT
        r.CeaseReason AS ceasereason,
        LTRIM(RTRIM(ISNULL(r.Description, ''))) AS description,
        LTRIM(RTRIM(ISNULL(r.pdt, ''))) AS pdt,
        r.XLastUser AS xlastuser,
        r.XLastDate AS xlastdate
    FROM PR_CeaseReason r (NOLOCK)
    WHERE r.Company = @company
      AND (
            @busqueda IS NULL
         OR r.Description LIKE '%' + @busqueda + '%'
         OR r.pdt LIKE '%' + @busqueda + '%'
         OR r.CeaseReason LIKE '%' + @busqueda + '%'
      )
    ORDER BY
        r.Description ASC,
        r.CeaseReason ASC;
END
GO
