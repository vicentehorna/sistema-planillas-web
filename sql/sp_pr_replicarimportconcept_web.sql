/*
    Replica una plantilla de importación (cabecera + detalle) hacia las demás
    empresas activas. El cruce de conceptos es por FormulaCode; si falta, por
    Description.

    Si la empresa destino ya tiene una plantilla con el mismo nombre, se
    reemplaza su detalle. Si falta algún concepto, esa empresa no se modifica.

    Usado por: POST /api/plantillas-importacion/replicar
*/
CREATE OR ALTER PROCEDURE [dbo].[sp_pr_replicarimportconcept_web]
    @company       VARCHAR(4),
    @importconcept VARCHAR(20),
    @xlastuser     VARCHAR(20) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @name VARCHAR(50);
    DECLARE @cia_dest VARCHAR(4);
    DECLARE @ic_dest VARCHAR(20);
    DECLARE @id_generado VARCHAR(20);
    DECLARE @tabla_id TABLE (id_generado VARCHAR(20));
    DECLARE @cias_ok INT = 0;
    DECLARE @cias_error INT = 0;
    DECLARE @detalle_error VARCHAR(1000) = '';
    DECLARE @faltantes INT;
    DECLARE @max_seq NUMERIC(18, 0);
    DECLARE @map TABLE (
        Line INT NOT NULL,
        Concept VARCHAR(20) NULL,
        Description VARCHAR(50) NULL
    );

    SET @company = LTRIM(RTRIM(ISNULL(@company, '')));
    SET @importconcept = LTRIM(RTRIM(ISNULL(@importconcept, '')));
    SET @xlastuser = LEFT(NULLIF(LTRIM(RTRIM(ISNULL(@xlastuser, ''))), ''), 20);

    IF @company = '' OR @importconcept = ''
    BEGIN
        RAISERROR('Indique la compañía y la plantilla a replicar.', 16, 1);
        RETURN;
    END;

    SELECT @name = LTRIM(RTRIM(ISNULL(Name, '')))
    FROM PR_ImportConcept (NOLOCK)
    WHERE Company = @company
      AND ImportConcept = @importconcept;

    IF @name IS NULL OR @name = ''
    BEGIN
        RAISERROR('Plantilla no encontrada.', 16, 1);
        RETURN;
    END;

    IF NOT EXISTS (
        SELECT 1
        FROM PR_ImportConceptDetail d (NOLOCK)
        WHERE d.ImportConcept = @importconcept
          AND (
                ISNULL(LTRIM(RTRIM(d.Company)), '') = ''
             OR d.Company = @company
          )
          AND NULLIF(LTRIM(RTRIM(ISNULL(d.Concept, ''))), '') IS NOT NULL
    )
    BEGIN
        RAISERROR('La plantilla no tiene conceptos para replicar.', 16, 1);
        RETURN;
    END;

    DECLARE @src TABLE (
        Line INT NOT NULL,
        Concept VARCHAR(20) NOT NULL,
        Description VARCHAR(50) NULL,
        FormulaCode VARCHAR(50) NULL,
        ConceptDescription VARCHAR(255) NULL
    );

    INSERT INTO @src (Line, Concept, Description, FormulaCode, ConceptDescription)
    SELECT
        d.Line,
        LTRIM(RTRIM(d.Concept)),
        LEFT(LTRIM(RTRIM(ISNULL(d.Description, ''))), 50),
        NULLIF(LTRIM(RTRIM(ISNULL(c.FormulaCode, ''))), ''),
        NULLIF(LTRIM(RTRIM(ISNULL(c.Description, ''))), '')
    FROM PR_ImportConceptDetail d (NOLOCK)
        LEFT JOIN PR_Concept c (NOLOCK)
            ON c.Company = @company
           AND c.Concept = d.Concept
    WHERE d.ImportConcept = @importconcept
      AND (
            ISNULL(LTRIM(RTRIM(d.Company)), '') = ''
         OR d.Company = @company
      )
      AND NULLIF(LTRIM(RTRIM(ISNULL(d.Concept, ''))), '') IS NOT NULL;

    DECLARE empresas CURSOR LOCAL FAST_FORWARD FOR
        SELECT LTRIM(RTRIM(Company))
        FROM SY_Company (NOLOCK)
        WHERE LTRIM(RTRIM(Company)) <> @company
          AND ISNULL(status, 'A') = 'A'
        ORDER BY Company;

    OPEN empresas;
    FETCH NEXT FROM empresas INTO @cia_dest;

    WHILE @@FETCH_STATUS = 0
    BEGIN
        SET @ic_dest = NULL;
        BEGIN TRY
            DELETE FROM @map;

            INSERT INTO @map (Line, Concept, Description)
            SELECT
                s.Line,
                COALESCE(cf.Concept, cd.Concept),
                COALESCE(NULLIF(s.Description, ''), LEFT(COALESCE(cf.Description, cd.Description, s.ConceptDescription), 50))
            FROM @src s
                OUTER APPLY (
                    SELECT TOP 1 c.Concept, c.Description
                    FROM PR_Concept c (NOLOCK)
                    WHERE c.Company = @cia_dest
                      AND s.FormulaCode IS NOT NULL
                      AND LTRIM(RTRIM(ISNULL(c.FormulaCode, ''))) = s.FormulaCode
                    ORDER BY c.Concept
                ) cf
                OUTER APPLY (
                    SELECT TOP 1 c.Concept, c.Description
                    FROM PR_Concept c (NOLOCK)
                    WHERE c.Company = @cia_dest
                      AND cf.Concept IS NULL
                      AND s.ConceptDescription IS NOT NULL
                      AND UPPER(LTRIM(RTRIM(ISNULL(c.Description, '')))) = UPPER(s.ConceptDescription)
                    ORDER BY c.Concept
                ) cd;

            SELECT @faltantes = COUNT(*)
            FROM @map
            WHERE NULLIF(LTRIM(RTRIM(ISNULL(Concept, ''))), '') IS NULL;

            IF @faltantes > 0
            BEGIN
                SET @cias_error = @cias_error + 1;
                SET @detalle_error = LEFT(
                    @detalle_error
                    + CASE WHEN @detalle_error = '' THEN '' ELSE '; ' END
                    + @cia_dest + ': faltan ' + CAST(@faltantes AS VARCHAR(10)) + ' concepto(s)',
                    1000
                );
            END
            ELSE
            BEGIN
                BEGIN TRANSACTION;

                SELECT TOP 1 @ic_dest = ImportConcept
                FROM PR_ImportConcept (NOLOCK)
                WHERE Company = @cia_dest
                  AND UPPER(LTRIM(RTRIM(ISNULL(Name, '')))) = UPPER(@name)
                ORDER BY ImportConcept;

                IF @ic_dest IS NULL
                BEGIN
                    SELECT @max_seq = MAX(
                        CASE
                            WHEN ISNUMERIC(RIGHT(LTRIM(RTRIM(ImportConcept)), 12)) = 1
                            THEN CAST(RIGHT(LTRIM(RTRIM(ImportConcept)), 12) AS BIGINT)
                            ELSE NULL
                        END
                    )
                    FROM PR_ImportConcept (NOLOCK)
                    WHERE Company = @cia_dest;

                    IF @max_seq IS NOT NULL
                    BEGIN
                        UPDATE SY_ObjectSecuence
                        SET Secuence = @max_seq
                        WHERE Company = @cia_dest
                          AND Object = 'PR_IMPORTCONCEPT'
                          AND ReplicationUnit = 'LIMA'
                          AND Secuence < @max_seq;
                    END;

                    DELETE FROM @tabla_id;
                    INSERT INTO @tabla_id (id_generado)
                    EXEC dbo.sp_pr_genera_correlativo_web
                        @cia = @cia_dest,
                        @object = 'PR_IMPORTCONCEPT',
                        @xlastuser = @xlastuser;

                    SELECT TOP 1 @id_generado = id_generado FROM @tabla_id;
                    IF NULLIF(LTRIM(RTRIM(ISNULL(@id_generado, ''))), '') IS NULL
                    BEGIN
                        RAISERROR('No se pudo generar el correlativo de la plantilla destino.', 16, 1);
                    END;

                    SET @ic_dest = @id_generado;

                    INSERT INTO PR_ImportConcept (
                        ImportConcept, Name, Company, ReplicationUnit, XlastUser, XlastDate
                    )
                    VALUES (
                        @ic_dest, @name, @cia_dest, 'LIMA', @xlastuser, GETDATE()
                    );
                END
                ELSE
                BEGIN
                    UPDATE PR_ImportConcept
                    SET Name = @name,
                        XlastUser = @xlastuser,
                        XlastDate = GETDATE()
                    WHERE Company = @cia_dest
                      AND ImportConcept = @ic_dest;
                END;

                DELETE FROM PR_ImportConceptDetail
                WHERE ImportConcept = @ic_dest
                  AND (
                        Company = @cia_dest
                     OR Company IS NULL
                     OR LTRIM(RTRIM(Company)) = ''
                  );

                INSERT INTO PR_ImportConceptDetail (
                    ImportConcept, Line, Concept, Description, Company,
                    ReplicationUnit, XlastUser, XlastDate
                )
                SELECT
                    @ic_dest, m.Line, m.Concept, m.Description, @cia_dest,
                    'LIMA', @xlastuser, GETDATE()
                FROM @map m
                ORDER BY m.Line;

                COMMIT TRANSACTION;
                SET @cias_ok = @cias_ok + 1;
            END;
        END TRY
        BEGIN CATCH
            IF @@TRANCOUNT > 0
                ROLLBACK TRANSACTION;
            SET @cias_error = @cias_error + 1;
            SET @detalle_error = LEFT(
                @detalle_error
                + CASE WHEN @detalle_error = '' THEN '' ELSE '; ' END
                + @cia_dest + ': ' + ERROR_MESSAGE(),
                1000
            );
        END CATCH;

        SET @ic_dest = NULL;
        FETCH NEXT FROM empresas INTO @cia_dest;
    END;

    CLOSE empresas;
    DEALLOCATE empresas;

    SELECT
        @company AS company_origen,
        @importconcept AS importconcept,
        @name AS name,
        @cias_ok AS cias_ok,
        @cias_error AS cias_error,
        @detalle_error AS detalle_error,
        CASE
            WHEN @cias_error = 0 THEN
                'Plantilla "' + @name + '" replicada en '
                + CAST(@cias_ok AS VARCHAR(10))
                + CASE WHEN @cias_ok = 1 THEN ' empresa.' ELSE ' empresas.' END
            ELSE
                'Plantilla "' + @name + '" replicada en '
                + CAST(@cias_ok AS VARCHAR(10))
                + ' empresa(s). Con error: '
                + CAST(@cias_error AS VARCHAR(10))
                + CASE WHEN @detalle_error = '' THEN '.' ELSE '. ' + @detalle_error END
        END AS mensaje;
END
GO
