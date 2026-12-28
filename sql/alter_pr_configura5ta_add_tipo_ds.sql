/*
    Permite el grupo DS (Descontar del Sueldo) en PR_Configura5ta.
    Type ya es VARCHAR(2); se agrega CHECK si no existe.
*/
IF OBJECT_ID('dbo.PR_Configura5ta', 'U') IS NOT NULL
BEGIN
    IF COL_LENGTH('dbo.PR_Configura5ta', 'Type') IS NOT NULL
       AND COL_LENGTH('dbo.PR_Configura5ta', 'Type') < 2
    BEGIN
        ALTER TABLE dbo.PR_Configura5ta ALTER COLUMN Type VARCHAR(2) NOT NULL;
    END

    IF NOT EXISTS (
        SELECT 1
        FROM sys.check_constraints
        WHERE parent_object_id = OBJECT_ID('dbo.PR_Configura5ta')
          AND name = 'CK_PR_Configura5ta_Type'
    )
    BEGIN
        ALTER TABLE dbo.PR_Configura5ta WITH NOCHECK
        ADD CONSTRAINT CK_PR_Configura5ta_Type
        CHECK (Type IN ('IN', 'LI', 'UT', 'RE', 'DS'));
    END
END
GO
