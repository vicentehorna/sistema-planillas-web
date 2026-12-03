/*
    Alta de menú Reporte Masivo de Trabajadores (Reportes / Planillas).
    SOLO hm_alamo (el front y el backend también lo restringen). Idempotente.
    Asigna a perfiles ADMIN y a los que ya tienen reporte_planilla_consolidada
    (mismo público que los demás reportes masivos de Alamo).
*/
SET NOCOUNT ON;

IF OBJECT_ID('dbo.WEB_MenuOption', 'U') IS NOT NULL
BEGIN
    DECLARE @sort int = ISNULL(
        (SELECT TOP 1 SortOrder + 1 FROM dbo.WEB_MenuOption WHERE MenuCode = 'reporte_trabajadores'),
        1400);

    IF NOT EXISTS (SELECT 1 FROM dbo.WEB_MenuOption WHERE MenuCode = 'reporte_trabajadores_masivo')
    BEGIN
        INSERT INTO dbo.WEB_MenuOption
            (MenuCode, Title, ParentCode, SortOrder, Endpoint, RoutePrefix, Status)
        VALUES
            ('reporte_trabajadores_masivo', 'Reporte Masivo de Trabajadores', 'reportes_planillas', @sort,
             'reporte_trabajadores_masivo_page', '/reporte-trabajadores-masivo', 'A');
    END
    ELSE
    BEGIN
        UPDATE dbo.WEB_MenuOption
        SET Title = 'Reporte Masivo de Trabajadores',
            ParentCode = 'reportes_planillas',
            SortOrder = @sort,
            Endpoint = 'reporte_trabajadores_masivo_page',
            RoutePrefix = '/reporte-trabajadores-masivo',
            Status = 'A'
        WHERE MenuCode = 'reporte_trabajadores_masivo';
    END;

    IF OBJECT_ID('dbo.WEB_AccessProfileMenu', 'U') IS NOT NULL
       AND OBJECT_ID('dbo.WEB_AccessProfile', 'U') IS NOT NULL
    BEGIN
        INSERT INTO dbo.WEB_AccessProfileMenu (ProfileCode, MenuCode)
        SELECT p.ProfileCode, 'reporte_trabajadores_masivo'
        FROM dbo.WEB_AccessProfile p
        WHERE p.Status = 'A'
          AND (p.FlagAdmin = 'Y' OR p.ProfileCode = 'ADMIN')
          AND NOT EXISTS (
                SELECT 1
                FROM dbo.WEB_AccessProfileMenu x
                WHERE x.ProfileCode = p.ProfileCode
                  AND x.MenuCode = 'reporte_trabajadores_masivo'
          );

        INSERT INTO dbo.WEB_AccessProfileMenu (ProfileCode, MenuCode)
        SELECT DISTINCT m.ProfileCode, 'reporte_trabajadores_masivo'
        FROM dbo.WEB_AccessProfileMenu m
        WHERE m.MenuCode = 'reporte_planilla_consolidada'
          AND NOT EXISTS (
                SELECT 1
                FROM dbo.WEB_AccessProfileMenu x
                WHERE x.ProfileCode = m.ProfileCode
                  AND x.MenuCode = 'reporte_trabajadores_masivo'
          );
    END
END
GO
