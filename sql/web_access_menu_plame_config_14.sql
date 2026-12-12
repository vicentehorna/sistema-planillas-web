/*
    Menú PLAME → Configurar Plame 14 (PR_CompanyPlame WH/HE).
    Idempotente. Desplegar en todas las BD con Configurar Plame 14 habilitado.
*/
SET NOCOUNT ON;

IF OBJECT_ID('dbo.WEB_MenuOption', 'U') IS NOT NULL
BEGIN
    IF NOT EXISTS (SELECT 1 FROM dbo.WEB_MenuOption WHERE MenuCode = 'plame')
    BEGIN
        INSERT INTO dbo.WEB_MenuOption
            (MenuCode, Title, ParentCode, SortOrder, Endpoint, RoutePrefix, Status)
        VALUES
            ('plame', 'PLAME', NULL, 400, NULL, NULL, 'A');
    END;

    IF NOT EXISTS (SELECT 1 FROM dbo.WEB_MenuOption WHERE MenuCode = 'plame_config_14')
    BEGIN
        INSERT INTO dbo.WEB_MenuOption
            (MenuCode, Title, ParentCode, SortOrder, Endpoint, RoutePrefix, Status)
        VALUES
            ('plame_config_14', 'Configurar Plame 14', 'plame', 411, 'plame_config_14_page', '/plame/config-14', 'A');
    END
    ELSE
    BEGIN
        UPDATE dbo.WEB_MenuOption
        SET Title = 'Configurar Plame 14',
            ParentCode = 'plame',
            SortOrder = 411,
            Endpoint = 'plame_config_14_page',
            RoutePrefix = '/plame/config-14',
            Status = 'A'
        WHERE MenuCode = 'plame_config_14';
    END;

    IF OBJECT_ID('dbo.WEB_AccessProfileMenu', 'U') IS NOT NULL
       AND OBJECT_ID('dbo.WEB_AccessProfile', 'U') IS NOT NULL
    BEGIN
        /* Perfiles admin (si existe FlagAdmin). */
        IF COL_LENGTH('dbo.WEB_AccessProfile', 'FlagAdmin') IS NOT NULL
        BEGIN
            INSERT INTO dbo.WEB_AccessProfileMenu (ProfileCode, MenuCode)
            SELECT p.ProfileCode, 'plame_config_14'
            FROM dbo.WEB_AccessProfile p
            WHERE ISNULL(p.FlagAdmin, 'N') = 'Y'
              AND ISNULL(p.Status, 'A') IN ('A', '1', 'Y')
              AND NOT EXISTS (
                    SELECT 1
                    FROM dbo.WEB_AccessProfileMenu x
                    WHERE x.ProfileCode = p.ProfileCode
                      AND x.MenuCode = 'plame_config_14'
              );
        END;

        /* Perfiles que ya tienen Archivo 14. */
        INSERT INTO dbo.WEB_AccessProfileMenu (ProfileCode, MenuCode)
        SELECT m.ProfileCode, 'plame_config_14'
        FROM dbo.WEB_AccessProfileMenu m
        WHERE m.MenuCode = 'plame_archivo_14'
          AND NOT EXISTS (
                SELECT 1
                FROM dbo.WEB_AccessProfileMenu x
                WHERE x.ProfileCode = m.ProfileCode
                  AND x.MenuCode = 'plame_config_14'
          );

        /* Fallback: perfiles activos si aún nadie tiene el menú. */
        IF NOT EXISTS (
            SELECT 1 FROM dbo.WEB_AccessProfileMenu WHERE MenuCode = 'plame_config_14'
        )
        BEGIN
            INSERT INTO dbo.WEB_AccessProfileMenu (ProfileCode, MenuCode)
            SELECT p.ProfileCode, 'plame_config_14'
            FROM dbo.WEB_AccessProfile p
            WHERE ISNULL(p.Status, 'A') IN ('A', '1', 'Y')
              AND NOT EXISTS (
                    SELECT 1
                    FROM dbo.WEB_AccessProfileMenu x
                    WHERE x.ProfileCode = p.ProfileCode
                      AND x.MenuCode = 'plame_config_14'
              );
        END;

        /* Asegurar padre PLAME en esos perfiles. */
        INSERT INTO dbo.WEB_AccessProfileMenu (ProfileCode, MenuCode)
        SELECT m.ProfileCode, 'plame'
        FROM dbo.WEB_AccessProfileMenu m
        WHERE m.MenuCode = 'plame_config_14'
          AND NOT EXISTS (
                SELECT 1
                FROM dbo.WEB_AccessProfileMenu x
                WHERE x.ProfileCode = m.ProfileCode
                  AND x.MenuCode = 'plame'
          );
    END
END
GO
