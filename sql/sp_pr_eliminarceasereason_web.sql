/*
    Elimina un motivo de cese de PR_CeaseReason si no está en uso.
    Usado por: POST /api/motivos-cese/eliminar
*/
CREATE OR ALTER PROCEDURE [dbo].[sp_pr_eliminarceasereason_web]
    @company      VARCHAR(4),
    @ceasereason  VARCHAR(20)
AS
BEGIN
    SET NOCOUNT ON;

    SET @company = LTRIM(RTRIM(ISNULL(@company, '')));
    SET @ceasereason = LTRIM(RTRIM(ISNULL(@ceasereason, '')));

    IF @company = '' OR @ceasereason = ''
    BEGIN
        RAISERROR('Indique compañía y motivo de cese a eliminar.', 16, 1);
        RETURN;
    END;

    IF NOT EXISTS (
        SELECT 1
        FROM PR_CeaseReason (NOLOCK)
        WHERE Company = @company
          AND CeaseReason = @ceasereason
    )
    BEGIN
        RAISERROR('El motivo de cese no existe o no pertenece a la compañía indicada.', 16, 1);
        RETURN;
    END;

    IF OBJECT_ID(N'dbo.PR_Employee', N'U') IS NOT NULL
       AND COL_LENGTH(N'dbo.PR_Employee', N'CeaseReason') IS NOT NULL
       AND EXISTS (
            SELECT 1
            FROM PR_Employee (NOLOCK)
            WHERE CeaseReason = @ceasereason
        )
    BEGIN
        RAISERROR('No se puede eliminar: el motivo está asignado a trabajadores.', 16, 1);
        RETURN;
    END;

    IF OBJECT_ID(N'dbo.PR_EmployeePayRoll', N'U') IS NOT NULL
       AND COL_LENGTH(N'dbo.PR_EmployeePayRoll', N'CeaseReason') IS NOT NULL
       AND EXISTS (
            SELECT 1
            FROM PR_EmployeePayRoll (NOLOCK)
            WHERE CeaseReason = @ceasereason
        )
    BEGIN
        RAISERROR('No se puede eliminar: el motivo está referenciado en planillas.', 16, 1);
        RETURN;
    END;

    DELETE FROM PR_CeaseReason
    WHERE Company = @company
      AND CeaseReason = @ceasereason;

    IF @@ROWCOUNT = 0
    BEGIN
        RAISERROR('No se pudo eliminar el motivo de cese.', 16, 1);
        RETURN;
    END;

    SELECT
        @ceasereason AS ceasereason,
        'Motivo de cese eliminado correctamente.' AS mensaje;
END
GO
