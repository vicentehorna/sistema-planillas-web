/*
    hm_sgp: menú mínimo solo Generar Boletas (ver/enviar).
    Perfil SGP_BOLETAS + asignación a adminsgp.
    Idempotente. No incluye Trabajadores ni otras opciones.
*/
SET NOCOUNT ON;

/* Padre Documentos */
IF NOT EXISTS (SELECT 1 FROM dbo.WEB_MenuOption WHERE MenuCode = 'documentos')
BEGIN
    INSERT INTO dbo.WEB_MenuOption (MenuCode, Title, ParentCode, SortOrder, Endpoint, RoutePrefix, Status)
    VALUES ('documentos', 'Documentos', NULL, 1400, NULL, NULL, 'A');
END
ELSE
BEGIN
    UPDATE dbo.WEB_MenuOption
    SET Title = 'Documentos',
        ParentCode = NULL,
        SortOrder = 1400,
        Status = 'A'
    WHERE MenuCode = 'documentos';
END

/* Generar Boletas */
IF NOT EXISTS (SELECT 1 FROM dbo.WEB_MenuOption WHERE MenuCode = 'generar_boletas')
BEGIN
    INSERT INTO dbo.WEB_MenuOption (MenuCode, Title, ParentCode, SortOrder, Endpoint, RoutePrefix, Status)
    VALUES ('generar_boletas', 'Generar Boletas', 'documentos', 1410, 'generar_boletas_page', '/generar_boletas', 'A');
END
ELSE
BEGIN
    UPDATE dbo.WEB_MenuOption
    SET Title = 'Generar Boletas',
        ParentCode = 'documentos',
        SortOrder = 1410,
        Endpoint = 'generar_boletas_page',
        RoutePrefix = '/generar_boletas',
        Status = 'A'
    WHERE MenuCode = 'generar_boletas';
END

/* Perfil solo boletas */
IF NOT EXISTS (SELECT 1 FROM dbo.WEB_AccessProfile WHERE ProfileCode = 'SGP_BOLETAS')
BEGIN
    INSERT INTO dbo.WEB_AccessProfile (ProfileCode, Name, FlagAdmin, Status, XLastUser, XLastDate)
    VALUES ('SGP_BOLETAS', 'SGP Solo Generar Boletas', 'N', 'A', 'SYSTEM', GETDATE());
END
ELSE
BEGIN
    UPDATE dbo.WEB_AccessProfile
    SET Name = 'SGP Solo Generar Boletas',
        FlagAdmin = 'N',
        Status = 'A',
        XLastUser = 'SYSTEM',
        XLastDate = GETDATE()
    WHERE ProfileCode = 'SGP_BOLETAS';
END

/* Menús del perfil: SOLO generar_boletas (+ padre documentos para el árbol) */
DELETE FROM dbo.WEB_AccessProfileMenu
WHERE ProfileCode = 'SGP_BOLETAS'
  AND MenuCode NOT IN ('documentos', 'generar_boletas');

INSERT INTO dbo.WEB_AccessProfileMenu (ProfileCode, MenuCode)
SELECT 'SGP_BOLETAS', v.MenuCode
FROM (VALUES ('documentos'), ('generar_boletas')) v(MenuCode)
WHERE NOT EXISTS (
    SELECT 1
    FROM dbo.WEB_AccessProfileMenu M
    WHERE M.ProfileCode = 'SGP_BOLETAS'
      AND M.MenuCode = v.MenuCode
);

/* Por si quedó SGP_BASICO u otro perfil con más menús en el usuario */
DELETE FROM dbo.WEB_AccessProfileMenu
WHERE ProfileCode IN (
    SELECT ProfileCode FROM dbo.WEB_UserAccessProfile WHERE UserID = 'adminsgp'
)
  AND MenuCode NOT IN ('documentos', 'generar_boletas');

/* Asignar adminsgp a SGP_BOLETAS */
IF EXISTS (SELECT 1 FROM dbo.WEB_UserAccessProfile WHERE UserID = 'adminsgp')
BEGIN
    UPDATE dbo.WEB_UserAccessProfile
    SET ProfileCode = 'SGP_BOLETAS',
        XLastUser = 'SYSTEM',
        XLastDate = GETDATE()
    WHERE UserID = 'adminsgp';
END
ELSE
BEGIN
    INSERT INTO dbo.WEB_UserAccessProfile (UserID, ProfileCode, XLastUser, XLastDate)
    VALUES ('adminsgp', 'SGP_BOLETAS', 'SYSTEM', GETDATE());
END

SELECT 'OK hm_sgp solo Generar Boletas para adminsgp' AS mensaje;
GO
