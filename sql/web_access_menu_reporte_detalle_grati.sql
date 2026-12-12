/*
    Menú Procesos → Gratificaciones → Detalle de Gratificaciones.
    Idempotente. Desplegar en hm_globaltec, hm_aricruz, hm_ultra, hm_elclan.
*/
SET NOCOUNT ON;

IF NOT EXISTS (SELECT 1 FROM dbo.WEB_MenuOption WHERE MenuCode = 'gratificaciones')
BEGIN
    INSERT INTO dbo.WEB_MenuOption (MenuCode, Title, ParentCode, SortOrder, Endpoint, RoutePrefix, Status)
    VALUES ('gratificaciones', 'Gratificaciones', NULL, 550, NULL, NULL, 'A');
END
ELSE
BEGIN
    UPDATE dbo.WEB_MenuOption
    SET Title = 'Gratificaciones',
        ParentCode = NULL,
        SortOrder = 550,
        Endpoint = NULL,
        RoutePrefix = NULL,
        Status = 'A'
    WHERE MenuCode = 'gratificaciones';
END

IF NOT EXISTS (SELECT 1 FROM dbo.WEB_MenuOption WHERE MenuCode = 'reporte_detalle_grati')
BEGIN
    INSERT INTO dbo.WEB_MenuOption (MenuCode, Title, ParentCode, SortOrder, Endpoint, RoutePrefix, Status)
    VALUES (
        'reporte_detalle_grati',
        'Detalle de Gratificaciones',
        'gratificaciones',
        555,
        'reporte_detalle_grati_page',
        '/gratificaciones/reporte_detalle_grati',
        'A'
    );
END
ELSE
BEGIN
    UPDATE dbo.WEB_MenuOption
    SET Title = 'Detalle de Gratificaciones',
        ParentCode = 'gratificaciones',
        SortOrder = 555,
        Endpoint = 'reporte_detalle_grati_page',
        RoutePrefix = '/gratificaciones/reporte_detalle_grati',
        Status = 'A'
    WHERE MenuCode = 'reporte_detalle_grati';
END

/* Perfiles activos. */
INSERT INTO dbo.WEB_AccessProfileMenu (ProfileCode, MenuCode)
SELECT P.ProfileCode, 'gratificaciones'
FROM dbo.WEB_AccessProfile P
WHERE ISNULL(P.Status, 'A') IN ('A', '1', 'Y')
  AND NOT EXISTS (
        SELECT 1
        FROM dbo.WEB_AccessProfileMenu M
        WHERE M.ProfileCode = P.ProfileCode
          AND M.MenuCode = 'gratificaciones'
  );

INSERT INTO dbo.WEB_AccessProfileMenu (ProfileCode, MenuCode)
SELECT P.ProfileCode, 'reporte_detalle_grati'
FROM dbo.WEB_AccessProfile P
WHERE ISNULL(P.Status, 'A') IN ('A', '1', 'Y')
  AND NOT EXISTS (
        SELECT 1
        FROM dbo.WEB_AccessProfileMenu M
        WHERE M.ProfileCode = P.ProfileCode
          AND M.MenuCode = 'reporte_detalle_grati'
  );

/* También a perfiles que ya tienen Detalle de CTS. */
INSERT INTO dbo.WEB_AccessProfileMenu (ProfileCode, MenuCode)
SELECT M.ProfileCode, 'reporte_detalle_grati'
FROM dbo.WEB_AccessProfileMenu M
WHERE M.MenuCode = 'reporte_detalle_cts'
  AND NOT EXISTS (
        SELECT 1
        FROM dbo.WEB_AccessProfileMenu X
        WHERE X.ProfileCode = M.ProfileCode
          AND X.MenuCode = 'reporte_detalle_grati'
  );

INSERT INTO dbo.WEB_AccessProfileMenu (ProfileCode, MenuCode)
SELECT M.ProfileCode, 'gratificaciones'
FROM dbo.WEB_AccessProfileMenu M
WHERE M.MenuCode = 'reporte_detalle_grati'
  AND NOT EXISTS (
        SELECT 1
        FROM dbo.WEB_AccessProfileMenu X
        WHERE X.ProfileCode = M.ProfileCode
          AND X.MenuCode = 'gratificaciones'
  );
GO
