/*
    Guarda en PR_Mapping2 los conceptos de préstamo por proceso
    y los 8 conceptos de ausencias/descansos usados en asignación.
    Si no existe fila de la compañía, la crea.
*/
CREATE OR ALTER PROCEDURE [dbo].[sp_pr_guardarconfiguracion_mapping2_web]
    @company                      VARCHAR(10),
    @loanconceptfinmes            VARCHAR(20) = NULL,
    @loanconceptvacaciones        VARCHAR(20) = NULL,
    @loanconceptutilidades        VARCHAR(20) = NULL,
    @loanconceptgratificacion     VARCHAR(20) = NULL,
    @absencesdaysconcept          VARCHAR(20) = NULL,
    @mrcompanydaysconcept         VARCHAR(20) = NULL,
    @mrallowancedaysnotaxconcept  VARCHAR(20) = NULL,
    @mrallowancedaystaxconcept    VARCHAR(20) = NULL,
    @mrbenefitsdaystaxconcept     VARCHAR(20) = NULL,
    @mrbenefitsdaysnotaxconcept   VARCHAR(20) = NULL,
    @mrvacationdaystaxconcept     VARCHAR(20) = NULL,
    @mrvacationdaysnotaxconcept   VARCHAR(20) = NULL,
    @xlastuser                    VARCHAR(20) = NULL
