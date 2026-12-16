/*
    Detalle de motivo de cese para edición (maestro Motivos de Cese — PR_CeaseReason).
    Usado por: POST /api/motivos-cese/obtener
*/
CREATE OR ALTER PROCEDURE [dbo].[sp_pr_obtenerceasereason_web]
    @company      VARCHAR(4),
    @ceasereason  VARCHAR(20)
AS
BEGIN
    SET NOCOUNT ON;

    SET @company = LTRIM(RTRIM(ISNULL(@company, '')));
    SET @ceasereason = LTRIM(RTRIM(ISNULL(@ceasereason, '')));

    SELECT
        r.CeaseReason AS ceasereason,
        r.Company AS company,
        LTRIM(RTRIM(ISNULL(r.Description, ''))) AS description,
        LTRIM(RTRIM(ISNULL(r.pdt, ''))) AS pdt,
        r.XLastUser AS xlastuser,
        r.XLastDate AS xlastdate
    FROM PR_CeaseReason r (NOLOCK)
    WHERE r.Company = @company
      AND r.CeaseReason = @ceasereason;
END
GO
