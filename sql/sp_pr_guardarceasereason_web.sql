/*
    Alta / edición de PR_CeaseReason — maestro web Motivos de Cese.

    @modo: I = nuevo (genera CeaseReason con sp_pr_genera_correlativo_web / PR_CEASEREASON),
           U = actualizar registro existente.

    Campos editables: Description, pdt.
    Usado por: POST /api/motivos-cese/guardar
*/
CREATE OR ALTER PROCEDURE [dbo].[sp_pr_guardarceasereason_web]
    @modo         CHAR(1),
    @company      VARCHAR(4),
    @ceasereason  VARCHAR(20) = NULL,
    @description  VARCHAR(100),
    @pdt          VARCHAR(20) = NULL,
    @xlastuser    VARCHAR(20) = NULL
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @replicationunit VARCHAR(4) = 'LIMA';
    DECLARE @id_nuevo        VARCHAR(20);
    DECLARE @tabla_id        TABLE (id_generado VARCHAR(20));

    SET @modo = UPPER(LTRIM(RTRIM(ISNULL(@modo, ''))));
    SET @company = LTRIM(RTRIM(ISNULL(@company, '')));
    SET @ceasereason = NULLIF(LTRIM(RTRIM(ISNULL(@ceasereason, ''))), '');
    SET @description = LTRIM(RTRIM(ISNULL(@description, '')));
    SET @pdt = NULLIF(LTRIM(RTRIM(ISNULL(@pdt, ''))), '');
    SET @xlastuser = NULLIF(LTRIM(RTRIM(ISNULL(@xlastuser, ''))), '');

    IF @modo NOT IN ('I', 'U')
    BEGIN
        RAISERROR('Modo de operación inválido. Use I (insertar) o U (actualizar).', 16, 1);
        RETURN;
    END;

    IF @company = ''
    BEGIN
        RAISERROR('Indique la compañía.', 16, 1);
        RETURN;
    END;

    IF @description = ''
    BEGIN
        RAISERROR('Indique la descripción del motivo de cese.', 16, 1);
        RETURN;
    END;

    IF @modo = 'U' AND @ceasereason IS NULL
    BEGIN
        RAISERROR('Indique el código del motivo de cese a actualizar.', 16, 1);
        RETURN;
    END;

    IF @modo = 'I'
    BEGIN
        IF EXISTS (
            SELECT 1
            FROM PR_CeaseReason (NOLOCK)
            WHERE Company = @company
              AND LTRIM(RTRIM(ISNULL(Description, ''))) = @description
        )
        BEGIN
            RAISERROR('Ya existe un motivo de cese con la misma descripción para la compañía.', 16, 1);
            RETURN;
        END;

        INSERT INTO @tabla_id (id_generado)
        EXEC dbo.sp_pr_genera_correlativo_web
            @cia = @company,
            @object = 'PR_CEASEREASON',
            @xlastuser = @xlastuser;

        SELECT @id_nuevo = id_generado FROM @tabla_id;

        IF @id_nuevo IS NULL OR LTRIM(RTRIM(@id_nuevo)) = ''
        BEGIN
            RAISERROR('No se pudo generar el correlativo del motivo de cese.', 16, 1);
            RETURN;
        END;

        INSERT INTO PR_CeaseReason (
            CeaseReason,
            Description,
            Company,
            ReplicationUnit,
            pdt,
            XLastUser,
            XLastDate
        )
        VALUES (
            @id_nuevo,
            LEFT(@description, 100),
            @company,
            @replicationunit,
            @pdt,
            @xlastuser,
            GETDATE()
        );

        SELECT
            @id_nuevo AS ceasereason,
            'Motivo de cese registrado correctamente.' AS mensaje;
        RETURN;
    END;

    IF NOT EXISTS (
        SELECT 1
        FROM PR_CeaseReason (NOLOCK)
        WHERE Company = @company
          AND CeaseReason = @ceasereason
    )
    BEGIN
        RAISERROR('No se encontró el motivo de cese a actualizar.', 16, 1);
        RETURN;
    END;

    IF EXISTS (
        SELECT 1
        FROM PR_CeaseReason (NOLOCK)
        WHERE Company = @company
          AND LTRIM(RTRIM(ISNULL(Description, ''))) = @description
          AND CeaseReason <> @ceasereason
    )
    BEGIN
        RAISERROR('Ya existe otro motivo de cese con la misma descripción para la compañía.', 16, 1);
        RETURN;
    END;

    UPDATE PR_CeaseReason
    SET Description = LEFT(@description, 100),
        pdt = @pdt,
        XLastUser = @xlastuser,
        XLastDate = GETDATE()
    WHERE Company = @company
      AND CeaseReason = @ceasereason;

    SELECT
        @ceasereason AS ceasereason,
        'Motivo de cese actualizado correctamente.' AS mensaje;
END
GO