AS
BEGIN
    SET NOCOUNT ON;

    SET @company = LTRIM(RTRIM(ISNULL(@company, '')));
    SET @loanconceptfinmes = NULLIF(LTRIM(RTRIM(ISNULL(@loanconceptfinmes, ''))), '');
    SET @loanconceptvacaciones = NULLIF(LTRIM(RTRIM(ISNULL(@loanconceptvacaciones, ''))), '');
    SET @loanconceptutilidades = NULLIF(LTRIM(RTRIM(ISNULL(@loanconceptutilidades, ''))), '');
    SET @loanconceptgratificacion = NULLIF(LTRIM(RTRIM(ISNULL(@loanconceptgratificacion, ''))), '');
    SET @absencesdaysconcept = NULLIF(LTRIM(RTRIM(ISNULL(@absencesdaysconcept, ''))), '');
    SET @mrcompanydaysconcept = NULLIF(LTRIM(RTRIM(ISNULL(@mrcompanydaysconcept, ''))), '');
    SET @mrallowancedaysnotaxconcept = NULLIF(LTRIM(RTRIM(ISNULL(@mrallowancedaysnotaxconcept, ''))), '');
    SET @mrallowancedaystaxconcept = NULLIF(LTRIM(RTRIM(ISNULL(@mrallowancedaystaxconcept, ''))), '');
    SET @mrbenefitsdaystaxconcept = NULLIF(LTRIM(RTRIM(ISNULL(@mrbenefitsdaystaxconcept, ''))), '');
    SET @mrbenefitsdaysnotaxconcept = NULLIF(LTRIM(RTRIM(ISNULL(@mrbenefitsdaysnotaxconcept, ''))), '');
    SET @mrvacationdaystaxconcept = NULLIF(LTRIM(RTRIM(ISNULL(@mrvacationdaystaxconcept, ''))), '');
    SET @mrvacationdaysnotaxconcept = NULLIF(LTRIM(RTRIM(ISNULL(@mrvacationdaysnotaxconcept, ''))), '');
    SET @xlastuser = NULLIF(LTRIM(RTRIM(ISNULL(@xlastuser, ''))), '');

    IF @company = ''
    BEGIN
        RAISERROR('Seleccione una empresa.', 16, 1);
        RETURN;
    END;

    IF NOT EXISTS (SELECT 1 FROM SY_Company WHERE Company = @company)
    BEGIN
        RAISERROR('La empresa no existe.', 16, 1);
        RETURN;
    END;

    IF @loanconceptfinmes IS NOT NULL
       AND NOT EXISTS (SELECT 1 FROM PR_Concept WHERE Company = @company AND Concept = @loanconceptfinmes)
    BEGIN
        RAISERROR('Concepto Fin de Mes inválido para la compañía.', 16, 1);
        RETURN;
    END;
    IF @loanconceptvacaciones IS NOT NULL
       AND NOT EXISTS (SELECT 1 FROM PR_Concept WHERE Company = @company AND Concept = @loanconceptvacaciones)
    BEGIN
        RAISERROR('Concepto Vacaciones inválido para la compañía.', 16, 1);
        RETURN;
    END;
    IF @loanconceptutilidades IS NOT NULL
       AND NOT EXISTS (SELECT 1 FROM PR_Concept WHERE Company = @company AND Concept = @loanconceptutilidades)
    BEGIN
        RAISERROR('Concepto Utilidades inválido para la compañía.', 16, 1);
        RETURN;
    END;
    IF @loanconceptgratificacion IS NOT NULL
       AND NOT EXISTS (SELECT 1 FROM PR_Concept WHERE Company = @company AND Concept = @loanconceptgratificacion)
    BEGIN
        RAISERROR('Concepto Gratificación inválido para la compañía.', 16, 1);
        RETURN;
    END;
    IF @absencesdaysconcept IS NOT NULL
       AND NOT EXISTS (SELECT 1 FROM PR_Concept WHERE Company = @company AND Concept = @absencesdaysconcept)
    BEGIN
        RAISERROR('Concepto Faltas inválido para la compañía.', 16, 1);
        RETURN;
    END;
    IF @mrcompanydaysconcept IS NOT NULL
       AND NOT EXISTS (SELECT 1 FROM PR_Concept WHERE Company = @company AND Concept = @mrcompanydaysconcept)
    BEGIN
        RAISERROR('Concepto Descanso médico inválido para la compañía.', 16, 1);
        RETURN;
    END;
    IF @mrallowancedaysnotaxconcept IS NOT NULL
       AND NOT EXISTS (SELECT 1 FROM PR_Concept WHERE Company = @company AND Concept = @mrallowancedaysnotaxconcept)
    BEGIN
        RAISERROR('Concepto Enfermedad inválido para la compañía.', 16, 1);
        RETURN;
    END;
    IF @mrallowancedaystaxconcept IS NOT NULL
       AND NOT EXISTS (SELECT 1 FROM PR_Concept WHERE Company = @company AND Concept = @mrallowancedaystaxconcept)
    BEGIN
        RAISERROR('Concepto Maternidad inválido para la compañía.', 16, 1);
        RETURN;
    END;
    IF @mrbenefitsdaystaxconcept IS NOT NULL
       AND NOT EXISTS (SELECT 1 FROM PR_Concept WHERE Company = @company AND Concept = @mrbenefitsdaystaxconcept)
    BEGIN
        RAISERROR('Concepto Paternidad inválido para la compañía.', 16, 1);
        RETURN;
    END;
    IF @mrbenefitsdaysnotaxconcept IS NOT NULL
       AND NOT EXISTS (SELECT 1 FROM PR_Concept WHERE Company = @company AND Concept = @mrbenefitsdaysnotaxconcept)
    BEGIN
        RAISERROR('Concepto Suspensión inválido para la compañía.', 16, 1);
        RETURN;
    END;
    IF @mrvacationdaystaxconcept IS NOT NULL
       AND NOT EXISTS (SELECT 1 FROM PR_Concept WHERE Company = @company AND Concept = @mrvacationdaystaxconcept)
    BEGIN
        RAISERROR('Concepto Licencia sin goce inválido para la compañía.', 16, 1);
        RETURN;
    END;
    IF @mrvacationdaysnotaxconcept IS NOT NULL
       AND NOT EXISTS (SELECT 1 FROM PR_Concept WHERE Company = @company AND Concept = @mrvacationdaysnotaxconcept)
    BEGIN
        RAISERROR('Concepto Licencia con goce inválido para la compañía.', 16, 1);
        RETURN;
    END;

    IF EXISTS (SELECT 1 FROM PR_Mapping2 WHERE Company = @company)
    BEGIN
        UPDATE PR_Mapping2
        SET LoanConceptFinMes = @loanconceptfinmes,
            LoanConceptVacaciones = @loanconceptvacaciones,
            LoanConceptUtilidades = @loanconceptutilidades,
            LoanConceptGratificacion = @loanconceptgratificacion,
            absencesdaysconcept = @absencesdaysconcept,
            mrcompanydaysconcept = @mrcompanydaysconcept,
            mrallowancedaysnotaxconcept = @mrallowancedaysnotaxconcept,
            mrallowancedaystaxconcept = @mrallowancedaystaxconcept,
            mrbenefitsdaystaxconcept = @mrbenefitsdaystaxconcept,
            mrbenefitsdaysnotaxconcept = @mrbenefitsdaysnotaxconcept,
            mrvacationdaystaxconcept = @mrvacationdaystaxconcept,
            mrvacationdaysnotaxconcept = @mrvacationdaysnotaxconcept,
            XLastUser = @xlastuser,
            XLastDate = GETDATE()
        WHERE Company = @company;
    END
    ELSE
    BEGIN
        INSERT INTO PR_Mapping2 (
            Company,
            LoanConceptFinMes,
            LoanConceptVacaciones,
            LoanConceptUtilidades,
            LoanConceptGratificacion,
            absencesdaysconcept,
            mrcompanydaysconcept,
            mrallowancedaysnotaxconcept,
            mrallowancedaystaxconcept,
            mrbenefitsdaystaxconcept,
            mrbenefitsdaysnotaxconcept,
            mrvacationdaystaxconcept,
            mrvacationdaysnotaxconcept,
            XLastUser,
            XLastDate
        )
        VALUES (
            @company,
            @loanconceptfinmes,
            @loanconceptvacaciones,
            @loanconceptutilidades,
            @loanconceptgratificacion,
            @absencesdaysconcept,
            @mrcompanydaysconcept,
            @mrallowancedaysnotaxconcept,
            @mrallowancedaystaxconcept,
            @mrbenefitsdaystaxconcept,
            @mrbenefitsdaysnotaxconcept,
            @mrvacationdaystaxconcept,
            @mrvacationdaysnotaxconcept,
            @xlastuser,
            GETDATE()
        );
    END;

    SELECT
        'OK' AS ok,
        N'Configuración guardada correctamente.' AS mensaje,
        @company AS company;
END
GO
